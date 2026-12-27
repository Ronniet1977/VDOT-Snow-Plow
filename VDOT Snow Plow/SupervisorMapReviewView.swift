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
    @State private var inspectionNotes: [UUID: String] = [:]
    @State private var notifyDriver: [UUID: Bool] = [:]
    @State private var savingRequests: Set<UUID> = []
    @State private var showSaveError = false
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

                        VStack(alignment: .leading, spacing: 8) {

                            Text("Supervisor Notes")
                                .font(.subheadline)
                                .fontWeight(.semibold)

                            TextField(
                                "Enter inspection notes (optional)",
                                text: Binding(
                                    get: {
                                        inspectionNotes[request.id] ?? ""
                                    },
                                    set: {
                                        inspectionNotes[request.id] = $0
                                    }
                                ),
                                axis: .vertical
                            )
                            .lineLimit(3...6)
                            .textFieldStyle(.roundedBorder)

                            Toggle(
                                "Notify Assigned Driver",
                                isOn: Binding(
                                    get: {
                                        notifyDriver[request.id] ?? false
                                    },
                                    set: {
                                        notifyDriver[request.id] = $0
                                    }
                                )
                            )

                            Label(
                                "Admin receives all notes. Operational instructions only — no confidential information.",
                                systemImage: "info.circle"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                        .disabled(
                            savingRequests.contains(request.id) ||
                            !canSelect(.done, for: request)
                        )

                        HStack(spacing: 8) {

                            ForEach(MapReviewProgress.allCases, id: \.self) { progress in

                                Button(progress.rawValue) {
                                    Task {
                                        await submitInspection(
                                            progress,
                                            for: request
                                        )
                                    }
                                }
                                .disabled(
                                    !canSelect(progress, for: request)
                                )
                            }

                            if savingRequests.contains(request.id) {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        .disabled(
                            savingRequests.contains(request.id) ||
                            !canSelect(.done, for: request)
                        )
                        .buttonStyle(.bordered)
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
        .alert(
            "Unable to Save Inspection",
            isPresented: $showSaveError
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The inspection could not be confirmed. Please refresh and try again.")
        }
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

    @MainActor
    private func submitInspection(
        _ progress: MapReviewProgress,
        for request: MapReviewRequest
    ) async {

        guard canSelect(progress, for: request),
              !savingRequests.contains(request.id)
        else { return }

        savingRequests.insert(request.id)

        defer {
            savingRequests.remove(request.id)
        }

        let notes = (inspectionNotes[request.id] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let shouldNotifyDriver =
            !notes.isEmpty &&
            (notifyDriver[request.id] ?? false)

        let success = await inspectionStore.saveInspection(
            request: request,
            supervisorUserID: supervisorUser.id,
            progress: progress,
            notes: notes.isEmpty ? nil : notes,
            notifyDriver: shouldNotifyDriver
        )

        if success {
            inspectionNotes.removeValue(forKey: request.id)
            notifyDriver.removeValue(forKey: request.id)
        } else {
            showSaveError = true
        }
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
