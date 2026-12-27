//
//  MapReviewNoteAcknowledgementStore.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 12/26/26.
//

import Foundation
import Combine

@MainActor
final class MapReviewNoteAcknowledgementStore:
    ObservableObject {

    static let shared =
        MapReviewNoteAcknowledgementStore()

    @Published private(set) var acknowledgements:
        [MapReviewNoteAcknowledgement] = []

    @Published private(set) var refreshFailed = false

    @Published private(set) var hasLoaded = false

    @Published private(set) var savingIDs:
        Set<String> = []

    private let cloud =
        CloudMapReviewNoteAcknowledgementService.shared

    private var refreshID = UUID()

    // MARK: - Synchronization

    func syncFromCloud() async {

        let token = UUID()
        refreshID = token

        do {

            let fetched =
                try await cloud.fetchAcknowledgements()

            guard token == refreshID,
                  !Task.isCancelled else {
                return
            }

            var merged = Dictionary(
                acknowledgements.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            for acknowledgement in fetched {

                merged[acknowledgement.id] =
                    acknowledgement
            }

            acknowledgements = merged.values.sorted {
                $0.acknowledgedAt > $1.acknowledgedAt
            }

            refreshFailed = false
            hasLoaded = true

            print(
                "☁️ Note acknowledgements synced:",
                acknowledgements.count
            )

        } catch {

            guard token == refreshID,
                  !Task.isCancelled else {
                return
            }

            refreshFailed = true

            print(
                "❌ Note acknowledgement sync failed:",
                error
            )
        }
    }

    // MARK: - Lookup

    func acknowledgement(
        for inspectionID: UUID,
        assignmentID: UUID,
        driverID: UUID
    ) -> MapReviewNoteAcknowledgement? {

        acknowledgements.first {

            $0.inspectionID == inspectionID &&
            $0.assignmentID == assignmentID &&
            $0.driverID == driverID
        }
    }

    func isAcknowledged(
        _ inspection: MapReviewInspection,
        driverID: UUID
    ) -> Bool {

        acknowledgement(
            for: inspection.id,
            assignmentID: inspection.assignmentID,
            driverID: driverID
        ) != nil
    }

    func isSaving(
        _ inspection: MapReviewInspection,
        driverID: UUID
    ) -> Bool {

        let id =
            "\(inspection.id.uuidString)-\(driverID.uuidString)"

        return savingIDs.contains(id)
    }

    // MARK: - Save

    func acknowledge(
        _ inspection: MapReviewInspection,
        assignment: DriverMapAssignment,
        driverID: UUID
    ) async throws {

        guard
            inspection.assignmentID == assignment.id,
            assignment.driverID == driverID,
            inspection.notifyDriver == true,
            (
                inspection.recipientDriverID == nil ||
                inspection.recipientDriverID == driverID
            ),
            !(inspection.notes ?? "")
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .isEmpty
        else {
            throw StoreError.invalidAcknowledgement
        }

        guard !isAcknowledged(
            inspection,
            driverID: driverID
        ) else {
            return
        }

        let acknowledgement =
            MapReviewNoteAcknowledgement(
                inspectionID: inspection.id,
                assignmentID: inspection.assignmentID,
                driverID: driverID
            )

        guard !savingIDs.contains(
            acknowledgement.id
        ) else {
            return
        }

        savingIDs.insert(acknowledgement.id)

        defer {
            savingIDs.remove(acknowledgement.id)
        }

        let saved =
            try await cloud.saveAcknowledgement(
                acknowledgement
            )

        acknowledgements.removeAll {
            $0.id == saved.id
        }

        acknowledgements.append(saved)

        print(
            "✅ Supervisor note acknowledged:",
            inspection.mapNumber
        )
    }

    private enum StoreError: LocalizedError {

        case invalidAcknowledgement

        var errorDescription: String? {

            switch self {

            case .invalidAcknowledgement:
                return "This note cannot be acknowledged by this driver."
            }
        }
    }
}
