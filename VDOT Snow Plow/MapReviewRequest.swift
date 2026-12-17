//
//  MapReviewRequest.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/10/26.
//

import Foundation

struct MapReviewRequest:
    Identifiable,
    Codable,
    Equatable {

    var id = UUID()

    var assignmentID: UUID

    var driverID: UUID

    var mapNumber: String

    var requestedAt = Date()

    var status: String = "pending"
}

extension MapReviewRequest {
    // Multiple requests can belong to one assignment. Only its newest
    // request controls live inspection progress and the Finish button.
    static func latestByAssignment(_ requests: [MapReviewRequest]) -> [UUID: MapReviewRequest] {
        Dictionary(requests.map { ($0.assignmentID, $0) }, uniquingKeysWith: { a, b in
            if a.requestedAt == b.requestedAt {
                return a.id.uuidString > b.id.uuidString ? a : b
            }
            return a.requestedAt > b.requestedAt ? a : b
        })
    }

    static func currentInspections(
        requests: [MapReviewRequest], inspections: [MapReviewInspection]
    ) -> [MapReviewInspection] {
        let latest = latestByAssignment(requests)
        return inspections.filter { inspection in
            // Keep legacy historical records if their request is unavailable.
            guard let request = latest[inspection.assignmentID] else { return true }
            return inspection.requestID == request.id
        }
    }
}
