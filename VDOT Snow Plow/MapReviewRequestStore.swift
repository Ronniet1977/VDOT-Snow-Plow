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
    private var confirmedRequests: [UUID: MapReviewRequest] = [:]

    private let cloud =
        CloudMapReviewRequestService.shared

    func syncFromCloud() async {

        do {

            let fetched = try await cloud.fetchRequests()
            includeFetched(fetched)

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

    private func includeFetched(_ fetched: [MapReviewRequest]) {
        for request in fetched {
            confirmedRequests.removeValue(forKey: request.id)
        }
        let fetchedIDs = Set(fetched.map(\.id))
        requests = (fetched + confirmedRequests.values.filter {
            !fetchedIDs.contains($0.id)
        }).sorted { $0.requestedAt < $1.requestedAt }
    }

    private enum RequestError: LocalizedError {
        case alreadySending

        var errorDescription: String? {
            "A map check request is already being sent. Please wait."
        }
    }

    // Shared driver/admin path. Keep historical request IDs intact, but use a
    // stable, namespaced ID for new requests to prevent duplicate creations
    // when two current-build devices request the same assignment together.
    private func stableRequestID(for assignmentID: UUID) -> UUID {
        let digest = SHA256.hash(data: Data(
            ("VDOT.MapReviewRequest." + assignmentID.uuidString).utf8
        ))
        let bytes = Array(digest.prefix(16))
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    func requestReviewConfirmed(assignment: DriverMapAssignment) async throws {
        guard requestingAssignmentIDs.insert(assignment.id).inserted else {
            throw RequestError.alreadySending
        }
        defer { requestingAssignmentIDs.remove(assignment.id) }

        // Do not create a replacement for a request from an older build.
        let fetched = try await cloud.fetchRequests()
        includeFetched(fetched)
        if hasRequestedReview(assignmentID: assignment.id) { return }

        let request = MapReviewRequest(
            id: stableRequestID(for: assignment.id),
            assignmentID: assignment.id,
            driverID: assignment.driverID,
            mapNumber: assignment.mapNumber
        )

        do {
            try await cloud.saveRequest(request)
        } catch {
            // A concurrent sender may have won the create. Only report
            // success if an existing request can be confirmed from CloudKit.
            if let refreshed = try? await cloud.fetchRequests() {
                includeFetched(refreshed)
                if hasRequestedReview(assignmentID: assignment.id) { return }
            }
            throw error
        }

        confirmedRequests[request.id] = request
        if !requests.contains(where: { $0.id == request.id }) {
            requests.append(request)
        }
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

        requests.first {
            $0.assignmentID ==
                assignmentID
        }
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
