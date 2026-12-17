//
//  CloudMapReviewRequestService.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/10/26.
//

import Foundation
import CloudKit

final class CloudMapReviewRequestService {

    static let shared =
        CloudMapReviewRequestService()

    private init() {}

    private var database: CKDatabase {
        CKContainer.default().publicCloudDatabase
    }

    private let recordType =
        "MapReviewRequest"

    func saveRequest(
        _ request: MapReviewRequest
    ) async throws {

        let recordID =
            CKRecord.ID(
                recordName:
                    request.id.uuidString
            )

        let record =
            CKRecord(
                recordType:
                    recordType,
                recordID:
                    recordID
            )

        record["assignmentID"] =
            request.assignmentID.uuidString

        record["driverID"] =
            request.driverID.uuidString

        record["mapNumber"] =
            request.mapNumber

        record["requestedAt"] =
            request.requestedAt

        record["status"] =
            request.status

        try await database.save(
            record
        )

        print(
            "☁️ Map review request uploaded:",
            request.mapNumber
        )
    }

    func fetchRequests()
    async throws
    -> [MapReviewRequest] {

        let query =
            CKQuery(
                recordType:
                    recordType,
                predicate:
                    NSPredicate(
                        value: true
                    )
            )


        var requests:
            [MapReviewRequest] = []

        var page = try await database.records(matching: query, resultsLimit: 200)
        while true {
            for (_, matchResult) in page.matchResults {
                let record = try matchResult.get()
                    guard
                    let id =
                        UUID(
                            uuidString:
                                record.recordID
                                    .recordName
                        ),

                    let assignmentIDString =
                        record["assignmentID"]
                            as? String,

                    let assignmentID =
                        UUID(
                            uuidString:
                                assignmentIDString
                        ),

                    let driverIDString =
                        record["driverID"]
                            as? String,

                    let driverID =
                        UUID(
                            uuidString:
                                driverIDString
                        ),

                    let mapNumber =
                        record["mapNumber"]
                            as? String,

                    let requestedAt =
                        record["requestedAt"]
                            as? Date,

                    let status =
                        record["status"]
                            as? String

                else {
                    continue
                }

                requests.append(
                    MapReviewRequest(
                        id:
                            id,
                        assignmentID:
                            assignmentID,
                        driverID:
                            driverID,
                        mapNumber:
                            mapNumber,
                        requestedAt:
                            requestedAt,
                        status:
                            status
                    )
                )
            }

            guard let cursor = page.queryCursor else { break }
            try Task.checkCancellation()
            page = try await database.records(continuingMatchFrom: cursor, resultsLimit: 200)
        }

        return requests.sorted {
            $0.requestedAt <
                $1.requestedAt
        }
    }
}
