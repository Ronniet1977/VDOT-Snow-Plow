//
//  CloudDriverService.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/9/26.
//

import Foundation
import CloudKit

@MainActor
final class CloudDriverService {

    static let shared =
        CloudDriverService()

    private var database: CKDatabase {
        CKContainer.default().publicCloudDatabase
    }

    private init() {}

    // MARK: - Save Driver

    func saveDriver(
        _ driver: CrewDriver
    ) async throws {

        let recordID =
            CKRecord.ID(
                recordName:
                    driver.id.uuidString
            )

        let record: CKRecord

        do {

            record =
                try await database.record(
                    for: recordID
                )

        } catch let error as CKError
            where error.code == .unknownItem {

            record =
                CKRecord(
                    recordType:
                        "CrewDriver",
                    recordID:
                        recordID
                )
        }

        record["name"] =
            driver.name

        record["truckNumber"] =
            driver.truckNumber

        record["category"] =
            driver.category.rawValue

        record["isActive"] =
            NSNumber(
                value:
                    driver.isActive
            )

        try await database.save(
            record
        )
    }

    // Update only the roster flag on the existing record. Never create a
    // missing driver or overwrite a concurrent edit to name/truck/category.
    func saveActive(driverID: UUID, active: Bool) async throws {
        let id = CKRecord.ID(recordName: driverID.uuidString)
        let record = try await database.record(for: id)
        guard record.recordType == "CrewDriver" else {
            throw RosterError.unexpectedRecord
        }
        record["isActive"] = NSNumber(value: active)
        let saved = try await database.save(record)
        guard (saved["isActive"] as? NSNumber)?.boolValue == active else {
            throw RosterError.notConfirmed
        }
    }

    func fetchActive(driverID: UUID) async throws -> Bool {
        let record = try await database.record(for: CKRecord.ID(recordName: driverID.uuidString))
        guard record.recordType == "CrewDriver",
              let active = record["isActive"] as? NSNumber else {
            throw RosterError.unexpectedRecord
        }
        return active.boolValue
    }

    private enum RosterError: LocalizedError {
        case unexpectedRecord, notConfirmed
        var errorDescription: String? {
            switch self {
            case .unexpectedRecord: return "The shared driver record could not be verified."
            case .notConfirmed: return "CloudKit did not confirm the requested driver status."
            }
        }
    }

    // MARK: - Fetch Drivers

    func fetchDrivers()
    async throws
    -> [CrewDriver] {

        let query =
            CKQuery(
                recordType:
                    "CrewDriver",
                predicate:
                    NSPredicate(
                        value: true
                    )
            )


        var drivers:
            [CrewDriver] = []

        var page = try await database.records(matching: query, resultsLimit: 200)
        while true {
            for (_, recordResult) in page.matchResults {
                let record = try recordResult.get()
                guard
                    let id =
                        UUID(
                            uuidString:
                                record.recordID
                                    .recordName
                        )
                else {
                    continue
                }

                let name =
                    record["name"]
                    as? String
                    ?? ""

                let truckNumber =
                    record["truckNumber"]
                    as? String
                    ?? ""

                let categoryRaw =
                    record["category"]
                    as? String
                    ?? CrewCategory
                        .plowOnly
                        .rawValue

                let category =
                    CrewCategory(
                        rawValue:
                            categoryRaw
                    )
                    ?? .plowOnly

                let isActive =
                    (
                        record["isActive"]
                        as? NSNumber
                    )?.boolValue
                    ?? false

                drivers.append(
                    CrewDriver(
                        id:
                            id,
                        name:
                            name,
                        truckNumber:
                            truckNumber,
                        category:
                            category,
                        isActive:
                            isActive
                    )
                )
            }

            guard let cursor = page.queryCursor else { break }
            try Task.checkCancellation()
            page = try await database.records(continuingMatchFrom: cursor, resultsLimit: 200)
        }

        return drivers
            .sorted {
                $0.name
                    .localizedCaseInsensitiveCompare(
                        $1.name
                    )
                ==
                .orderedAscending
            }
    }

    // MARK: - Delete Driver

    func deleteDriver(
        _ driver: CrewDriver
    ) async throws {

        let recordID =
            CKRecord.ID(
                recordName:
                    driver.id.uuidString
            )

        try await database.deleteRecord(
            withID:
                recordID
        )
    }
}
