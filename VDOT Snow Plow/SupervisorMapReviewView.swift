//
//  SupervisorMapReviewView.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/10/26.
//

import SwiftUI

struct SupervisorMapReviewView: View {

    @ObservedObject var reviewRequestStore:
        MapReviewRequestStore
    
    @StateObject private var inspectionStore =
        MapReviewInspectionStore()
    @StateObject private var mapAssignmentStore =
        DriverMapAssignmentStore.shared

    @ObservedObject var driverStore: CrewDriverStore
    @State private var openingMap: DriverMapAssignment?
    let supervisorUser: AppUser
    @ObservedObject var userStore: AppUserStore
    @ObservedObject var roleAssignmentStore: UserRoleAssignmentStore

    var body: some View {

        List {

            MapSyncWarning(store: mapAssignmentStore)
            let activeIDs = Set(mapAssignmentStore.activeAssignments.map(\.id))
            let pending =
                Array(MapReviewRequest.latestByAssignment(reviewRequestStore.requests).values)
                    .filter { request in

                        guard request.status == "pending"
                        else {
                            return false
                        }

                        guard canReview(driverID: request.driverID) else { return false }
                        return activeIDs.contains(request.assignmentID) &&
                            mapAssignmentStore.activeAssignments.contains {
                                $0.id == request.assignmentID && $0.driverID == request.driverID && $0.mapNumber == request.mapNumber
                            }
                    }
                    .sorted {
                        $0.requestedAt <
                            $1.requestedAt
                    }

            if pending.isEmpty {

                ContentUnavailableView(
                    "No Pending Map Checks",
                    systemImage:
                        "checkmark.circle",
                    description:
                        Text(
                            "Map check requests for your crew will appear here."
                        )
                )

            } else {

                ForEach(
                    pending
                ) { request in

                    VStack(
                        alignment: .leading,
                        spacing: 8
                    ) {

                        let driver = driverStore.drivers.first { $0.id == request.driverID }
                        let name = driver?.name ?? ""
                        let truck = driver?.truckNumber ?? ""
                        Text("Map \(request.mapNumber) — \(name.isEmpty ? "Unknown driver" : name)")
                            .font(.headline)
                        Label(truck.isEmpty ? "Truck not available" : "Truck \(truck)", systemImage: "truck.box")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Text(
                            "Requested \(request.requestedAt.formatted(date: .abbreviated, time: .shortened))"
                        )
                        .font(
                            .caption
                        )
                        .foregroundStyle(
                            .secondary
                        )

                        Button {
                            // Use the live assignment, not a map-number search, so the
                            // preview opens in the requesting driver's original storm.
                            openingMap = mapAssignmentStore.activeAssignments.first {
                                $0.id == request.assignmentID &&
                                $0.driverID == request.driverID &&
                                $0.mapNumber == request.mapNumber
                            }
                        } label: {
                            Label("View Map \(request.mapNumber)", systemImage: "map")
                        }
                        .buttonStyle(.bordered)
                        .disabled(!mapAssignmentStore.activeAssignments.contains {
                            $0.id == request.assignmentID &&
                            $0.driverID == request.driverID &&
                            $0.mapNumber == request.mapNumber
                        })

                        if let latest =
                                inspectionStore
                                    .latestInspection(
                                        for:
                                            request.id
                                    ) {

                                Label(
                                    "Current: \(latest.progress.rawValue)",
                                    systemImage:
                                        latest.progress == .done
                                        ? "checkmark.circle.fill"
                                        : "gauge.with.dots.needle.50percent"
                                )
                                .foregroundStyle(
                                    latest.progress == .done
                                    ? .green
                                    : .orange
                                )
                            }

                        HStack(spacing: 8) {
                            Button("1/4") {

                                Task {

                                    await inspectionStore
                                        .saveInspection(
                                            request:
                                                request,
                                            supervisorUserID:
                                                supervisorUser.id,
                                            progress:
                                                .quarter
                                        )
                                }
                            }
                            .disabled(
                                canSelect(
                                    .quarter,
                                    for:
                                        request
                                ) == false
                            )

                            Button("1/2") {

                                Task {

                                    await inspectionStore
                                        .saveInspection(
                                            request:
                                                request,
                                            supervisorUserID:
                                                supervisorUser.id,
                                            progress:
                                                .half
                                        )
                                }
                            }
                            .disabled(
                                canSelect(
                                    .half,
                                    for:
                                        request
                                ) == false
                            )

                            Button("3/4") {

                                Task {

                                    await inspectionStore
                                        .saveInspection(
                                            request:
                                                request,
                                            supervisorUserID:
                                                supervisorUser.id,
                                            progress:
                                                .threeQuarter
                                        )
                                }
                            }
                            .disabled(
                                canSelect(
                                    .threeQuarter,
                                    for:
                                        request
                                ) == false
                            )

                            Button("Done") {

                                Task {

                                    await inspectionStore
                                        .saveInspection(
                                            request:
                                                request,
                                            supervisorUserID:
                                                supervisorUser.id,
                                            progress:
                                                .done
                                        )
                                }
                            }
                        }
                        .disabled(
                            canSelect(
                                .done,
                                for:
                                    request
                            ) == false
                        )
                        .buttonStyle(
                            .bordered
                        )
                    }
                    .padding(
                        .vertical,
                        4
                    )
                }
            }
        }
        .navigationTitle(
            "Map Checks"
        )
        .task {
            await refreshChecks()
            await NotificationManager.shared.subscribeForMapAssignmentUpdates()
        }
        .refreshable { await refreshChecks() }
        .sheet(item: $openingMap) { assignment in
            NavigationStack {
                VDOTSnowMapNativeView(
                    initialMapNumber: assignment.mapNumber,
                    stormID: assignment.stormID,
                    currentUser: supervisorUser,
                    drawingContext: .supervisor
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { openingMap = nil }
                    }
                }
            }
        }
    }

    // Admins retain oversight of all crews. Supervisor-only accounts see
    // requests for the same effective crew category as their Status Board.
    private func canReview(driverID: UUID) -> Bool {
        guard supervisorUser.isActive else { return false }
        if supervisorUser.role == .admin { return true }
        guard supervisorUser.role == .supervisor,
              let category = supervisorUser.category,
              let driver = driverStore.drivers.first(where: { $0.id == driverID })
        else { return false }
        let effectiveUser = userStore.users
            .map { roleAssignmentStore.effectiveUser(from: $0) }
            .first { $0.driverID == driverID }
        return (effectiveUser?.category ?? driver.category) == category
    }

    private func refreshChecks() async {
        await driverStore.syncFromCloud()
        await mapAssignmentStore.syncFromCloud()
        await reviewRequestStore.syncFromCloud()
        await inspectionStore.syncFromCloud()
    }

    private func progressRank(
        _ progress: MapReviewProgress
    ) -> Int {

        switch progress {

        case .quarter:
            return 1

        case .half:
            return 2

        case .threeQuarter:
            return 3

        case .done:
            return 4
        }
    }
    
    private func canSelect(
        _ progress: MapReviewProgress,
        for request: MapReviewRequest
    ) -> Bool {

        guard reviewRequestStore.request(for: request.assignmentID)?.id == request.id,
              mapAssignmentStore.activeAssignments.contains(where: { $0.id == request.assignmentID }),
              canReview(driverID: request.driverID) else { return false }

        guard let latest =
            inspectionStore
                .latestInspection(
                    for:
                        request.id
                )
        else {
            return true
        }

        return progressRank(progress) >
            progressRank(latest.progress)
    }
}
