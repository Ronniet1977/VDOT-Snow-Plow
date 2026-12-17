import Foundation
import SwiftUI
import Combine
import CloudKit

// Build 53: one CloudKit record per storm, shared by authorized app admins.
// No import from DriverStatusBlocks.json. Public database permissions are
// intentionally NOT a server-side implementation of the app's admin role.
@MainActor
final class DriverStatusStore: ObservableObject {
    @Published private(set) var blocks: [DriverStatusBlock] = []
    @Published private(set) var isBusy = false
    @Published private(set) var isReady = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastSync: Date?
    @Published private(set) var sealedStormIDs: Set<UUID> = []
    private var ledgers: [UUID: Ledger] = [:]
    var knownStormIDs: Set<UUID> { Set(ledgers.keys) }
    private var database: CKDatabase { CKContainer.default().publicCloudDatabase }
    private let recordType = "SharedStormClock"

    private struct Ledger: Codable, Equatable {
        var stormID: UUID
        var blocks: [DriverStatusBlock] = []
        var sealedAt: Date?
        var revision = 0
    }

    private enum ClockError: LocalizedError {
        case access, busy, stale, invalid, sealed, tooLarge, missingSave, stormUnavailable
        var errorDescription: String? {
            switch self {
            case .access: return "An active administrator is required."
            case .busy: return "Another clock operation is running. Please wait."
            case .stale: return "Time records changed on another device. Refresh and review before retrying."
            case .invalid: return "Invalid or overlapping time records. Review the clock history."
            case .sealed: return "This storm's clocks are closed or its closure is in progress."
            case .tooLarge: return "This storm has reached the shared clock storage limit. No changes were saved."
            case .missingSave: return "CloudKit did not confirm the save. Refresh before retrying."
            case .stormUnavailable: return "The selected storm is not confirmed in CloudKit. Refresh before retrying."
            }
        }
    }

    private func requireAdmin(_ admin: AppUser?) throws {
        guard let admin, admin.isActive, admin.role == .admin else { throw ClockError.access }
    }
    private func recordID(_ stormID: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: "shared-clock-" + stormID.uuidString)
    }
    private func read(_ stormID: UUID) async throws -> (Ledger, CKRecord?) {
        let record: CKRecord
        do {
            record = try await database.record(for: recordID(stormID))
        } catch let error as CKError where error.code == .unknownItem {
            return (Ledger(stormID: stormID), nil)
        }
        guard record.recordType == recordType, let data = record["payload"] as? Data else {
            throw ClockError.invalid
        }
        let ledger = try JSONDecoder().decode(Ledger.self, from: data)
        guard ledger.stormID == stormID else { throw ClockError.invalid }
        try validate(ledger)
        return (ledger, record)
    }
    private func validate(_ ledger: Ledger) throws {
        guard ledger.revision >= 0, ledger.revision < Int.max,
              ledger.sealedAt.map({ $0.timeIntervalSinceReferenceDate.isFinite }) ?? true,
              Set(ledger.blocks.map(\.id)).count == ledger.blocks.count else { throw ClockError.invalid }
        for block in ledger.blocks {
            guard block.stormID == ledger.stormID,
                  block.startTime.timeIntervalSinceReferenceDate.isFinite,
                  block.endTime.map({ $0.timeIntervalSinceReferenceDate.isFinite && $0 >= block.startTime }) ?? true,
                  ledger.sealedAt == nil || (block.endTime != nil && block.endTime! <= ledger.sealedAt!) else {
                throw ClockError.invalid
            }
        }
        for group in Dictionary(grouping: ledger.blocks, by: \.driverID).values {
            let sorted = group.sorted { a, b in
                if a.startTime != b.startTime { return a.startTime < b.startTime }
                let aEnd = a.endTime ?? Date.distantFuture
                let bEnd = b.endTime ?? Date.distantFuture
                if aEnd != bEnd { return aEnd < bEnd }
                return a.id.uuidString < b.id.uuidString
            }
            for (left, right) in zip(sorted, sorted.dropFirst()) {
                guard let end = left.endTime, end <= right.startTime else { throw ClockError.invalid }
            }
        }
    }
    private func publish() {
        blocks = ledgers.values.flatMap(\.blocks).sorted { $0.startTime < $1.startTime }
        sealedStormIDs = Set(ledgers.values.filter { $0.sealedAt != nil }.map(\.stormID))
    }
    private func fail(_ error: Error) {
        isReady = false
        errorMessage = error.localizedDescription
    }
    @discardableResult
    func syncFromCloud(admin: AppUser?) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        defer { isBusy = false }
        do {
            try requireAdmin(admin)
            let storms = try await CloudAdminStormService.shared.fetchStorms()
            var fresh: [UUID: Ledger] = [:]
            for item in storms {
                try Task.checkCancellation()
                let (ledger, _) = try await read(item.storm.id)
                fresh[item.storm.id] = ledger
            }
            ledgers = fresh
            publish()
            lastSync = Date()
            errorMessage = nil
            isReady = true
            return true
        } catch {
            fail(error)
            return false
        }
    }

    private func mutate(stormID: UUID, admin: AppUser?, allowClosed: Bool = false,
                        _ change: (inout Ledger, Storm, Bool) throws -> Void) async throws {
        try requireAdmin(admin)
        guard !isBusy else { throw ClockError.busy }
        guard isReady, let displayed = ledgers[stormID] else { throw ClockError.stale }
        isBusy = true
        defer { isBusy = false }
        do {
            let storms = try await CloudAdminStormService.shared.fetchStorms()
            guard let item = storms.first(where: { $0.storm.id == stormID }),
                  (item.isActive && item.storm.end == nil) || (allowClosed && !item.isActive && item.storm.end != nil)
            else { throw ClockError.stormUnavailable }
            let (fresh, previousRecord) = try await read(stormID)
            guard displayed == fresh else { throw ClockError.stale }
            var changed = fresh
            try change(&changed, item.storm, item.isActive)
            if changed != fresh {
                changed.revision += 1
                try validate(changed)
                let data = try JSONEncoder().encode(changed)
                guard data.count < 800_000 else { throw ClockError.tooLarge }
                let record = previousRecord ?? CKRecord(recordType: recordType, recordID: recordID(stormID))
                record["payload"] = data as CKRecordValue
                let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false)
                guard let saved = result.saveResults[record.recordID] else { throw ClockError.missingSave }
                _ = try saved.get()
            }
            ledgers[stormID] = changed
            publish()
            errorMessage = nil
            lastSync = Date()
        } catch {
            fail(error)
            throw error
        }
    }

    func activeBlock(for driverID: UUID, stormID: UUID?) -> DriverStatusBlock? {
        guard let stormID else { return nil }
        return blocks.first { $0.driverID == driverID && $0.stormID == stormID && $0.endTime == nil }
    }
    func totals(for driverID: UUID, stormID: UUID) -> (push: Double, standby: Double, broke: Double) {
        let items = blocks.filter { $0.driverID == driverID && $0.stormID == stormID }
        return (
            items.filter { $0.status == .push }.reduce(0) { $0 + $1.hours },
            items.filter { $0.status == .standby }.reduce(0) { $0 + $1.hours },
            items.filter { $0.status == .broke }.reduce(0) { $0 + $1.hours }
        )
    }

    // One atomic record update covers every selected driver and both sides of
    // a status transition. Never retry a stale snapshot automatically.
    func setStatus(driverIDs: [UUID], stormID: UUID, to status: BlockType?, admin: AppUser?) async throws {
        try await mutate(stormID: stormID, admin: admin) { ledger, storm, _ in
            guard ledger.sealedAt == nil else { throw ClockError.sealed }
            let now = Date()
            guard now >= storm.start else { throw ClockError.invalid }
            for id in Set(driverIDs) {
                if let index = ledger.blocks.firstIndex(where: { $0.driverID == id && $0.endTime == nil }) {
                    if let status, ledger.blocks[index].status == status { continue }
                    guard now >= ledger.blocks[index].startTime else { throw ClockError.invalid }
                    ledger.blocks[index].endTime = now
                }
                if let status {
                    ledger.blocks.append(DriverStatusBlock(driverID: id, stormID: stormID, status: status, startTime: now))
                }
            }
        }
    }

    func update(_ block: DriverStatusBlock, original: DriverStatusBlock, admin: AppUser?) async throws {
        guard let stormID = original.stormID, block.stormID == stormID,
              block.id == original.id, block.driverID == original.driverID else { throw ClockError.invalid }
        try await mutate(stormID: stormID, admin: admin, allowClosed: true) { ledger, storm, isActive in
            if isActive && ledger.sealedAt != nil { throw ClockError.sealed }
            guard let index = ledger.blocks.firstIndex(where: { $0.id == block.id }),
                  ledger.blocks[index] == original else { throw ClockError.stale }
            guard block.startTime >= storm.start, block.startTime <= Date(),
                  block.endTime.map({ $0 <= (storm.end ?? Date()) }) ?? (storm.end == nil)
            else { throw ClockError.invalid }
            ledger.blocks[index] = block
        }
    }

    // Seal before closing maps or publishing the storm end. A failed
    // downstream operation leaves a sealed ledger; retry reuses its timestamp.
    func sealStorm(_ stormID: UUID, admin: AppUser?) async throws -> Date {
        try await mutate(stormID: stormID, admin: admin) { ledger, storm, _ in
            if ledger.sealedAt != nil { return }
            let now = Date()
            guard now >= storm.start else { throw ClockError.invalid }
            for index in ledger.blocks.indices where ledger.blocks[index].endTime == nil {
                guard now >= ledger.blocks[index].startTime else { throw ClockError.invalid }
                ledger.blocks[index].endTime = now
            }
            ledger.sealedAt = now
        }
        guard let sealed = ledgers[stormID]?.sealedAt else { throw ClockError.missingSave }
        return sealed
    }
}
