//
//  MapReviewInspectionStore.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/10/26.
//

import Foundation
import Combine

@MainActor
final class MapReviewInspectionStore:
    ObservableObject {


    @Published var inspections:
        [MapReviewInspection] = []

    private let cloud =
        CloudMapReviewInspectionService.shared

    func syncFromCloud() async {

        do {

            try await refreshConfirmed()

            print(
                "☁️ Map review inspections synced:",
                inspections.count
            )

        } catch {

            print(
                "❌ Map review inspection sync failed:",
                error
            )
        }
    }

    func refreshConfirmed() async throws {
        let fetched = try await cloud.fetchInspections()
        // Inspection entries are append-only. Preserve a confirmed Done
        // while CloudKit queries catch up.
        inspections = Array(Dictionary((inspections + fetched).map { ($0.id, $0) },
                                       uniquingKeysWith: { _, new in new }).values)
    }

    @discardableResult
    func saveInspection(
        request: MapReviewRequest,
        supervisorUserID: UUID,
        progress: MapReviewProgress,
        notes: String? = nil,
        notifyDriver: Bool = false
        ) async -> Bool {

        let inspection =
            MapReviewInspection(
                requestID:
                    request.id,
                assignmentID:
                    request.assignmentID,
                supervisorUserID:
                    supervisorUserID,
                mapNumber:
                    request.mapNumber,
                progress:
                    progress,
                notes:
                    notes,
                notifyDriver:
                    notifyDriver,
                recipientDriverID:
                    notifyDriver ? request.driverID : nil
            )

        do {

            try await cloud
                .saveInspection(
                    inspection
                )

            inspections.append(
                inspection
            )

            print(
                "✅ Supervisor inspection saved:",
                request.mapNumber,
                progress.rawValue
            )

            return true

        } catch {

            print(
                "❌ Supervisor inspection save failed:",
                error
            )
            return false
        }
    }

    func latestInspection(
        for requestID: UUID
    ) -> MapReviewInspection? {

        inspections
            .filter {
                $0.requestID ==
                    requestID
            }
            .sorted {
                $0.checkedAt >
                    $1.checkedAt
            }
            .first
    }
}
