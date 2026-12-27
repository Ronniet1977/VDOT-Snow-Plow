//
//  DriverHomeView.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/10/26.
//

import SwiftUI
import CoreLocation
import UIKit
import MapKit
import Combine

struct DriverHomeView: View {

    let user: AppUser

    @ObservedObject var driverStore: CrewDriverStore
    @ObservedObject var appleAccountStore:
        AppleAccountStore

    @StateObject private var mapAssignmentStore =
        DriverMapAssignmentStore.shared
    @State private var progressError: String?
    @StateObject private var mapProgressStore =
    MapProgressStore()
    @State private var isSavingMapProgress = false
    @StateObject private var acknowledgementStore =
        MapAssignmentAcknowledgementStore()
    @State private var selectedAssignmentID:
        UUID?
    @StateObject private var locationManager =
        DriverLocationManager()
    @State private var recommendedMap:
        AssignedMapRouteOption?

    @State private var isFindingClosestMap =
        false
    
    @State private var acknowledgingAssignmentIDs:
    Set<UUID> = []
    
    @State private var acknowledgementError: String?
    @StateObject private var reviewRequestStore =
        MapReviewRequestStore()
    @StateObject private var inspectionStore =
    MapReviewInspectionStore()
    @StateObject private var noteAcknowledgementStore =
        MapReviewNoteAcknowledgementStore.shared

    @State private var noteAcknowledgementError: String?
    @Environment(\.scenePhase) private var scenePhase

    private var driver: CrewDriver? {

        if let driverID =
            user.driverID {

            if let linked =
                driverStore.drivers.first(
                    where: {
                        $0.id == driverID
                    }
                ) {

                return linked
            }
        }

        return driverStore.drivers.first {
            $0.name == user.name
        }
    }

    var body: some View {

        NavigationStack {

            List {

                MapSyncWarning(store: mapAssignmentStore)
                if mapProgressStore.refreshFailed {
                    Label("Road progress may be out of date. Pull down to retry.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                Section("Driver") {

                    Text(user.name)

                    if let driver {

                        if !driver.truckNumber.isEmpty {
                            Text(
                                "Truck \(driver.truckNumber)"
                            )
                            .foregroundStyle(.secondary)
                        }

                        Text(
                            driver.category.displayName
                        )
                        .foregroundStyle(.secondary)
                    }
                }

                if let driver {

                    supervisorNotesSection(for: driver)

                    currentAssignmentSection(
                        for: driver
                    )
                    
                    recommendedMapSection(
                        for: driver
                    )

                    mapsSection(
                        for: driver
                    )
                } else {

                    Section {

                        Text(
                            "No driver record is linked to this user."
                        )
                        .foregroundStyle(.secondary)
                    }
                }
                
                Section("Account") {

                    HStack {

                        Text("Signed In As")

                        Spacer()

                        Text(user.name)
                            .foregroundStyle(.secondary)
                    }

                    Button(
                        "Sign Out",
                        role: .destructive
                    ) {

                        appleAccountStore.signOut()
                    }
                }
            }
            
            .navigationTitle("My Snow Plow")
            .alert(
                "Note Acknowledgement Failed",
                isPresented: Binding(
                    get: {
                        noteAcknowledgementError != nil
                    },
                    set: {
                        if !$0 {
                            noteAcknowledgementError = nil
                        }
                    }
                )
            ) {
                Button("OK") {
                    noteAcknowledgementError = nil
                }
            } message: {
                Text(noteAcknowledgementError ?? "")
            }
            .onChange(of: mapAssignmentStore.activeAssignments) { _, _ in
                recommendedMap = nil
            }
            .refreshable { await refreshDriver() }
            .alert("Road progress could not be saved", isPresented: Binding(
                get: { progressError != nil },
                set: { if !$0 { progressError = nil } }
            )) {
                Button("OK") { progressError = nil }
            } message: { Text(progressError ?? "") }
            .alert(
                "Acknowledgement Failed",
                isPresented: Binding(
                    get: { acknowledgementError != nil },
                    set: { if !$0 { acknowledgementError = nil } }
                )
            ) {
                Button("OK") {
                    acknowledgementError = nil
                }
            } message: {
                Text(acknowledgementError ?? "")
            }
            .task {

                locationManager
                    .requestLocation()

                if let driver {

                    await NotificationManager.shared
                        .requestPermission()

                    await NotificationManager.shared
                        .subscribeForMapAssignments(
                            driverID: driver.id
                        )
                }

                await refreshDriver()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await refreshDriver(includeAssignments: false) } }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: .mapReviewNoteNotificationReceived
                )
                .receive(on: RunLoop.main)
            ) { _ in

                Task {

                    print("🔄 Refreshing supervisor notes after push")

                    for attempt in 1...4 {

                        await mapAssignmentStore.syncFromCloud()
                        await inspectionStore.syncFromCloud()
                        await noteAcknowledgementStore.syncFromCloud()

                        print(
                            "🔎 Supervisor notes refresh attempt:",
                            attempt
                        )

                        if attempt < 4 {

                            try? await Task.sleep(
                                for: .seconds(2)
                            )
                        }
                    }

                    print("✅ Supervisor notes refreshed")
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .mapAssignmentNotificationReceived)) { _ in
                Task {
                    let before = mapAssignmentStore.activeAssignments
                    for attempt in 0..<4 {
                        await mapAssignmentStore.syncFromCloud()
                        if mapAssignmentStore.activeAssignments != before { break }
                        if attempt < 3 { try? await Task.sleep(for: .seconds(2)) }
                    }
                }
            }
        }
    }

    private func refreshDriver(includeAssignments: Bool = true) async {

        if includeAssignments {
            await mapAssignmentStore.syncFromCloud()
        }

        await acknowledgementStore.syncFromCloud()
        await reviewRequestStore.syncFromCloud()
        await inspectionStore.syncFromCloud()
        await mapProgressStore.syncFromCloud()
        await noteAcknowledgementStore.syncFromCloud()
    }

    private func supervisorNotesSection(
        for driver: CrewDriver
    ) -> some View {

        let notes = supervisorNotes(for: driver)

        let unreadCount = notes.filter {
            !noteAcknowledgementStore.isAcknowledged(
                $0,
                driverID: driver.id
            )
        }.count

        return Section("Communications") {

            NavigationLink {

                List {

                    if notes.isEmpty {

                        ContentUnavailableView(
                            "No Supervisor Notes",
                            systemImage: "note.text",
                            description: Text(
                                "Notes from your supervisor will appear here."
                            )
                        )

                    } else {

                        ForEach(notes) { inspection in

                            VStack(alignment: .leading, spacing: 8) {

                                Label(
                                    "Map \(inspection.mapNumber)",
                                    systemImage: "map.fill"
                                )
                                .font(.headline)

                                Text(inspection.notes ?? "")
                                    .font(.body)

                                Text(
                                    "Supervisor Check: \(inspection.progress.rawValue)"
                                )
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                                Text(
                                    inspection.checkedAt.formatted(
                                        date: .abbreviated,
                                        time: .shortened
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)

                                Divider()

                                if let acknowledgement =
                                    noteAcknowledgementStore.acknowledgement(
                                        for: inspection.id,
                                        assignmentID: inspection.assignmentID,
                                        driverID: driver.id
                                    ) {

                                    Label(
                                        "Acknowledged",
                                        systemImage: "checkmark.circle.fill"
                                    )
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.green)

                                    Text(
                                        acknowledgement.acknowledgedAt.formatted(
                                            date: .abbreviated,
                                            time: .shortened
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                } else if !noteAcknowledgementStore.hasLoaded ||
                                            noteAcknowledgementStore.refreshFailed {

                                    Label(
                                        "Acknowledgement status unavailable",
                                        systemImage: "exclamationmark.triangle"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.orange)

                                } else {

                                    Button {

                                        guard
                                            user.driverID == driver.id,

                                            let assignment =
                                                mapAssignmentStore.reportAssignments.first(
                                                    where: {
                                                        $0.id == inspection.assignmentID &&
                                                        $0.driverID == driver.id
                                                    }
                                                )
                                        else {
                                            noteAcknowledgementError =
                                                "Unable to verify the assigned driver."
                                            return
                                        }

                                        Task {

                                            do {

                                                try await noteAcknowledgementStore
                                                    .acknowledge(
                                                        inspection,
                                                        assignment: assignment,
                                                        driverID: driver.id
                                                    )

                                            } catch {

                                                noteAcknowledgementError =
                                                    error.localizedDescription
                                            }
                                        }

                                    } label: {

                                        if noteAcknowledgementStore.isSaving(
                                            inspection,
                                            driverID: driver.id
                                        ) {

                                            ProgressView()

                                        } else {

                                            Label(
                                                "Acknowledge Note",
                                                systemImage: "checkmark.circle"
                                            )
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(
                                        noteAcknowledgementStore.isSaving(
                                            inspection,
                                            driverID: driver.id
                                        )
                                    )
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
                .navigationTitle("Supervisor Notes")

            } label: {

                HStack {

                    Image(systemName: "bell.badge")
                        .foregroundStyle(.orange)

                    Text("Supervisor Notes")

                    Spacer()

                    if noteAcknowledgementStore.refreshFailed {

                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.orange)

                    } else if !noteAcknowledgementStore.hasLoaded {

                        ProgressView()
                            .controlSize(.small)

                    } else if unreadCount > 0 {

                        Text("\(unreadCount) Unread")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(Color.orange)
                            .clipShape(Capsule())

                    } else if !notes.isEmpty {

                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
            }
        }
    }

    private func supervisorNotes(
        for driver: CrewDriver
    ) -> [MapReviewInspection] {

        guard user.driverID == driver.id else {
            return []
        }

        let assignmentIDs = Set(
            mapAssignmentStore.reportAssignments
                .filter { $0.driverID == driver.id }
                .map(\.id)
        )

        return inspectionStore.inspections
            .filter { inspection in

                assignmentIDs.contains(
                    inspection.assignmentID
                ) &&
                inspection.notifyDriver == true &&
                (
                    inspection.recipientDriverID == nil ||
                    inspection.recipientDriverID == driver.id
                ) &&
                !(inspection.notes ?? "")
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                    .isEmpty
            }
            .sorted {
                $0.checkedAt > $1.checkedAt
            }
    }

    private func activeMaps(for driver: CrewDriver) -> [DriverMapAssignment] {
        mapAssignmentStore.activeAssignments
            .filter { $0.driverID == driver.id }
            .sorted { $0.assignedAt < $1.assignedAt }
    }

    private func mapsSection(
        for driver: CrewDriver
    ) -> some View {

        let assignments = activeMaps(for: driver)

        return Section("Assigned Maps") {

            if assignments.isEmpty {

                Text("No active map assignments")
                    .foregroundStyle(.secondary)

            } else {

                ForEach(assignments) { assignment in

                    VStack(
                        alignment: .leading,
                        spacing: 8
                    ) {

                        NavigationLink {

                            VDOTSnowMapNativeView(
                                initialMapNumber:
                                    assignment.mapNumber,
                                stormID:
                                    assignment.stormID,
                                currentUser:
                                    user,
                                drawingContext: .driver
                            )

                        } label: {

                            VStack(
                                alignment: .leading,
                                spacing: 4
                            ) {

                                Text(
                                    "Map \(assignment.mapNumber)"
                                )
                                .font(.headline)

                                Text(
                                    assignment.assignedAt.formatted(
                                        date: .abbreviated,
                                        time: .shortened
                                    )
                                )
                                .foregroundStyle(
                                    .secondary
                                )
                            }
                        }

                        if let acknowledgement =
                            acknowledgementStore
                                .acknowledgement(
                                    for: assignment.id
                                ) {

                            Label(
                                "Acknowledged \(acknowledgement.acknowledgedAt.formatted(date: .omitted, time: .shortened))",
                                systemImage:
                                    "checkmark.circle.fill"
                            )
                            .foregroundStyle(
                                .green
                            )

                        } else {

                            
                            Button {
                                
                                guard !acknowledgingAssignmentIDs
                                    .contains(assignment.id)
                                else {
                                    return
                                }
                                
                                acknowledgingAssignmentIDs.insert(
                                    assignment.id
                                )
                                
                                Task {
                                    
                                    defer {
                                        acknowledgingAssignmentIDs.remove(
                                            assignment.id
                                        )
                                    }
                                    
                                    do {
                                        try await acknowledgementStore
                                            .acknowledge(assignment)
                                        
                                    } catch {
                                        acknowledgementError =
                                        error.localizedDescription
                                        
                                        print(
                                            "❌ Acknowledgement failed:",
                                            error
                                        )
                                    }
                                }
                                
                            } label: {
                                
                                if acknowledgingAssignmentIDs.contains(
                                    assignment.id
                                ) {
                                    ProgressView()
                                } else {
                                    Text("Acknowledge")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(
                                acknowledgingAssignmentIDs.contains(
                                    assignment.id
                                )
                            )
                        }
                        
                        if let request = reviewRequestStore.request(
                            for: assignment.id
                        ) {
                            
                            if let inspection = inspectionStore.latestInspection(
                                for: request.id
                            ) {
                                
                                Label(
                                    "Supervisor Check: \(inspection.progress.rawValue)",
                                    systemImage:
                                        inspection.progress == .done
                                    ? "checkmark.circle.fill"
                                    : "checkmark.shield"
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    inspection.progress == .done
                                    ? .green
                                    : .orange
                                )
                                
                            } else {
                                
                                Label(
                                    "Waiting for supervisor check",
                                    systemImage: "person.badge.clock"
                                )
                                .font(.caption)
                                .foregroundStyle(.orange)
                            }
                            
                        } else {

                            Button {

                                Task {

                                    await reviewRequestStore
                                        .requestReview(
                                            assignment:
                                                assignment
                                        )
                                }

                            } label: {

                                Label(
                                    "Request Supervisor Check",
                                    systemImage:
                                        "person.badge.shield.checkmark"
                                )
                            }
                            .buttonStyle(
                                .bordered
                            )
                        }
                    }
                    .padding(
                        .vertical,
                        4
                    )
                }
            }
        }
    }
    
    private func updateRecommendedMap(
        for driver: CrewDriver
    ) async {

        guard
            let currentLocation =
                locationManager.location
        else {
            return
        }

        let assignments = activeMaps(for: driver)

        guard assignments.count > 1
        else {
            recommendedMap = nil
            return
        }

        isFindingClosestMap = true

        var options:
            [AssignedMapRouteOption] = []

        for assignment in assignments {

            do {

                let routes =
                    try await
                        VDOTSnowRouteService
                            .shared
                            .fetchRoutes(
                                ahqName:
                                    "Lake Ridge",
                                mapNumber:
                                    assignment.mapNumber,
                                limit:
                                    1000
                            )

                guard
                    let destination =
                        AssignedMapRoutingService
                            .shared
                            .startCoordinate(
                                for:
                                    routes
                            )
                else {
                    continue
                }

                let option =
                    try await
                        AssignedMapRoutingService
                            .shared
                            .drivingOption(
                                mapNumber:
                                    assignment.mapNumber,
                                destination:
                                    destination,
                                from:
                                    currentLocation.coordinate
                            )

                options.append(
                    option
                )

            } catch {

                print(
                    "❌ Route comparison failed for map",
                    assignment.mapNumber,
                    error
                )
            }
        }

        guard activeMaps(for: driver) == assignments else {
            isFindingClosestMap = false
            recommendedMap = nil
            return
        }
        recommendedMap =
            AssignedMapRoutingService
                .shared
                .sortByClosest(
                    options
                )
                .first

        if let recommendedMap {

            print(
                "🚜 Closest assigned map:",
                recommendedMap.mapNumber,
                String(
                    format:
                        "%.1f miles",
                    recommendedMap.distanceMiles
                ),
                "\(recommendedMap.travelMinutes) min"
            )
        }

        isFindingClosestMap = false
    }
    
    private func recommendedMapSection(
        for driver: CrewDriver
    ) -> some View {

        Section(
            "Recommended Next"
        ) {

            if isFindingClosestMap {

                HStack {

                    ProgressView()

                    Text(
                        "Finding closest assigned map..."
                    )
                    .foregroundStyle(
                        .secondary
                    )
                }

            } else {

                VStack(
                    alignment: .leading,
                    spacing: 8
                ) {

                    if let recommendedMap {

                        Text(
                            "Map \(recommendedMap.mapNumber)"
                        )
                        .font(
                            .title3.bold()
                        )

                        Text(
                            String(
                                format:
                                    "%.1f miles • %d min",
                                recommendedMap.distanceMiles,
                                recommendedMap.travelMinutes
                            )
                        )
                        .foregroundStyle(
                            .secondary
                        )

                        Button {

                            openRecommendedMap(
                                recommendedMap
                            )

                        } label: {

                            Label(
                                "Navigate to Map \(recommendedMap.mapNumber)",
                                systemImage:
                                    "location.fill"
                            )
                        }
                        .buttonStyle(
                            .borderedProminent
                        )

                    } else {

                        Text(
                            "Tap below to find the closest assigned map."
                        )
                        .foregroundStyle(
                            .secondary
                        )
                    }

                    Button {

                        Task {

                            locationManager
                                .requestLocation()

                            try? await Task.sleep(
                                for: .seconds(1)
                            )

                            await updateRecommendedMap(
                                for: driver
                            )
                        }

                    } label: {

                        Label(
                            self.recommendedMap == nil
                                ? "Find Closest Map"
                                : "Recalculate Closest Map",
                            systemImage:
                                "location.magnifyingglass"
                        )
                    }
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
    
    private func openRecommendedMap(
        _ option: AssignedMapRouteOption
    ) {

        let mapItem =
            MKMapItem(
                location:
                    CLLocation(
                        latitude:
                            option.coordinate.latitude,
                        longitude:
                            option.coordinate.longitude
                    ),
                address:
                    nil
            )

        mapItem.name =
            "Snow Map \(option.mapNumber)"

        mapItem.openInMaps(
            launchOptions: [
                MKLaunchOptionsDirectionsModeKey:
                    MKLaunchOptionsDirectionsModeDriving
            ]
        )
    }
    
    private func currentAssignmentSection(
        for driver: CrewDriver
    ) -> some View {

        let assignments = activeMaps(for: driver)

        let selectedAssignment =
            assignments.first {
                $0.id == selectedAssignmentID
            }
            ?? assignments.first

        return Section(
            "Current Assignment"
        ) {

            if let assignment =
                selectedAssignment {

                VStack(
                    alignment: .leading,
                    spacing: 8
                ) {

                    Text(
                        "Map \(assignment.mapNumber)"
                    )
                    .font(
                        .title3.bold()
                    )
                    
                    if assignments.count > 1 {

                        Picker(
                            "Assigned Map",
                            selection:
                                Binding(
                                    get: {
                                        selectedAssignmentID
                                            ?? assignment.id
                                    },
                                    set: {
                                        selectedAssignmentID =
                                            $0
                                    }
                                )
                        ) {

                            ForEach(
                                assignments
                            ) { item in

                                Text(
                                    "Map \(item.mapNumber)"
                                )
                                .tag(
                                    item.id
                                )
                            }
                        }
                        .pickerStyle(
                            .segmented
                        )
                    }

                    Text(
                        assignment.assignedAt.formatted(
                            date: .abbreviated,
                            time: .shortened
                        )
                    )
                    .foregroundStyle(
                        .secondary
                    )
                    
                    AssignedMapPreviewView(
                        mapNumber:
                            assignment.mapNumber
                    )

                    NavigationLink {

                        VDOTSnowMapNativeView(
                            initialMapNumber:
                                assignment.mapNumber,
                            stormID:
                                assignment.stormID,
                            currentUser:
                                user,
                            drawingContext: .driver
                        )

                    } label: {

                        Label(
                            "Open Snow Map",
                            systemImage:
                                "map.fill"
                        )
                    }
                    
                    
                    Divider()
                    
                    Text("Road Progress · Map \(assignment.mapNumber)")
                        .font(.headline)
                    
                    let progress = mapProgressStore.currentProgress(
                        stormID: assignment.stormID,
                        mapNumber: assignment.mapNumber,
                        driverID: driver.id,
                        since: assignment.assignedAt
                    )
                    
                    if progress?.roadsOpened == true {
                        
                        Label(
                            "Every road opened",
                            systemImage: "checkmark.circle.fill"
                        )
                        .foregroundStyle(.blue)
                        
                    } else {
                        
                        Text("1 of 2 · Did you open every road?")
                            .font(.subheadline)
                        
                        
                        Button {
                            
                            guard !isSavingMapProgress else {
                                return
                            }
                            
                            isSavingMapProgress = true
                            
                            Task {
                                
                                defer {
                                    isSavingMapProgress = false
                                }
                                
                                do {
                                    try await mapProgressStore
                                        .confirmRoadsOpened(
                                            stormID: assignment.stormID,
                                            mapNumber: assignment.mapNumber,
                                            driverID: driver.id,
                                            resetVersion: 0,
                                            since: assignment.assignedAt
                                        )
                                } catch {
                                    progressError = error.localizedDescription
                                }
                            }
                            
                        } label: {
                            
                            if isSavingMapProgress {
                                ProgressView()
                            } else {
                                Label(
                                    "Yes — Every Road Opened",
                                    systemImage: "checkmark"
                                )
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isSavingMapProgress)
                    }
                    
                    if progress?.curbToCurbComplete == true {
                        
                        Label(
                            "Curb to curb complete",
                            systemImage: "checkmark.circle.fill"
                        )
                        .foregroundStyle(.green)
                        
                    } else if progress?.roadsOpened == true {
                        
                        Text("2 of 2 · Is every road curb to curb?")
                            .font(.subheadline)
                        
                        
                        Button {
                            
                            guard !isSavingMapProgress else {
                                return
                            }
                            
                            isSavingMapProgress = true
                            
                            Task {
                                
                                defer {
                                    isSavingMapProgress = false
                                }
                                
                                do {
                                    try await mapProgressStore
                                        .confirmCurbToCurb(
                                            stormID: assignment.stormID,
                                            mapNumber: assignment.mapNumber,
                                            driverID: driver.id,
                                            resetVersion: 0,
                                            since: assignment.assignedAt
                                        )
                                } catch {
                                    progressError = error.localizedDescription
                                }
                            }
                            
                        } label: {
                            
                            if isSavingMapProgress {
                                ProgressView()
                            } else {
                                Label(
                                    "Yes — Curb to Curb Complete",
                                    systemImage: "checkmark.circle.fill"
                                )
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isSavingMapProgress)
                    }
                }
                .padding(
                    .vertical,
                    4
                )

            } else {

                Text(
                    "No active assignment"
                )
                .foregroundStyle(
                    .secondary
                )
            }
        }
    }
}
