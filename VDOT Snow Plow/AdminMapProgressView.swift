
import SwiftUI

struct AdminMapProgressView: View {
    let adminName: String
    @ObservedObject var driverStore: CrewDriverStore
    @Environment(\.scenePhase) private var phase
    
    @StateObject private var assignmentStore =
    DriverMapAssignmentStore.shared
    
    @StateObject private var progressStore =
    MapProgressStore()
    
    @State private var isLoading = true
    
    @State private var selectedFilter: MapProgressFilter = .all
    @State private var searchText = ""
    
    private enum MapProgressFilter: String, CaseIterable {
        case all = "All"
        case openedUp = "Opened Up"
        case done = "Done"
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

            Section {
                
                MapSyncWarning(store: assignmentStore)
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

    private func refresh() async {
        
        isLoading = true
        
        await assignmentStore.syncFromCloud()
        await progressStore.syncFromCloud()
        
        isLoading = false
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


