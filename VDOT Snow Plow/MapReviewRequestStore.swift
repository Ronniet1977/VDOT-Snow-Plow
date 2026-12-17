//
//  MapReviewRequestStore.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/10/26.
//

import Foundation
import Combine
import CryptoKit

@MainActor
final class MapReviewRequestStore:
    ObservableObject {

    @Published var requests:
        [MapReviewRequest] = []

    @Published private(set) var requestingAssignmentIDs: Set<UUID> = []
    // Requests are append-only; query delays must not hide a known recheck.

    private let cloud =
        CloudMapReviewRequestService.shared

    func syncFromCloud() async {

        do {

            try await refreshConfirmed()

            print(
                "☁️ Map review requests synced:",
                requests.count
            )

        } catch {

            print(
                "❌ Map review request sync failed:",
                error
            )
        }
    }

    func refreshConfirmed() async throws {
        includeFetched(try await cloud.fetchRequests())
    }

    private func includeFetched(_ fetched: [MapReviewRequest]) {
        requests = Dictionary((requests + fetched).map { ($0.id, $0) },
                              uniquingKeysWith: { _, new in new }).values.sorted {
            $0.requestedAt < $1.requestedAt
        }
    }

    private enum RequestError: LocalizedError {
        case alreadySending, requestChanged, notDone

        var errorDescription: String? {
            switch self {
            case .alreadySending: return "A map check request is already being sent. Please wait."
            case .requestChanged: return "The map check changed on another device. Refresh and try again."
            case .notDone: return "The current supervisor check must be Done before requesting another."
            }
        }
    }

    // Keep the initial request ID compatible with Build 60. Each subsequent
    // round has a deterministic ID derived from the preceding request.
    private func stableRequestID(for assignmentID: UUID, after previousID: UUID?) -> UUID {
        let key = "VDOT.MapReviewRequest." + assignmentID.uuidString +
            (previousID.map { ".After." + $0.uuidString } ?? "")
        let bytes = Array(SHA256.hash(data: Data(key.utf8)).prefix(16))
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    func requestReviewConfirmed(
        assignment: DriverMapAssignment, after previousID: UUID? = nil
    ) async throws {
        guard requestingAssignmentIDs.insert(assignment.id).inserted else {
            throw RequestError.alreadySending
        }
        defer { requestingAssignmentIDs.remove(assignment.id) }

        try await refreshConfirmed()
        let latest = request(for: assignment.id)
        let newID = stableRequestID(for: assignment.id, after: previousID)

        if let previousID {
            if latest?.id == newID { return }
            guard let latest, latest.id == previousID,
                  latest.driverID == assignment.driverID,
                  latest.mapNumber == assignment.mapNumber else {
                throw RequestError.requestChanged
            }
            let inspections = try await CloudMapReviewInspectionService.shared.fetchInspections()
            guard inspections.filter({ $0.requestID == previousID && $0.assignmentID == assignment.id })
                .max(by: { $0.checkedAt < $1.checkedAt })?.progress == .done else {
                throw RequestError.notDone
            }
        } else if latest != nil {
            // A driver or admin already sent the initial request.
            return
        }

        let request = MapReviewRequest(
            id: newID,
            assignmentID: assignment.id,
            driverID: assignment.driverID,
            mapNumber: assignment.mapNumber,
            requestedAt: max(Date(), latest?.requestedAt.addingTimeInterval(1) ?? .distantPast)
        )

        do {
            try await cloud.saveRequest(request)
        } catch {
            // A concurrent sender may have won the create. Confirm this exact
            // round rather than accidentally accepting the prior Done round.
            if let refreshed = try? await cloud.fetchRequests() {
                includeFetched(refreshed)
                if requests.contains(where: { $0.id == newID && $0.assignmentID == assignment.id }) { return }
            }
            throw error
        }

        includeFetched([request])
    }

    func requestReview(assignment: DriverMapAssignment) async {
        do {
            try await requestReviewConfirmed(assignment: assignment)
        } catch {
            print("❌ Supervisor review request failed:", error)
        }
    }

    func request(
        for assignmentID: UUID
    ) -> MapReviewRequest? {

        MapReviewRequest.latestByAssignment(requests)[assignmentID]
    }

    func hasRequestedReview(
        assignmentID: UUID
    ) -> Bool {

        request(
            for:
                assignmentID
        ) != nil
    }
}
