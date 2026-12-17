import SwiftUI
import Combine

struct AdminStatusBoardView: View {
    private enum StatusFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case push = "Push"
        case standby = "Standby"
        case broke = "Broke"
        case offDuty = "Off Duty"
        
        var id: String { rawValue }
    }
    
    private enum CrewGroupFilter:
        String,
        CaseIterable,
        Identifiable {
        
        case all = "All"
        case plowOnly = "Plow"
        case littleTrucks = "Little"
        case bigTrucks = "Big"
        case equipment = "Equip."
        
        var id: String {
            rawValue
        }

        var displayName: String {
            switch self {
            case .all: return "All"
            case .plowOnly: return "Plow Only"
            case .littleTrucks: return "Little Trucks"
            case .bigTrucks: return "Big Trucks"
            case .equipment: return "Equipment"
            }
        }
    }
    
    @ObservedObject var driverStore:
    CrewDriverStore
    
    let canEdit: Bool
    let supervisorCategory: CrewCategory?
    let currentUser: AppUser?

    @ObservedObject var userStore:
        AppUserStore
    @ObservedObject var roleAssignmentStore:
        UserRoleAssignmentStore

    @ObservedObject var inspectionStore:
        MapReviewInspectionStore
    
    @StateObject private var statusStore =
    DriverStatusStore()
    
    
    @State private var historyDriver:
    CrewDriver?
    
    @StateObject private var stormStore =
    AdminStormStore()
    @StateObject private var acknowledgementStore =
        MapAssignmentAcknowledgementStore()
    @StateObject private var mapAssignmentStore =
    DriverMapAssignmentStore.shared
    
    @StateObject private var completionStore =
    MapAssignmentCompletionStore()
    
    @State private var assigningDriver:
    CrewDriver?
    
    @State private var openingMap:
    MapNumberSelection?
    @ObservedObject var reviewRequestStore: MapReviewRequestStore
    @State private var mapCheckError: String?
    @State private var validatingMapCheckIDs: Set<UUID> = []
    
    @State private var showingNewStorm =
    false
    
    @State private var now =
    Date()
    @State private var searchText = ""
    @State private var statusFilter:
    StatusFilter = .all
    @State private var crewGroupFilter:
    CrewGroupFilter = .all
    @State private var showingEndStormConfirmation =
        false
    private struct StormShareItem: Identifiable {
        let id = UUID()
        let url: URL
    }
    @State private var stormShareItem: StormShareItem?
    @State private var isEndingStorm = false
    @State private var finishMapError: String?
    @State private var finishingMapIDs: Set<UUID> = []
    
    
    @State private var clockActionError: String?
    private var canManageTimes: Bool {
        canEdit && currentUser?.role == .admin && currentUser?.isActive == true
    }
    private var clocksAvailable: Bool {
        canManageTimes && statusStore.isReady
    }
    private var canChangeClocks: Bool {
        clocksAvailable && !statusStore.isBusy && stormStore.activeStormID.map { statusStore.knownStormIDs.contains($0) && !statusStore.sealedStormIDs.contains($0) } == true
    }

    private let supervisorPhone =
    ""
    
    private let timer =
    Timer.publish(
        every: 1,
        on: .main,
        in: .common
    )
    .autoconnect()
    
    private var activeDrivers: [CrewDriver] {

        driverStore.drivers
            .filter { driver in

                guard driver.isActive else {
                    return false
                }

                if let supervisorCategory {

                    return effectiveCategory(
                        for: driver
                    ) == supervisorCategory
                }

                return true
            }
            .sorted {
                $0.name < $1.name
            }
    }
    
    private var filteredActiveDrivers:
    [CrewDriver] {
        
        let text =
        searchText.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        
        return activeDrivers.filter { driver in
            
            let matchesSearch =
            text.isEmpty ||
            driver.name
                .localizedCaseInsensitiveContains(
                    text
                ) ||
            driver.truckNumber
                .localizedCaseInsensitiveContains(
                    text
                )
            
            guard matchesSearch else {
                return false
            }
            
            let matchesGroup: Bool
            
            let category =
                effectiveCategory(
                    for: driver
                )
            
            switch crewGroupFilter {
                
            case .all:
                matchesGroup = true

            case .plowOnly:
                matchesGroup =
                    category == .plowOnly

            case .littleTrucks:
                matchesGroup =
                    category == .littleTrucks

            case .bigTrucks:
                matchesGroup =
                    category == .bigTrucks

            case .equipment:
                matchesGroup =
                    category == .equipment
            }
            
            guard matchesGroup else {
                return false
            }
            
            let block =
            statusStore.activeBlock(
                for: driver.id, stormID: stormStore.activeStormID
            )
            
            guard clocksAvailable else { return true }
            switch statusFilter {
                
            case .all:
                return true
                
            case .push:
                return block?.status == .push
                
            case .standby:
                return block?.status == .standby
                
            case .broke:
                return block?.status == .broke
                
            case .offDuty:
                return block == nil
            }
        }
    }
    
    private var crewPushHours: Double {
        
        activeDrivers.reduce(0) { total, driver in
            
            let totals =
            stormStore.activeStormID.map {
                
                statusStore.totals(
                    for: driver.id,
                    stormID: $0
                )
                
            } ?? (
                push: 0,
                standby: 0,
                broke: 0
            )
            
            return total + totals.push
        }
    }
    
    private var crewStandbyHours: Double {
        
        activeDrivers.reduce(0) { total, driver in
            
            let totals =
            stormStore.activeStormID.map {
                
                statusStore.totals(
                    for: driver.id,
                    stormID: $0
                )
                
            } ?? (
                push: 0,
                standby: 0,
                broke: 0
            )
            
            return total + totals.standby
        }
    }
    
    private var crewBrokeHours: Double {
        
        activeDrivers.reduce(0) { total, driver in
            
            let totals =
            stormStore.activeStormID.map {
                
                statusStore.totals(
                    for: driver.id,
                    stormID: $0
                )
                
            } ?? (
                push: 0,
                standby: 0,
                broke: 0
            )
            
            return total + totals.broke
        }
    }
    
    private var crewTotalHours: Double {
        
        crewPushHours +
        crewStandbyHours +
        crewBrokeHours
    }
    
    var body: some View {
        
        List {
            if mapAssignmentStore.refreshFailed {
                Section { MapSyncWarning(store: mapAssignmentStore) }
            }
            Section("Current Storm") {
                if let storm = stormStore.activeStorm {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "snowflake")
                            .font(.title2)
                            .foregroundStyle(.blue)
                            .frame(width: 40, height: 40)
                            .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(storm.name).font(.headline)
                            Text("Started \(storm.start.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                            if let end = storm.end {
                                Text("Ended \(end.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    if canManageTimes {
                        Button(role: .destructive) {
                            showingEndStormConfirmation = true
                        } label: {
                            Label("End Storm", systemImage: "stop.circle")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        .disabled(!clocksAvailable || statusStore.isBusy)
                    }
                } else {
                    Text("No active storm").foregroundStyle(.secondary)
                    if canManageTimes {
                        Button("Start New Storm") { showingNewStorm = true }
                    }
                }
                if canManageTimes {
                    HStack(spacing: 10) {
                        if statusStore.isBusy {
                            ProgressView()
                            Text("Syncing clocks…")
                        } else if statusStore.errorMessage != nil {
                            Label("Clock sync needs attention", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        } else if let last = statusStore.lastSync {
                            Label("Updated \(last.formatted(date: .omitted, time: .standard))", systemImage: "checkmark.icloud")
                                .foregroundStyle(.secondary)
                        } else {
                            Label("Waiting for shared clocks", systemImage: "icloud")
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button {
                            Task { await refreshClocks() }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .disabled(statusStore.isBusy)
                        .accessibilityLabel("Refresh Shared Clocks")
                    }
                    .font(.subheadline)
                    if let message = statusStore.errorMessage {
                        Text(message).font(.caption).foregroundStyle(.orange)
                    }
                    if let id = stormStore.activeStormID, statusStore.isReady && !statusStore.knownStormIDs.contains(id) {
                        Label("New storm not yet confirmed. Refresh shared clocks.", systemImage: "icloud.and.arrow.down").foregroundStyle(.orange)
                    }
                    if let id = stormStore.activeStormID, statusStore.sealedStormIDs.contains(id) {
                        Label("Clocks closed. Finish ending the storm.", systemImage: "lock").foregroundStyle(.orange)
                    }
                }
            }

            Section("Drivers") {
                
                HStack {
                    
                    Image(
                        systemName: "magnifyingglass"
                    )
                    .foregroundStyle(.secondary)
                    
                    TextField(
                        "Search driver or truck",
                        text: $searchText
                    )
                    
                    if searchText.isEmpty == false {
                        
                        Button {
                            
                            searchText = ""
                            
                        } label: {
                            
                            Image(
                                systemName:
                                    "xmark.circle.fill"
                            )
                            .foregroundStyle(
                                .secondary
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                
                if supervisorCategory == nil || clocksAvailable {
                    HStack(alignment: .center, spacing: 12) {
                        crewFilterMenu
                        clockFilterMenu
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Text("\(filteredActiveDrivers.count) of \(activeDrivers.count) drivers")
                        .font(.caption).foregroundStyle(.secondary)
                    if supervisorCategory == nil && crewGroupFilter != .all && canManageTimes {
                        Text("Set status for \(filteredActiveDrivers.count) matching drivers")
                            .font(.subheadline.weight(.semibold))
                        BoardClockActions(
                            selectedStatus: nil,
                            highlightsSelection: false,
                            enabled: !filteredActiveDrivers.isEmpty && canChangeClocks
                        ) { status in
                            if let status { setFilteredGroupStatus(status) }
                            else { setFilteredGroupOffDuty() }
                        }
                    }
                }
            }

            if activeDrivers.isEmpty {
                
                ContentUnavailableView(
                    "No Active Drivers",
                    systemImage:
                        "person.crop.circle.badge.clock",
                    description:
                        Text(
                            "Turn drivers on in the Drivers screen."
                        )
                )
                
            } else if filteredActiveDrivers.isEmpty {
                ContentUnavailableView("No Matching Drivers", systemImage: "magnifyingglass", description: Text("Try a different search or filter."))
            } else {
                ForEach(filteredActiveDrivers) { driver in
                    Section {
                        DriverStatusCard(
                            driver:
                                driver,

                            canEdit:
                                canEdit,
                            showClock: clocksAvailable,
                            canChangeClock: canChangeClocks,

                            activeBlock:
                                statusStore
                                    .activeBlock(
                                        for:
                                            driver.id,
                                        stormID: stormStore.activeStormID
                                    ),
                            totals:
                                stormStore.activeStormID.map {

                                    statusStore.totals(
                                        for: driver.id,
                                        stormID: $0
                                    )

                                } ?? (
                                    push: 0,
                                    standby: 0,
                                    broke: 0
                                ),
                            now:
                                now,

                            hasActiveStorm:
                                stormStore.activeStormID != nil,


                            mapAssignments:
                                stormStore.activeStormID.map { stormID in

                                    mapAssignmentStore.currentAssignments(
                                        driverID: driver.id,
                                        stormID: stormID
                                    )
                                } ?? [],

                            onAssignMap: {

                                assigningDriver =
                                driver
                            },

                            mapAcknowledgements:
                                Dictionary(
                                    acknowledgementStore
                                        .acknowledgements
                                        .map {
                                            (
                                                $0.assignmentID,
                                                $0
                                            )
                                        },
                                    uniquingKeysWith: {
                                        _,
                                        newer in

                                        newer
                                    }
                                ),


                            onFinishMap: { assignment in

                                guard canManageTimes, !isEndingStorm,
                                      !finishingMapIDs.contains(assignment.id),
                                      !validatingMapCheckIDs.contains(assignment.id),
                                      !reviewRequestStore.requestingAssignmentIDs.contains(assignment.id),
                                      let expectedRequest = reviewRequestStore.request(for: assignment.id) else {
                                    return
                                }

                                finishingMapIDs.insert(assignment.id)

                                Task {
                                    defer {
                                        finishingMapIDs.remove(assignment.id)
                                    }

                                    do {
                                        guard await mapAssignmentStore.syncFromCloud() else {
                                            finishMapError = "Map assignments could not be refreshed. Try again."
                                            return
                                        }
                                        try await inspectionStore.refreshConfirmed()
                                        try await reviewRequestStore.refreshConfirmed()
                                        guard canManageTimes, !isEndingStorm,
                                              stormStore.activeStormID == assignment.stormID,
                                              mapAssignmentStore.activeAssignments.contains(where: { $0.id == assignment.id }),
                                              reviewRequestStore.request(for: assignment.id)?.id == expectedRequest.id,
                                              inspectionStore.latestInspection(for: expectedRequest.id)?.progress == .done else {
                                            finishMapError = "The latest supervisor check must be Done before finishing Map \(assignment.mapNumber)."
                                            return
                                        }
                                        try await completionStore.finish(
                                            assignment,
                                            completedBy: currentUser?.name ?? "Admin"
                                        )

                                        print(
                                            "✅ Map completion recorded:",
                                            assignment.mapNumber
                                        )

                                    } catch {
                                        finishMapError =
                                        "Map \(assignment.mapNumber): \(error.localizedDescription)"

                                        print(
                                            "❌ Map completion failed:",
                                            error
                                        )
                                    }
                                }
                            },

                            latestRequests: MapReviewRequest.latestByAssignment(reviewRequestStore.requests),
                            requestingMapIDs: reviewRequestStore.requestingAssignmentIDs.union(validatingMapCheckIDs).union(finishingMapIDs),
                            onRequestMapCheck: { assignment, previousID in
                                guard canManageTimes, !isEndingStorm,
                                      !finishingMapIDs.contains(assignment.id),
                                      validatingMapCheckIDs.insert(assignment.id).inserted else { return }
                                Task {
                                    defer { validatingMapCheckIDs.remove(assignment.id) }
                                    guard await mapAssignmentStore.syncFromCloud(),
                                          canManageTimes,
                                          stormStore.activeStormID == assignment.stormID,
                                          mapAssignmentStore.activeAssignments.contains(where: {
                                              $0.id == assignment.id &&
                                              $0.driverID == driver.id &&
                                              $0.mapNumber == assignment.mapNumber
                                          }) else {
                                        mapCheckError = "This map assignment could not be confirmed. Refresh and try again."
                                        return
                                    }
                                    do {
                                        try await reviewRequestStore.requestReviewConfirmed(assignment: assignment, after: previousID)
                                    } catch {
                                        mapCheckError = "Map \(assignment.mapNumber): \(error.localizedDescription)"
                                    }
                                }
                            },

                            onOpenMap: { mapNumber in

                                guard let stormID =
                                    stormStore.activeStormID
                                else {
                                    return
                                }

                                openingMap =
                                    MapNumberSelection(
                                        number: mapNumber,
                                        stormID: stormID
                                    )
                            },

                            onPush: { changeClocks([driver.id], to: .push) },
                            onStandby: { changeClocks([driver.id], to: .standby) },
                            onBroke: { changeClocks([driver.id], to: .broke) },
                            onOffDuty: { changeClocks([driver.id], to: nil) },
                            onHistory: { historyDriver = driver },
                            inspections:
                                inspectionStore.inspections
                        )

                    }
                }
            }

            if clocksAvailable && activeDrivers.isEmpty == false {
                
                Section {
                    DisclosureGroup("Crew Totals") {
                    
                    LabeledContent("Active Drivers") {
                        
                        Text(
                            "\(activeDrivers.count)"
                        )
                    }
                    
                    LabeledContent("Push") {
                        
                        Text(
                            "\(crewPushHours, specifier: "%.2f") hrs"
                        )
                    }
                    
                    LabeledContent("Standby") {
                        
                        Text(
                            "\(crewStandbyHours, specifier: "%.2f") hrs"
                        )
                    }
                    
                    LabeledContent("Broke") {
                        
                        Text(
                            "\(crewBrokeHours, specifier: "%.2f") hrs"
                        )
                    }
                    
                    LabeledContent("Total Crew Hours") {
                        
                        Text(
                            "\(crewTotalHours, specifier: "%.2f") hrs"
                        )
                        .fontWeight(.bold)
                    }
                    }
                }
            }
        }
        .navigationTitle("Status Board")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isEndingStorm)
        .overlay {
            if isEndingStorm {
                ProgressView("Closing storm…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .refreshable {
            await reviewRequestStore.syncFromCloud()
            await mapAssignmentStore.syncFromCloud()
            await acknowledgementStore.syncFromCloud()
            
            await inspectionStore.syncFromCloud()
            
            await stormStore.syncFromCloud()
            
            await refreshClocks()
            print("✅ Status Board refreshed")
        }
        .alert(
            "Unable to Finish",
            isPresented: Binding(
                get: { finishMapError != nil },
                set: {
                    if !$0 {
                        finishMapError = nil
                    }
                }
            )
        ) {
            Button("OK") {
                finishMapError = nil
            }
        } message: {
            Text(finishMapError ?? "")
        }
        .task {
            await reviewRequestStore.syncFromCloud()
            await mapAssignmentStore
                .syncFromCloud()
            
            await inspectionStore.syncFromCloud()

            await acknowledgementStore
                .syncFromCloud()
            
            await stormStore
                .syncFromCloud()
            await refreshClocks()
        }
        .task {
            guard canManageTimes else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { break }
                if !isEndingStorm && !statusStore.isBusy { await refreshClocks() }
                await reviewRequestStore.syncFromCloud()
                await inspectionStore.syncFromCloud()
            }
        }
        .alert("Clock change not confirmed", isPresented: Binding(
            get: { clockActionError != nil }, set: { if !$0 { clockActionError = nil } }
        )) {
            Button("OK") { clockActionError = nil }
        } message: { Text(clockActionError ?? "") }
        .alert(
            "End Storm?",
            isPresented:
                $showingEndStormConfirmation
        ) {

            Button(
                "Cancel",
                role: .cancel
            ) {
            }

            Button(
                "End Storm",
                role: .destructive
            ) {

                guard let stormID =
                    stormStore.activeStormID
                else {
                    return
                }

                Task {

                    guard canManageTimes, !isEndingStorm, !statusStore.isBusy else { return }
                    guard finishingMapIDs.isEmpty, validatingMapCheckIDs.isEmpty,
                          reviewRequestStore.requestingAssignmentIDs.isEmpty else {
                        finishMapError = "Wait for the map to finish saving, then try again."
                        return
                    }
                    isEndingStorm = true
                    defer { isEndingStorm = false }
                    guard let storm =
                        stormStore.activeStorm
                    else {
                        return
                    }

                    guard await mapAssignmentStore.syncFromCloud(),
                          stormStore.activeStormID == stormID else {
                        finishMapError = "Storm remains open. Refresh the board and try again."
                        return
                    }
                    // Seal the shared ledger before report/closure. If later
                    // work fails, retry End Storm using the same sealed timestamp.
                    guard await statusStore.syncFromCloud(admin: currentUser) else {
                        finishMapError = "Storm remains open: shared clocks could not be refreshed."
                        return
                    }
                    let stormEnd: Date
                    do {
                        stormEnd = try await statusStore.sealStorm(stormID, admin: currentUser)
                    } catch {
                        finishMapError = "Cannot close shared clocks. Refresh and retry. \(error.localizedDescription)"
                        return
                    }
                    // Refresh checks before exporting so an older approval is
                    // never presented as the result of an outstanding recheck.
                    do {
                        try await reviewRequestStore.refreshConfirmed()
                        try await inspectionStore.refreshConfirmed()
                    } catch {
                        finishMapError = "Map checks could not be refreshed. Shared clocks are closed; retry End Storm."
                        return
                    }
                    let reportBlocks = statusStore.blocks
                    let reportMaps = mapAssignmentStore.reportAssignments.map { item in
                        var copy = item
                        if copy.stormID == stormID && copy.completedAt == nil { copy.completedAt = stormEnd }
                        return copy
                    }

                    var exportURL: URL?

                    do {

                        exportURL =
                            try CSVExporter
                            .buildStormStatusCSV(
                                stormName:
                                    storm.name,
                                stormStart:
                                    storm.start,
                                stormEnd:
                                    stormEnd,
                                drivers:
                                    driverStore.drivers,
                                users:
                                    userStore.users,
                                blocks:
                                    reportBlocks,
                                assignments:
                                    reportMaps,
                                acknowledgements:
                                    acknowledgementStore.acknowledgements,
                                inspections:
                                    MapReviewRequest.currentInspections(requests: reviewRequestStore.requests,
                                                                        inspections: inspectionStore.inspections),
                                stormID:
                                    stormID
                            )

                        print(
                            "📄 Storm CSV created:",
                            exportURL?.lastPathComponent
                                ?? ""
                        )

                    } catch {

                        finishMapError = "Report failed. Shared clocks are closed; retry End Storm. \(error.localizedDescription)"
                        return
                    }

                    do {
                        try await mapAssignmentStore.finishAssignments(
                            for: stormID, at: stormEnd, completedBy: currentUser?.name ?? "Admin"
                        )
                    } catch {
                        finishMapError = "Storm remains open. Some maps may already be closed. Refresh and retry. \(error.localizedDescription)"
                        return
                    }
                    guard stormStore.activeStormID == stormID else {
                        finishMapError = "The active storm changed. Refresh the board."
                        return
                    }
                    do {
                        try await stormStore.endStorm(id: stormID, at: stormEnd)
                    } catch {
                        finishMapError = "Maps closed. Storm closure was not confirmed. Refresh before retrying. \(error.localizedDescription)"
                        return
                    }


                    if let exportURL {
                        stormShareItem = StormShareItem(url: exportURL)
                    }
                }
            }

        } message: {

            Text(
                "This first closes shared driver clocks, then closes maps and the storm. If closure fails, retry End Storm; clock time will remain stopped. Reports exclude older device-local hours."
            )
        }
        .onReceive(
            timer
        ) {
            now = $0
        }

        .onReceive(
            NotificationCenter.default.publisher(
                for:
                    .mapAcknowledgementNotificationReceived
            )
        ) { _ in

            Task {

                print(
                    "🔄 Refreshing map acknowledgements after push"
                )

                let previousCount =
                    acknowledgementStore
                        .acknowledgements
                        .count

                for attempt in 1...4 {

                    await acknowledgementStore
                        .syncFromCloud()

                    await mapAssignmentStore
                        .syncFromCloud()

                    if acknowledgementStore
                        .acknowledgements
                        .count > previousCount {

                        print(
                            "✅ New acknowledgement found on attempt",
                            attempt
                        )

                        break
                    }

                    print(
                        "⏳ Acknowledgement not visible yet, attempt",
                        attempt
                    )

                    try? await Task.sleep(
                        for: .seconds(2)
                    )
                }
            }
        }
        .sheet(
            isPresented:
                $showingNewStorm
        ) {
            
            NewStormView(
                onSave: { name in
                    
                    stormStore.startStorm(
                        name: name
                    )
                }
            )
        }
        .sheet(
            item:
                $historyDriver
        ) { driver in
            
            NavigationStack {
                
                DriverHistoryView(
                    driver:
                        driver,
                    statusStore:
                        statusStore,
                    admin: currentUser
                )
            }
        }
        .sheet(
            item: $openingMap
        ) { selection in
            
            NavigationStack {
                
                VDOTSnowMapNativeView(
                    initialMapNumber:
                        selection.number,
                    stormID:
                        selection.stormID,
                    currentUser:
                        currentUser
                )
            }
        }
        .alert("Map Check Not Confirmed", isPresented: Binding(
            get: { mapCheckError != nil },
            set: { if !$0 { mapCheckError = nil } }
        )) {
            Button("OK") { mapCheckError = nil }
        } message: { Text(mapCheckError ?? "") }
        .sheet(
            item:
                $assigningDriver
        ) { driver in
            
            if let stormID =
                stormStore.activeStormID {
                
                AssignMapView(
                    driver:
                        driver,
                    stormID:
                        stormID,
                    assignmentStore:
                        mapAssignmentStore
                )
            }
        }
        .sheet(item: $stormShareItem) { item in
            ShareSheet(items: [item.url])
        }
    }
    
    @ViewBuilder private var crewFilterMenu: some View {
        if supervisorCategory == nil {
            Menu {
                Picker("Crew group", selection: $crewGroupFilter) {
                    ForEach(CrewGroupFilter.allCases) { group in
                        Text(group.displayName).tag(group)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.2")
                    Text("Group: \(crewGroupFilter.displayName)")
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline)
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
        }
    }

    @ViewBuilder private var clockFilterMenu: some View {
        if clocksAvailable {
            Menu {
                Picker("Clock status", selection: $statusFilter) {
                    ForEach(StatusFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease")
                    Text("Status: \(statusFilter.rawValue)")
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline)
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
        }
    }

    private func refreshClocks() async {
        guard canManageTimes, !statusStore.isBusy else { return }
        await statusStore.syncFromCloud(admin: currentUser)
    }

    private func changeClocks(_ ids: [UUID], to status: BlockType?) {
        guard canChangeClocks, let stormID = stormStore.activeStormID, !ids.isEmpty else { return }
        Task {
            do {
                try await statusStore.setStatus(driverIDs: ids, stormID: stormID, to: status, admin: currentUser)
            } catch {
                clockActionError = error.localizedDescription
            }
        }
    }

    private func setFilteredGroupStatus(_ status: BlockType) {
        changeClocks(filteredActiveDrivers.map(\.id), to: status)
    }

    private func setFilteredGroupOffDuty() {
        changeClocks(filteredActiveDrivers.map(\.id), to: nil)
    }

    private func effectiveCategory(
        for driver: CrewDriver
    ) -> CrewCategory {

        if let user =
            userStore.users.first(
                where: { user in

                    let effectiveUser =
                        roleAssignmentStore
                            .effectiveUser(
                                from: user
                            )

                    return effectiveUser.driverID ==
                        driver.id
                }
            ) {

            return roleAssignmentStore
                .effectiveUser(
                    from: user
                )
                .category
                ?? driver.category
        }

        return driver.category
    }
}

private struct MapNumberSelection:
    Identifiable {

    let id = UUID()

    let number: String
    let stormID: UUID
}

private struct NewStormView: View {
    
    @Environment(\.dismiss)
    private var dismiss
    
    @State private var name =
    ""
    
    let onSave:
    (String) -> Void
    
    var body: some View {
        
        NavigationStack {
            
            Form {
                
                TextField(
                    "Storm Name",
                    text: $name
                )
            }
            .navigationTitle(
                "New Storm"
            )
            .toolbar {
                
                ToolbarItem(
                    placement:
                            .cancellationAction
                ) {
                    
                    Button(
                        "Cancel"
                    ) {
                        
                        dismiss()
                    }
                }
                
                ToolbarItem(
                    placement:
                            .confirmationAction
                ) {
                    
                    Button(
                        "Start"
                    ) {
                        
                        onSave(
                            name
                        )
                        
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct DriverStatusCard: View {
    
    let driver:
    CrewDriver
    
    let canEdit: Bool
    let showClock: Bool
    let canChangeClock: Bool
    
    let activeBlock:
    DriverStatusBlock?
    
    let totals: (
        push: Double,
        standby: Double,
        broke: Double
    )
    
    let now:
    Date
    
    let hasActiveStorm: Bool
    
    let mapAssignments:
    [DriverMapAssignment]
    
    let onAssignMap:
    () -> Void
    
    let mapAcknowledgements:
        [UUID: MapAssignmentAcknowledgement]
    
    let onFinishMap:
    (DriverMapAssignment) -> Void
    
    let latestRequests: [UUID: MapReviewRequest]
    let requestingMapIDs: Set<UUID>
    let onRequestMapCheck: (DriverMapAssignment, UUID?) -> Void
    
    let onOpenMap:
    (String) -> Void
    
    let onPush:
    () -> Void
    
    let onStandby:
    () -> Void
    
    let onBroke:
    () -> Void
    
    let onOffDuty:
    () -> Void
    let onHistory: () -> Void
    
    let inspections:
        [MapReviewInspection]
    
    private var elapsedHours:
    Double {
        
        guard
            let activeBlock
        else {
            return 0
        }
        
        return max(
            0,
            now.timeIntervalSince(
                activeBlock.startTime
            ) / 3600
        )
    }
    
    private var totalHours: Double {
        totals.push +
        totals.standby +
        totals.broke
    }
    
    private var hasAcknowledgedMap: Bool {

        mapAssignments.contains {
            mapAcknowledgements[
                $0.id
            ] != nil
        }
    }
    
    private var statusColor: Color {
        switch activeBlock?.status {
        case .some(.push): return .green
        case .some(.standby): return .orange
        case .some(.broke): return .red
        case .none: return .gray
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    driverIdentity
                    Spacer(minLength: 8)
                    if showClock { statusBadge }
                }
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(driver.name).font(.headline)
                        Text(driver.truckNumber.isEmpty ? "No Truck" : "Truck \(driver.truckNumber)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if showClock { statusBadge }
                }
            }
            if showClock {
                BoardClockActions(
                    selectedStatus: activeBlock?.status,
                    highlightsSelection: true,
                    enabled: canChangeClock
                ) { status in
                    switch status {
                    case .some(.push): onPush()
                    case .some(.standby): onStandby()
                    case .some(.broke): onBroke()
                    case .none: onOffDuty()
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        hourCell("Push", totals.push)
                        hourCell("Standby", totals.standby)
                        hourCell("Broke", totals.broke)
                        hourCell("Total", totalHours, emphasized: true)
                    }
                    VStack(spacing: 8) {
                        HStack(spacing: 12) {
                            hourCell("Push", totals.push)
                            hourCell("Standby", totals.standby)
                        }
                        HStack(spacing: 12) {
                            hourCell("Broke", totals.broke)
                            hourCell("Total", totalHours, emphasized: true)
                        }
                    }
                }
                .padding(10)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            if hasActiveStorm && !mapAssignments.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Assigned Maps").font(.caption.bold())

                    ForEach(
                        mapAssignments
                    ) { assignment in

                        HStack {

                            Button {

                                onOpenMap(
                                    assignment.mapNumber
                                )

                            } label: {

                                VStack(
                                    alignment: .leading,
                                    spacing: 3
                                ) {
                                    
                                    Label(
                                        "Map \(assignment.mapNumber)",
                                        systemImage: "map"
                                    )
                                    .font(.subheadline)
                                    
                                    if let acknowledgement =
                                        mapAcknowledgements[
                                            assignment.id
                                        ] {
                                        
                                        Label(
                                            "Acknowledged \(acknowledgement.acknowledgedAt.formatted(date: .omitted, time: .shortened))",
                                            systemImage:
                                                "checkmark.circle.fill"
                                        )
                                        .font(.caption)
                                        .foregroundStyle(
                                            .green
                                        )
                                        
                                    } else {
                                        
                                        Text(
                                            "Waiting for acknowledgment"
                                        )
                                        .font(.caption)
                                        .foregroundStyle(
                                            .orange
                                        )
                                    }
                                }
                                
                                if let inspection =
                                    latestInspection(
                                        for: assignment
                                    ) {

                                    Label(
                                        "Supervisor: \(inspection.progress.rawValue)",
                                        systemImage:
                                            inspection.progress == .done
                                            ? "checkmark.seal.fill"
                                            : "gauge.with.dots.needle.50percent"
                                    )
                                    .font(
                                        .caption
                                    )
                                    .foregroundStyle(
                                        inspection.progress == .done
                                        ? .green
                                        : .orange
                                    )
                                }
                            }
                            .buttonStyle(.plain)

                            Spacer(minLength: 4)

                            if canEdit {

                                let request = latestRequests[assignment.id]
                                let approved = latestInspection(for: assignment)?.progress == .done
                                let busy = requestingMapIDs.contains(assignment.id)
                                let pending = request != nil && !approved
                                Button {
                                    onRequestMapCheck(assignment, request?.id)
                                } label: {
                                    Label(
                                        busy ? "Working…" : (pending ? "Requested" : (approved ? "Recheck" : "Map Check")),
                                        systemImage: pending ? "checkmark.circle" : (approved ? "arrow.clockwise" : "checkmark.shield")
                                    )
                                    .font(.subheadline)
                                }
                                .buttonStyle(.bordered)
                                .disabled(busy || pending)

                                Button("Finish") {

                                    onFinishMap(
                                        assignment
                                    )
                                }
                                .buttonStyle(
                                    .bordered
                                )
                                .disabled(
                                    busy || !approved
                                )
                            }
                        }
                    }
                }
            }
            if showClock || (hasActiveStorm && canEdit) {
                Divider()
                HStack(spacing: 12) {
                    historyAction
                    assignAction
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(
            .vertical,
            6
        )
        .padding(
            .horizontal,
            8
        )
        .background {

            if hasAcknowledgedMap {

                Color.green
                    .opacity(0.12)

            } else if !mapAssignments.isEmpty {

                Color.orange
                    .opacity(0.10)
            }
        }
        .clipShape(
            RoundedRectangle(
                cornerRadius: 10
            )
        )
    }
    
    @ViewBuilder private var historyAction: some View {
        if showClock {
            Button(action: onHistory) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("Time History")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline)
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("View or edit time history for \(driver.name)")
        }
    }

    @ViewBuilder private var assignAction: some View {
        if hasActiveStorm && canEdit {
            Button(action: onAssignMap) {
                HStack(spacing: 6) {
                    Image(systemName: "map.fill")
                    Text("Assign Map")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
        }
    }

    private var driverIdentity: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(driver.name).font(.headline)
                .fixedSize(horizontal: true, vertical: false)
            Text(driver.truckNumber.isEmpty ? "No Truck" : "Truck \(driver.truckNumber)")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var statusBadge: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(activeBlock?.status.rawValue ?? "OFF DUTY")
                    .font(.caption.weight(.bold))
                    .fixedSize()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(statusColor.opacity(0.16), in: Capsule())
            if activeBlock != nil {
                Text("\(elapsedHours, specifier: "%.2f") hrs running")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func hourCell(_ label: String, _ hours: Double, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text("\(hours, specifier: "%.2f") h")
                .font(.subheadline.weight(emphasized ? .bold : .medium))
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func latestInspection(
        for assignment:
            DriverMapAssignment
    ) -> MapReviewInspection? {

        guard let request = latestRequests[assignment.id] else { return nil }
        return inspections
            .filter {
                $0.assignmentID == assignment.id && $0.requestID == request.id
            }
            .sorted {
                $0.checkedAt >
                    $1.checkedAt
            }
            .first
    }
}



// Large, adaptive touch targets keep status labels intact on compact iPhones.
// The same callbacks and authorization/disabled states are used for individual
// and filtered-group clock actions.
private struct BoardClockActions: View {
    let selectedStatus: BlockType?
    let highlightsSelection: Bool
    let enabled: Bool
    let onSelect: (BlockType?) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                push
                standby
                broke
                offDuty
            }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    push
                    standby
                }
                HStack(spacing: 8) {
                    broke
                    offDuty
                }
            }
            VStack(spacing: 8) {
                push
                standby
                broke
                offDuty
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.48)
    }

    private var push: some View { action("Push", status: .push, color: .green) }
    private var standby: some View { action("Standby", status: .standby, color: .orange) }
    private var broke: some View { action("Broke", status: .broke, color: .red) }
    private var offDuty: some View { action("Off Duty", status: nil, color: .gray) }

    private func action(_ label: String, status: BlockType?, color: Color) -> some View {
        let selected = highlightsSelection && selectedStatus == status
        return Button {
            onSelect(status)
        } label: {
            HStack(spacing: 4) {
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(color) }
                Text(label)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 8)
            .frame(minWidth: 75, maxWidth: .infinity, minHeight: 44)
            .background(
                selected ? color.opacity(0.20) : Color.secondary.opacity(0.10),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? color : Color.clear, lineWidth: 1.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
