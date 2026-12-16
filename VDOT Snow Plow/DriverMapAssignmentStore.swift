import Foundation
import CloudKit
import SwiftUI
import Combine

@MainActor
final class DriverMapAssignmentStore: ObservableObject {
    
    static let shared = DriverMapAssignmentStore()
    @Published private(set) var refreshFailed = false
    @Published private var completionDates: [UUID: Date] = [:]
    @Published private(set) var finishers: [UUID: String] = [:]
    private let datesFile = "MapCompletionDates.json"
    private var revision = 0
    private var refreshTask: Task<Bool, Never>?

    // Completion records are append-only. Preserve confirmed finishes during
    // CloudKit query delays and use the earliest finish for duplicate records.
    func include(_ records: [MapAssignmentCompletion]) {
        var dates = completionDates
        var names = finishers
        for record in records {
            let id = record.assignmentID
            let previous = dates[id] ?? .distantFuture
            if record.completedAt < previous || (record.completedAt == previous && names[id] == nil) {
                dates[id] = record.completedAt
                names[id] = record.completedBy
            }
        }
        if names != finishers { finishers = names }
        guard dates != completionDates else { return }
        completionDates = dates
        LocalStore.shared.save(dates, fileName: datesFile)
    }

    func recordedFinishDate(_ id: UUID) -> Date? { completionDates[id] }

    func completionDate(for item: DriverMapAssignment) -> Date? {
        [item.completedAt, completionDates[item.id]].compactMap { $0 }.min()
    }

    var activeAssignments: [DriverMapAssignment] {
        assignments.filter { completionDate(for: $0) == nil }
    }

    // Only the report gets projected dates. Never rewrite another owner's record.
    var reportAssignments: [DriverMapAssignment] {
        assignments.map { item in
            var copy = item
            copy.completedAt = completionDate(for: item)
            return copy
        }
    }

    @Published var assignments:
    [DriverMapAssignment] = []
    
    private let fileName =
    "DriverMapAssignments.json"
    
    private let cloud =
        CloudDriverMapAssignmentService.shared
    
    init() {
        completionDates = LocalStore.shared.load([UUID: Date].self, fileName: datesFile, defaultValue: [:])
        load()
    }
    
    func load() {
        assignments =
        LocalStore.shared.load(
            [DriverMapAssignment].self,
            fileName: fileName,
            defaultValue: []
        )
    }
    
    func save() {
        revision += 1
        LocalStore.shared.save(
            assignments,
            fileName: fileName
        )
    }
    
    func currentAssignments(
        driverID: UUID,
        stormID: UUID
    ) -> [DriverMapAssignment] {
        
        activeAssignments.filter {
            $0.driverID == driverID &&
            $0.stormID == stormID &&
            $0.completedAt == nil
        }
    }
    
    func assignMap(
        driverID: UUID,
        stormID: UUID,
        mapNumber: String
    ) {
        
        let alreadyAssigned = activeAssignments.contains { assignment in
            
            assignment.driverID == driverID &&
            assignment.stormID == stormID &&
            assignment.mapNumber == mapNumber &&
            !assignment.isCompleted
        }
        
        guard !alreadyAssigned else {
            
            print(
                "⚠️ Map \(mapNumber) is already assigned to this driver."
            )
            
            return
        }

        let assignment =
            DriverMapAssignment(
                driverID: driverID,
                stormID: stormID,
                mapNumber: mapNumber
            )

        assignments.append(
            assignment
        )

        save()

        Task {

            do {

                try await cloud
                    .saveAssignment(
                        assignment
                    )

                print(
                    "☁️ Map assignment uploaded:",
                    assignment.mapNumber
                )

            } catch {

                print(
                    "❌ Map assignment CloudKit save failed:",
                    error
                )
            }
        }
    }
    
    
    func finish(
        _ assignment: DriverMapAssignment
    ) async throws {
        
        guard let index = assignments.firstIndex(
            where: { $0.id == assignment.id }
        ) else {
            throw NSError(
                domain: "MapAssignment",
                code: 404,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Map assignment was not found."
                ]
            )
        }
        
        var updated = assignments[index]
        updated.completedAt = Date()
        
        // CloudKit must confirm before changing local state.
        try await cloud.saveAssignment(updated)
        
        guard let current = assignments.firstIndex(where: { $0.id == updated.id }) else { return }
        assignments[current] = updated
        save()
        
        print(
            "✅ Map assignment finished in CloudKit:",
            updated.mapNumber
        )
    }
    
    func acknowledge(
        _ assignment: DriverMapAssignment
    ) {

        let acknowledgement =
            MapAssignmentAcknowledgement(
                assignmentID:
                    assignment.id,
                driverID:
                    assignment.driverID,
                mapNumber:
                    assignment.mapNumber
            )

        Task {

            do {

                try await
                    CloudMapAssignmentAcknowledgementService
                        .shared
                        .saveAcknowledgement(
                            acknowledgement
                        )

                print(
                    "✅ Map acknowledged:",
                    assignment.mapNumber
                )

            } catch {

                print(
                    "❌ Map acknowledgement upload failed:",
                    error
                )
            }
        }
    }
    
    @discardableResult
    func syncFromCloud() async -> Bool {
        if let refreshTask { return await refreshTask.value }
        let task = Task { await self.fetchSnapshot() }
        refreshTask = task
        defer { refreshTask = nil }
        return await task.value
    }

    private func fetchSnapshot() async -> Bool {
        let start = revision
        do {
            let items = try await cloud.fetchAssignments()
            let records = try await CloudMapAssignmentCompletionService.shared.fetchCompletions()
            try Task.checkCancellation()
            include(records)
            guard revision == start else { refreshFailed = true; return false }
            assignments = items
            save()
            refreshFailed = false
            return true
        } catch {
            if !Task.isCancelled && revision == start { refreshFailed = true }
            return false
        }
    }

    func reassignDriver(
        from oldDriverID: UUID,
        to newDriverID: UUID
    ) async {

        for item in assignments where item.driverID == oldDriverID {
            var updated = item
            updated.driverID = newDriverID
            do {
                try await cloud.saveAssignment(updated)
                if let index = assignments.firstIndex(where: { $0.id == item.id && $0.driverID == oldDriverID }) {
                    assignments[index].driverID = newDriverID
                    save()
                }
                print(
                    "🔄 Reassigned map",
                    updated.mapNumber,
                    "to new driver ID"
                )

            } catch {

                print(
                    "❌ Map reassignment failed:",
                    updated.mapNumber,
                    error
                )
            }
        }

        save()
    }
    
    func finishAssignments(for stormID: UUID, at date: Date, completedBy: String) async throws {
        for item in activeAssignments where item.stormID == stormID {
            var updated = item
            updated.completedAt = date
            do {
                try await cloud.saveAssignment(updated)
            } catch let error as CKError where error.code == .permissionFailure {
                // A different admin may own the assignment. Use the same
                // completion record as the status board's Finish action.
                let completion = MapAssignmentCompletion(
                    assignmentID: item.id, driverID: item.driverID, stormID: stormID,
                    mapNumber: item.mapNumber, completedBy: completedBy, completedAt: date
                )
                try await CloudMapAssignmentCompletionService.shared.saveCompletion(completion)
                include([completion])
                continue
            }
            if let index = assignments.firstIndex(where: { $0.id == item.id }) {
                assignments[index].completedAt = date
                save()
            }
        }
    }

    func assignMapSafely(
        driverID: UUID,
        stormID: UUID,
        mapNumber: String
    ) async throws -> Bool {
        
        // Fetch the latest assignments.
        let cloudAssignments =
        try await cloud.fetchAssignments()
        
        // Fetch creator-safe completion records.
        let completions =
        try await
        CloudMapAssignmentCompletionService
            .shared
            .fetchCompletions()
        
        include(completions)

        // Check for an existing unfinished assignment.
        let alreadyAssigned = cloudAssignments.contains {
            assignment in
            
            assignment.driverID == driverID &&
            assignment.stormID == stormID &&
            assignment.mapNumber == mapNumber &&
            completionDate(for: assignment) == nil
        }
        
        guard !alreadyAssigned else {
            
            print(
                "⚠️ Map \(mapNumber) is already assigned to this driver."
            )
            
            return false
        }
        
        // Create a new assignment.
        let assignment = DriverMapAssignment(
            driverID: driverID,
            stormID: stormID,
            mapNumber: mapNumber
        )
        
        // Wait for CloudKit to confirm the save.
        try await cloud.saveAssignment(assignment)
        
        // Update the local assignments.
        if !assignments.contains(where: { $0.id == assignment.id }) {
            assignments.append(assignment)
        }
        save()
        
        print(
            "✅ Map assigned successfully:",
            mapNumber
        )
        
        return true
    }
}


struct MapSyncWarning: View {
    @ObservedObject var store: DriverMapAssignmentStore

    var body: some View {
        if store.refreshFailed {
            VStack(alignment: .leading, spacing: 8) {
                Label("Assignments may be out of date", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                Button("Retry assignment sync") {
                    Task { _ = await store.syncFromCloud() }
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
