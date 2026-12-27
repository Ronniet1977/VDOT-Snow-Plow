//
//  CloudMapReviewNoteAcknowledgementService.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 12/26/26.
//

import Foundation
import CloudKit

final class CloudMapReviewNoteAcknowledgementService {

    static let shared =
        CloudMapReviewNoteAcknowledgementService()

    private init() {}

    private var database: CKDatabase {
        CKContainer.default().publicCloudDatabase
    }

    private let recordType =
        "MapReviewNoteAcknowledgement"

    // MARK: - Save

    func saveAcknowledgement(
        _ acknowledgement: MapReviewNoteAcknowledgement
    ) async throws -> MapReviewNoteAcknowledgement {

        let recordID = CKRecord.ID(
            recordName: acknowledgement.id
        )

        let record = CKRecord(
            recordType: recordType,
            recordID: recordID
        )

        record["inspectionID"] =
            acknowledgement.inspectionID.uuidString

        record["assignmentID"] =
            acknowledgement.assignmentID.uuidString

        record["driverID"] =
            acknowledgement.driverID.uuidString

        record["acknowledgedAt"] =
            acknowledgement.acknowledgedAt

        do {

            let saved = try await database.save(record)

            return try validatedAcknowledgement(
                from: saved,
                matching: acknowledgement
            )

        } catch {

            // Recover an acknowledgement already saved
            // by another device or an earlier attempt.

            let saveError = error

            guard let existing = try? await
                database.record(for: recordID)
            else {
                throw saveError
            }

            return try validatedAcknowledgement(
                from: existing,
                matching: acknowledgement
            )
        }
    }

    // MARK: - Fetch

    func fetchAcknowledgements()
    async throws -> [MapReviewNoteAcknowledgement] {

        let query = CKQuery(
            recordType: recordType,
            predicate: NSPredicate(value: true)
        )

        var acknowledgements:
            [MapReviewNoteAcknowledgement] = []

        let result = try await database.records(
            matching: query
        )

        for (_, matchResult) in result.matchResults {

            let record = try matchResult.get()

            acknowledgements.append(
                try decode(record)
            )
        }

        var cursor = result.queryCursor

        while let currentCursor = cursor {

            let nextPage = try await database.records(
                continuingMatchFrom: currentCursor
            )

            for (_, matchResult) in nextPage.matchResults {

                let record = try matchResult.get()

                acknowledgements.append(
                    try decode(record)
                )
            }

            cursor = nextPage.queryCursor
        }

        return acknowledgements.sorted {
            $0.acknowledgedAt > $1.acknowledgedAt
        }
    }

    // MARK: - Decode

    private func decode(
        _ record: CKRecord
    ) throws -> MapReviewNoteAcknowledgement {

        guard
            record.recordType == recordType,

            let inspectionString =
                record["inspectionID"] as? String,

            let inspectionID =
                UUID(uuidString: inspectionString),

            let assignmentString =
                record["assignmentID"] as? String,

            let assignmentID =
                UUID(uuidString: assignmentString),

            let driverString =
                record["driverID"] as? String,

            let driverID =
                UUID(uuidString: driverString),

            let acknowledgedAt =
                record["acknowledgedAt"] as? Date

        else {
            throw ServiceError.invalidRecord
        }

        let acknowledgement =
            MapReviewNoteAcknowledgement(
                inspectionID: inspectionID,
                assignmentID: assignmentID,
                driverID: driverID,
                acknowledgedAt: acknowledgedAt
            )

        guard record.recordID.recordName ==
                acknowledgement.id
        else {
            throw ServiceError.invalidRecord
        }

        return acknowledgement
    }

    // MARK: - Validation

    private func validatedAcknowledgement(
        from record: CKRecord,
        matching expected: MapReviewNoteAcknowledgement
    ) throws -> MapReviewNoteAcknowledgement {

        let saved = try decode(record)

        guard
            saved.inspectionID == expected.inspectionID,
            saved.assignmentID == expected.assignmentID,
            saved.driverID == expected.driverID
        else {
            throw ServiceError.invalidRecord
        }

        return saved
    }

    private enum ServiceError: LocalizedError {

        case invalidRecord

        var errorDescription: String? {

            switch self {

            case .invalidRecord:
                return "Invalid supervisor note acknowledgement."
            }
        }
    }
}
