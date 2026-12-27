//
//  MapReviewNoteAcknowledgement.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 12/26/26.
//

import Foundation

struct MapReviewNoteAcknowledgement:
    Identifiable,
    Codable,
    Equatable {

    let inspectionID: UUID
    let assignmentID: UUID
    let driverID: UUID

    var acknowledgedAt = Date()

    var id: String {
        "\(inspectionID.uuidString)-\(driverID.uuidString)"
    }
}
