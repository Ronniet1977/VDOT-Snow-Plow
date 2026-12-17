//
//  CloudUserRoleAssignmentService.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/12/26.
//

import Foundation
import CloudKit

@MainActor
final class CloudUserRoleAssignmentService {

    static let shared =
        CloudUserRoleAssignmentService()

    private var database: CKDatabase {
        CKContainer.default().publicCloudDatabase
    }

    private let recordType =
        "UserRoleAssignment"

    private init() {}

    func saveAssignment(
        _ assignment:
            UserRoleAssignment
    ) async throws {

        let recordID =
            CKRecord.ID(
                recordName:
                    assignment.id.uuidString
            )

        let record =
            CKRecord(
                recordType:
                    recordType,
                recordID:
                    recordID
            )

        record["appleUserID"] =
            assignment.appleUserID

        record["role"] =
            assignment.role.rawValue

        record["category"] =
            assignment.category?.rawValue

        record["driverID"] =
            assignment.driverID?
                .uuidString

        record["isAlsoDriver"] =
            NSNumber(
                value:
                    assignment.isAlsoDriver
            )

        record["isAlsoSupervisor"] =
            NSNumber(
                value:
                    assignment.isAlsoSupervisor
            )

        record["isActive"] =
            NSNumber(
                value:
                    assignment.isActive
            )

        record["updatedAt"] =
            assignment.updatedAt

        try await database.save(
            record
        )

        print(
            "☁️ User role assignment saved:",
            assignment.appleUserID
        )
    }

    func fetchAssignments()
    async throws
    -> [UserRoleAssignment] {

        let query =
            CKQuery(
                recordType:
                    recordType,
                predicate:
                    NSPredicate(
                        value: true
                    )
            )


        var assignments:
            [UserRoleAssignment] = []

        var page = try await database.records(matching: query, resultsLimit: 200)
        while true {
            for (_, match) in page.matchResults {
                let record = try match.get()
                guard
                    let id =
                        UUID(
                            uuidString:
                                record.recordID
                                    .recordName
                        ),
                    let appleUserID =
                        record[
                            "appleUserID"
                        ] as? String,
                    let roleRaw =
                        record[
                            "role"
                        ] as? String,
                    let role =
                        AppUserRole(
                            rawValue:
                                roleRaw
                        )
                else {
                    throw NSError(domain: "VDOT.AccountRecords", code: 1, userInfo: [NSLocalizedDescriptionKey: "An account record could not be read. Account changes are paused."])
                }

                let category =
                    (
                        record[
                            "category"
                        ] as? String
                    )
                    .flatMap {
                        CrewCategory(
                            rawValue:
                                $0
                        )
                    }

                let driverID =
                    (
                        record[
                            "driverID"
                        ] as? String
                    )
                    .flatMap {
                        UUID(
                            uuidString:
                                $0
                        )
                    }

                let isAlsoDriver =
                    (
                        record[
                            "isAlsoDriver"
                        ] as? NSNumber
                    )?.boolValue
                    ?? false

                let isAlsoSupervisor =
                    (
                        record[
                            "isAlsoSupervisor"
                        ] as? NSNumber
                    )?.boolValue
                    ?? false

                let isActive =
                    (
                        record[
                            "isActive"
                        ] as? NSNumber
                    )?.boolValue
                    ?? true

                let updatedAt =
                    record[
                        "updatedAt"
                    ] as? Date
                    ?? .distantPast

                assignments.append(
                    UserRoleAssignment(
                        id:
                            id,
                        appleUserID:
                            appleUserID,
                        role:
                            role,
                        category:
                            category,
                        driverID:
                            driverID,
                        isAlsoDriver:
                            isAlsoDriver,
                        isAlsoSupervisor:
                            isAlsoSupervisor,
                        isActive:
                            isActive,
                        updatedAt:
                            updatedAt
                    )
                )
            }

            guard let cursor = page.queryCursor else { break }
            try Task.checkCancellation()
            page = try await database.records(continuingMatchFrom: cursor, resultsLimit: 200)
        }

        return assignments
            .sorted {
                $0.updatedAt >
                    $1.updatedAt
            }
    }
}
