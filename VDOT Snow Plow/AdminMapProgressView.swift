
import SwiftUI

struct AdminMapProgressView: View {
    let adminName: String
    @ObservedObject var driverStore: CrewDriverStore
    @Environment(\.scenePhase) private var phase
    
    @StateObject private var assignmentStore =
    DriverMapAssignmentStore.shared
    
    @StateObject private var progressStore =
    MapProgressStore()
    
    @State private var currentStorm: Storm?
    @State private var checks: [UUID: MapReviewInspection] = [:]
    @State private var historyError: String?
    @State private var refreshID = UUID()
    @State private var isLoading = true
    
    @State private var selectedFilter: MapProgressFilter = .all
    @State private var searchText = ""
    
    private enum MapProgressFilter: String, CaseIterable {
        case all = "All"
        case openedUp = "Opened Up"
        case done = "Done"
        case finished = "Finished"
    }
    
    @State private var mapToClear: MapProgressGroup?
    @State private var clearError: String?
    
    private var activeAssignments: [DriverMapAssignment] {
        assignmentStore.activeAssignments
    }

    private func driverName(_ id: UUID) -> String {
        driverStore.drivers.first { $0.id == id }?.name ?? "Driver • \(id.uuidString.prefix(6))"
    }

    private func stage(for id: UUID, on map: MapProgressGroup) -> MapProgressStage {
        progressStore.currentProgress(stormID: map.stormID, mapNumber: map.mapNumber,
                                      driverID: id, since: map.starts[id] ?? .distantPast)?.stage ?? .notStarted
    }

    private var mapGroups: [MapProgressGroup] {
        
        let grouped = Dictionary(
            grouping: activeAssignments,
            by: {
                MapProgressKey(
                    stormID: $0.stormID,
                    mapNumber: $0.mapNumber
                )
            }
        )
        
        return grouped.map { key, assignments in
            
            MapProgressGroup(
                stormID: key.stormID,
                mapNumber: key.mapNumber,
                starts: Dictionary(assignments.map { ($0.driverID, $0.assignedAt) }, uniquingKeysWith: { max($0, $1) })
            )
        }
        .sorted {
            if $0.stormID == $1.stormID {
                return $0.mapNumber.localizedStandardCompare(
                    $1.mapNumber
                ) == .orderedAscending
            }
            
            return $0.stormID.uuidString <
                $1.stormID.uuidString
        }
    }
    
    
    private var filteredMapGroups: [MapProgressGroup] {
        
        mapGroups.filter { map in
            
            let stage = progressStore.mapStage(map.driverIDs.map { self.stage(for: $0, on: map) })

            let matchesFilter: Bool
            
            switch selectedFilter {
            case .all:
                matchesFilter = true
            case .openedUp:
                matchesFilter = stage == .openedUp
            case .done:
                matchesFilter = stage == .done
            case .finished:
                matchesFilter = false
            }
            
            let query = searchText.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            
            return matchesFilter &&
            (query.isEmpty ||
             map.mapNumber.localizedCaseInsensitiveContains(query))
        }
    }
    
    var body: some View {
        
        List {
            
            Picker("Filter Maps", selection: $selectedFilter) {
                
                ForEach(MapProgressFilter.allCases, id: \.self) { filter in
                    
                    Text(filter.rawValue)
                        .tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)

            MapSyncWarning(store: assignmentStore)
            if selectedFilter == .finished {
                finishedSection
            } else {
                Section {
                
                    if progressStore.refreshFailed {
                        Label("Progress may be out of date. Pull down to retry.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    if filteredMapGroups.isEmpty && !isLoading && !assignmentStore.refreshFailed {
                        ContentUnavailableView(
                            mapGroups.isEmpty ? "No active maps" : "No matching maps",
                            systemImage: "map",
                            description: Text(mapGroups.isEmpty ? "Pull down to check for assignments." : "Try another number or select All.")
                        )
                    }
                    ForEach(filteredMapGroups) { map in
                        progressRow(map)
                        .swipeActions(edge: .trailing) {
                        
                            Button("Clear", role: .destructive) {
                                mapToClear = map
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Map Progress")
        .searchable(
            text: $searchText,
            prompt: "Search Map Number"
        )
        .confirmationDialog(
            "Clear progress for Map \(mapToClear?.mapNumber ?? "")?",
            isPresented: Binding(
                get: { mapToClear != nil },
                set: { if !$0 { mapToClear = nil } }
            ),
            titleVisibility: .visible
        ) {
            
            Button(
                "Clear Entire Map",
                role: .destructive
            ) {
                
                guard let map = mapToClear else {
                    return
                }
                
                mapToClear = nil
                
                Task {
                    do {
                        try await progressStore.clearProgress(
                            stormID: map.stormID,
                            mapNumber: map.mapNumber,
                            resetBy: adminName
                        )
                    } catch {
                        clearError = error.localizedDescription
                    }
                }
            }
            
            Button("Cancel", role: .cancel) {
                mapToClear = nil
            }
            
        } message: {
            
            Text(
                "All assigned drivers will need to confirm their road progress again."
            )
        }
        .alert(
            "Unable to Clear Progress",
            isPresented: Binding(
                get: { clearError != nil },
                set: { if !$0 { clearError = nil } }
            )
        ) {
            Button("OK") {
                clearError = nil
            }
        } message: {
            Text(clearError ?? "")
        }
        .overlay {
            
            if isLoading {
                ProgressView("Loading map progress...")
            }
        }
        .task(id: phase) {
            if phase == .active { await refresh() }
        }
        .onChange(of: selectedFilter) { _, _ in
            Task { await refresh() }
        }
        .refreshable {
            await refresh()
        }
    }
    
    private func progressRow(_ map: MapProgressGroup) -> some View {
        let ids = map.driverIDs.sorted { driverName($0) < driverName($1) }
        let stages = ids.map { self.stage(for: $0, on: map) }
        let stage = progressStore.mapStage(stages)
        let opened = stages.filter { $0 != .notStarted }.count
        let done = stages.filter { $0 == .done }.count
        return DisclosureGroup {
            ForEach(ids, id: \.self) { id in
                LabeledContent(driverName(id), value: self.stage(for: id, on: map).rawValue)
                    .font(.subheadline)
            }
            Button("Clear entire map", role: .destructive) { mapToClear = map }
                .buttonStyle(.bordered)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Map \(map.mapNumber)").font(.headline)
                Text(stage == .notStarted && opened > 0 ? "Waiting for drivers" : stage.rawValue)
                    .font(.subheadline.bold())
                Text("Opened \(opened)/\(ids.count)   •   Curb to curb \(done)/\(ids.count)")
                    .font(.subheadline)
            }
        }
        .tint(stage == .notStarted ? Color.black : Color.white)
        .foregroundStyle(stage == .notStarted ? Color.black : Color.white)
        .padding(12)
        .background(
            stage == .done
            ? Color(red: 0.02, green: 0.42, blue: 0.23)
            : stage == .openedUp
            ? Color(red: 0.04, green: 0.32, blue: 0.68)
            : Color.white
        )
        .clipShape(
            RoundedRectangle(
                cornerRadius: 10
            )
        )
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private var finishedSection: some View {
        if let historyError {
            Label(historyError, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
            Button("Retry") { Task { await refresh() } }
        }
        if let storm = currentStorm {
            let passes = FinishedPass.history(assignmentStore.reportAssignments, stormID: storm.id)
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let visible = passes.filter {
                query.isEmpty || $0.mapNumber.localizedCaseInsensitiveContains(query)
            }
            Section {
                if visible.isEmpty && !isLoading && historyError == nil && !assignmentStore.refreshFailed {
                    ContentUnavailableView(
                        passes.isEmpty ? "No finished maps yet" : "No matching maps",
                        systemImage: "checkmark.seal",
                        description: Text(passes.isEmpty
                            ? "Maps appear here after an admin finishes every driver’s assignment."
                            : "Try another map number.")
                    )
                }
                ForEach(visible) { pass in
                    finishedRow(pass)
                }
            } header: {
                Text(storm.name)
            }
        } else if !isLoading && historyError == nil {
            ContentUnavailableView("No active storm", systemImage: "cloud.snow")
        }
    }

    private func finishedRow(_ pass: FinishedPass) -> some View {
        DisclosureGroup {
            ForEach(pass.items) { item in
                VStack(alignment: .leading, spacing: 5) {
                    Text(driverName(item.driverID)).font(.headline)
                    if let check = checks[item.id] {
                        Text(check.progress == .done ? "Supervisor approved" : "Supervisor check: \(check.progress.rawValue)")
                    } else {
                        Text("Supervisor check unavailable")
                    }
                    if let date = item.completedAt {
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                        if assignmentStore.recordedFinishDate(item.id) == date,
                           let name = assignmentStore.finishers[item.id], !name.isEmpty {
                            Text("Finished by \(name)")
                        } else {
                            Text("Finisher unavailable")
                        }
                    }
                }
                .font(.subheadline)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Label("Map \(pass.mapNumber) · Pass \(pass.number)", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                Text("Finished \(pass.end.formatted(date: .abbreviated, time: .shortened))")
                Text(pass.items.map { driverName($0.driverID) }.joined(separator: ", "))
                    .font(.subheadline)
            }
        }
        .tint(.white)
        .foregroundStyle(.white)
        .listRowBackground(Color(red: 0.34, green: 0.17, blue: 0.56))
    }

    private func refresh() async {
        let token = UUID()
        refreshID = token
        isLoading = true
        defer { if refreshID == token { isLoading = false } }
        await assignmentStore.syncFromCloud()
        if selectedFilter != .finished {
            await progressStore.syncFromCloud()
            return
        }
        do {
            let storms = try await CloudAdminStormService.shared.fetchStorms()
            guard token == refreshID else { return }
            currentStorm = storms.first { $0.isActive && $0.storm.end == nil }?.storm
            historyError = nil
            guard currentStorm != nil else { checks = [:]; return }
            let requests = try await CloudMapReviewRequestService.shared.fetchRequests()
            let inspections = MapReviewRequest.currentInspections(requests: requests,
                inspections: try await CloudMapReviewInspectionService.shared.fetchInspections())
            guard token == refreshID else { return }
            checks = Dictionary(inspections.map { ($0.assignmentID, $0) },
                                uniquingKeysWith: { $0.checkedAt > $1.checkedAt ? $0 : $1 })
        } catch {
            if token == refreshID {
                historyError = "Storm or approval details may be out of date."
            }
        }
    }
}

// Build 45 has no pass ID. Overlapping assignments form one pass.
// A later assignment starts a fresh pass once all previous drivers finish.
private struct FinishedPass: Identifiable {
    let id: UUID
    let mapNumber: String
    let number: Int
    let items: [DriverMapAssignment]
    let end: Date

    static func history(_ assignments: [DriverMapAssignment], stormID: UUID) -> [FinishedPass] {
        let groups = Dictionary(grouping: assignments.filter { $0.stormID == stormID }, by: \.mapNumber)
        var result: [FinishedPass] = []
        for (map, rows) in groups {
            var batch: [DriverMapAssignment] = []
            var until = Date.distantPast
            var number = 1
            let ordered = rows.sorted {
                if $0.assignedAt == $1.assignedAt { return $0.id.uuidString < $1.id.uuidString }
                return $0.assignedAt < $1.assignedAt
            }
            for item in ordered {
                if let first = batch.first, item.assignedAt >= until {
                    result.append(FinishedPass(id: first.id, mapNumber: map, number: number, items: batch, end: until))
                    number += 1
                    batch.removeAll()
                }
                batch.append(item)
                until = max(until, item.completedAt ?? .distantFuture)
            }
            if let first = batch.first, until != .distantFuture {
                result.append(FinishedPass(id: first.id, mapNumber: map, number: number, items: batch, end: until))
            }
        }
        return result.sorted { $0.end > $1.end }
    }
}

// MARK: - Group Maps

private struct MapProgressKey: Hashable {
    
    let stormID: UUID
    let mapNumber: String
}

private struct MapProgressGroup: Identifiable {
    
    let stormID: UUID
    let mapNumber: String
    let starts: [UUID: Date]
    var driverIDs: [UUID] { Array(starts.keys) }
    
    var id: String {
        "\(stormID.uuidString)-\(mapNumber)"
    }
}


