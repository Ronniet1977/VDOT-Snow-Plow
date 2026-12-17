import SwiftUI

struct AdminTimeView: View {
    
    @StateObject private var store =
    AdminTimeStore()
    
    @State private var selectedDate =
    Date()
    
    @State private var showingAdd =
    false
    
    @State private var selectedEntry:
    DriverTimeEntry?
    
    private var entriesForSelectedDate:
    [DriverTimeEntry] {
        
        let calendar =
        Calendar.current
        
        return store.entries
            .filter {
                calendar.isDate(
                    $0.date,
                    inSameDayAs:
                        selectedDate
                )
            }
            .sorted {
                $0.driverName
                    .localizedCaseInsensitiveCompare(
                        $1.driverName
                    )
                == .orderedAscending
            }
    }
    
    private var totalPush: Double {
        
        entriesForSelectedDate
            .reduce(0) {
                $0 + $1.pushHours
            }
    }
    
    private var totalStandby: Double {
        
        entriesForSelectedDate
            .reduce(0) {
                $0 + $1.standbyHours
            }
    }
    
    private var totalBroke: Double {
        
        entriesForSelectedDate
            .reduce(0) {
                $0 + $1.brokeHours
            }
    }
    
    private var totalCrewHours: Double {
        
        entriesForSelectedDate
            .reduce(0) {
                $0 + $1.totalHours
            }
    }
    
    var body: some View {
        
        NavigationStack {
            
            List {
                
                Section(
                    "Daily Crew Sheet"
                ) {
                    
                    DatePicker(
                        "Work Date",
                        selection:
                            $selectedDate,
                        displayedComponents:
                                .date
                    )
                }
                
                Section(
                    "Drivers"
                ) {
                    
                    if entriesForSelectedDate
                        .isEmpty {
                        
                        Text(
                            "No driver time entered for this date."
                        )
                        .foregroundStyle(
                            .secondary
                        )
                        
                    } else {
                        
                        ForEach(
                            entriesForSelectedDate
                        ) { entry in
                            
                            Button {
                                
                                selectedEntry =
                                entry
                                
                            } label: {
                                
                                DriverTimeRow(
                                    entry:
                                        entry
                                )
                            }
                            .buttonStyle(
                                .plain
                            )
                        }
                        .onDelete {
                            indexSet in
                            
                            for index in indexSet {
                                
                                let entry =
                                entriesForSelectedDate[
                                    index
                                ]
                                
                                store.delete(
                                    entry
                                )
                            }
                        }
                    }
                }
                
                if entriesForSelectedDate
                    .isEmpty == false {
                    
                    Section(
                        "Daily Totals"
                    ) {
                        
                        LabeledContent(
                            "Drivers"
                        ) {
                            
                            Text(
                                "\(entriesForSelectedDate.count)"
                            )
                        }
                        
                        LabeledContent(
                            "Push"
                        ) {
                            
                            Text(
                                "\(totalPush, specifier: "%.2f") hrs"
                            )
                        }
                        
                        LabeledContent(
                            "Standby"
                        ) {
                            
                            Text(
                                "\(totalStandby, specifier: "%.2f") hrs"
                            )
                        }
                        
                        LabeledContent(
                            "Broke"
                        ) {
                            
                            Text(
                                "\(totalBroke, specifier: "%.2f") hrs"
                            )
                        }
                        
                        LabeledContent(
                            "Total Crew Hours"
                        ) {
                            
                            Text(
                                "\(totalCrewHours, specifier: "%.2f") hrs"
                            )
                            .fontWeight(
                                .bold
                            )
                        }
                    }
                }
            }
            .navigationTitle(
                "Admin Time"
            )
            .toolbar {
                
                ToolbarItem(
                    placement:
                            .topBarTrailing
                ) {
                    
                    Button {
                        
                        showingAdd =
                        true
                        
                    } label: {
                        
                        Image(
                            systemName:
                                "plus"
                        )
                    }
                }
            }
            .sheet(
                isPresented:
                    $showingAdd
            ) {
                
                var newEntry =
                DriverTimeEntry()
                
                let _ =
                newEntry.date =
                selectedDate
                
                AdminTimeEditView(
                    entry:
                        newEntry
                ) { entry in
                    
                    store.add(
                        entry
                    )
                }
            }
            .sheet(
                item:
                    $selectedEntry
            ) { entry in
                
                AdminTimeEditView(
                    entry:
                        entry
                ) { changedEntry in
                    
                    store.update(
                        changedEntry
                    )
                }
            }
        }
    }
}

private struct AdminTimeEditView: View {
    
    @Environment(\.dismiss)
    private var dismiss
    
    @State private var entry:
    DriverTimeEntry
    
    let onSave:
    (DriverTimeEntry) -> Void
    
    init(
        entry: DriverTimeEntry,
        onSave:
        @escaping
        (DriverTimeEntry) -> Void
    ) {
        
        _entry =
        State(
            initialValue:
                entry
        )
        
        self.onSave =
        onSave
    }
    
    var body: some View {
        
        NavigationStack {
            
            Form {
                
                Section(
                    "Driver"
                ) {
                    
                    TextField(
                        "Driver Name",
                        text:
                            $entry.driverName
                    )
                    
                    TextField(
                        "Truck Number",
                        text:
                            $entry.truckNumber
                    )
                }
                
                Section(
                    "Date & Time"
                ) {
                    
                    DatePicker(
                        "Date",
                        selection:
                            $entry.date,
                        displayedComponents:
                                .date
                    )
                    
                    DatePicker(
                        "Start",
                        selection:
                            $entry.startTime,
                        displayedComponents:
                                .hourAndMinute
                    )
                    
                    DatePicker(
                        "Stop",
                        selection:
                            $entry.stopTime,
                        displayedComponents:
                                .hourAndMinute
                    )
                }
                
                Section(
                    "Hours"
                ) {
                    
                    HourField(
                        title: "Push",
                        value:
                            $entry.pushHours
                    )
                    
                    HourField(
                        title: "Standby",
                        value:
                            $entry.standbyHours
                    )
                    
                    HourField(
                        title: "Broke",
                        value:
                            $entry.brokeHours
                    )
                    
                    LabeledContent(
                        "Total"
                    ) {
                        
                        Text(
                            "\(entry.totalHours, specifier: "%.2f") hrs"
                        )
                        .fontWeight(
                            .semibold
                        )
                    }
                }
                
                Section(
                    "Notes"
                ) {
                    
                    TextField(
                        "Notes",
                        text:
                            $entry.notes,
                        axis:
                                .vertical
                    )
                    .lineLimit(
                        3...6
                    )
                }
            }
            .navigationTitle(
                "Driver Time"
            )
            .navigationBarTitleDisplayMode(
                .inline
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
                        "Save"
                    ) {
                        
                        onSave(
                            entry
                        )
                        
                        dismiss()
                    }
                    .disabled(
                        entry.driverName
                            .trimmingCharacters(
                                in:
                                        .whitespacesAndNewlines
                            )
                            .isEmpty
                    )
                }
            }
        }
    }
}

private struct HourField: View {
    
    let title: String
    
    @Binding var value:
    Double
    
    var body: some View {
        
        HStack {
            
            Text(title)
            
            Spacer()
            
            TextField(
                "0.00",
                value:
                    $value,
                format:
                        .number
                    .precision(
                        .fractionLength(
                            0...2
                        )
                    )
            )
            .keyboardType(
                .decimalPad
            )
            .multilineTextAlignment(
                .trailing
            )
            .frame(
                width: 90
            )
            
            Text("hrs")
                .foregroundStyle(
                    .secondary
                )
        }
    }
}

private struct DriverTimeRow: View {
    
    let entry:
    DriverTimeEntry
    
    var body: some View {
        
        VStack(
            alignment: .leading,
            spacing: 6
        ) {
            
            HStack {
                
                Text(
                    entry.driverName.isEmpty
                    ? "Unnamed Driver"
                    : entry.driverName
                )
                .font(
                    .headline
                )
                
                Spacer()
                
                Text(
                    "\(entry.totalHours, specifier: "%.2f") hrs"
                )
                .font(
                    .headline
                )
            }
            
            HStack {
                
                Label(
                    entry.truckNumber.isEmpty
                    ? "No Truck"
                    : "Truck \(entry.truckNumber)",
                    systemImage:
                        "truck.box"
                )
                
                Spacer()
                
                Text(
                    entry.date.formatted(
                        date: .abbreviated,
                        time: .omitted
                    )
                )
            }
            .font(
                .subheadline
            )
            .foregroundStyle(
                .secondary
            )
            
            Text(
                "\(entry.startTime.formatted(date: .omitted, time: .shortened)) – \(entry.stopTime.formatted(date: .omitted, time: .shortened))"
            )
            .font(
                .caption
            )
            .foregroundStyle(
                .secondary
            )
            
            HStack {
                
                Text(
                    "Push \(entry.pushHours, specifier: "%.2f")"
                )
                
                Text(
                    "Standby \(entry.standbyHours, specifier: "%.2f")"
                )
                
                Text(
                    "Broke \(entry.brokeHours, specifier: "%.2f")"
                )
            }
            .font(
                .caption
            )
        }
        .padding(
            .vertical,
            4
        )
    }
}


// Read-only individual timekeeper report using the existing Status Board records.
// Build 53 uses shared CloudKit records. Review reports; app-side permissions only.
struct TimekeeperSummaryView: View {
    @ObservedObject var driverStore: CrewDriverStore
    let admin: AppUser
    @StateObject private var statusStore = DriverStatusStore()
    @StateObject private var stormStore = AdminStormStore()
    @State private var selectedStormID: UUID?
    @State private var selectedDriverID: UUID?
    @State private var selectedDay: Date?
    @State private var mode: SummaryMode = .daily
    @State private var asOf = Date()
    private struct ShareItem: Identifiable {
        let id = UUID()
        let url: URL
    }
    @State private var shareItem: ShareItem?
    @State private var exportError: String?

    private enum SummaryMode: String, CaseIterable, Identifiable {
        case daily = "Daily"
        case storm = "Storm Totals"
        var id: String { rawValue }
    }

    private struct DriverChoice: Identifiable {
        let id: UUID
        let name: String
        let truck: String
        let category: String
        var title: String { truck.isEmpty ? name : "\(name) · Truck \(truck)" }
    }

    private var selectedStorm: Storm? {
        stormStore.storms.first { $0.id == selectedStormID }
    }

    private var drivers: [DriverChoice] {
        let known = driverStore.drivers.map {
            DriverChoice(id: $0.id, name: $0.name, truck: $0.truckNumber, category: $0.category.displayName)
        }
        let knownIDs = Set(known.map(\.id))
        let historyIDs = Set(statusStore.blocks.filter { $0.stormID == selectedStormID }.map(\.driverID))
        let unknown = historyIDs.subtracting(knownIDs).map {
            DriverChoice(id: $0, name: "Historical driver \($0.uuidString.prefix(8))", truck: "", category: "Unknown")
        }
        return (known + unknown).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var selectedDriver: DriverChoice? {
        drivers.first { $0.id == selectedDriverID }
    }

    var body: some View {
        List {
            Section {
                Label("Shared CloudKit timesheets · review", systemImage: "clock")
                    .foregroundStyle(.secondary)
                Text("Shows shared Status Board records entered with Build 53 or later. Old device-local hours are excluded. Review before payroll use.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Timesheet") {
                Picker("Storm", selection: $selectedStormID) {
                    Text("Choose a storm").tag(UUID?.none)
                    ForEach(stormStore.storms.sorted { $0.start > $1.start }) { storm in
                        Text(storm.name).tag(Optional(storm.id))
                    }
                }
                Picker("Driver", selection: $selectedDriverID) {
                    Text("Choose a driver").tag(UUID?.none)
                    ForEach(drivers) { driver in
                        Text(driver.title).tag(Optional(driver.id))
                    }
                }
                Picker("Summary", selection: $mode) {
                    ForEach(SummaryMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if statusStore.isBusy {
                ProgressView("Refreshing shared times…")
            } else if !statusStore.isReady {
                ContentUnavailableView("Shared Times Unavailable", systemImage: "exclamationmark.icloud", description: Text(statusStore.errorMessage ?? "Refresh to load the shared records."))
            } else if let storm = selectedStorm, let driver = selectedDriver, statusStore.knownStormIDs.contains(storm.id) {
                let report = TimekeeperReport(
                    blocks: statusStore.blocks.filter { $0.stormID == storm.id && $0.driverID == driver.id },
                    storm: storm,
                    asOf: asOf
                )
                reportSections(storm: storm, driver: driver, report: report)
            } else {
                ContentUnavailableView("Select a Storm and Driver", systemImage: "list.clipboard", description: Text("Choose an individual to review their time."))
            }
        }
        .navigationTitle("Timekeeper Summary")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }
        }
        .task { await refresh() }
        .refreshable { await refresh() }
        .onChange(of: selectedStormID) { _, _ in
            selectedDay = nil
            chooseDriverIfNeeded()
        }
        .onChange(of: selectedDriverID) { _, _ in selectedDay = nil }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .alert("Unable to export", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("OK", role: .cancel) { exportError = nil }
        } message: { Text(exportError ?? "") }
    }

    @ViewBuilder
    private func reportSections(storm: Storm, driver: DriverChoice, report: TimekeeperReport) -> some View {
        Section("Driver") {
            LabeledContent("Name", value: driver.name)
            LabeledContent("Truck", value: driver.truck.isEmpty ? "Not available" : driver.truck)
            LabeledContent("Category", value: driver.category)
            LabeledContent("Storm", value: storm.name)
            Text("Eastern time · As of \(TimekeeperReport.timestamp(asOf))")
                .font(.caption).foregroundStyle(.secondary)
        }
        if report.hasOpenClocks || report.hasReviewIssue {
            Section("Needs review") {
                if report.hasOpenClocks {
                    Label("Open clock: hours are provisional.", systemImage: "clock.badge.exclamationmark").foregroundStyle(.orange)
                }
                if report.hasReviewIssue {
                    Label("Overlapping, invalid or out-of-storm records detected. Review the Status Board history before using these hours.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
        }
        if report.days.isEmpty {
            ContentUnavailableView("No Shared Time Records", systemImage: "clock", description: Text("There are no shared hours for this driver and storm."))
        } else if mode == .daily, let day = report.days.first(where: { $0.date == selectedDay }) ?? report.days.last {
            Section("Work Date") {
                Picker("Date", selection: Binding(get: { day.date }, set: { selectedDay = $0 })) {
                    ForEach(report.days) { item in
                        Text(TimekeeperReport.dateLabel(item.date)).tag(item.date)
                    }
                }
            }
            Section("Daily Hours") { totalsRows(day.totals) }
            Section("Start / Stop Details") {
                ForEach(day.segments) { segment in segmentRow(segment) }
            }
            Section {
                Button { export(storm: storm, driver: driver, report: report, days: [day]) } label: {
                    Label("Export Daily Review CSV", systemImage: "square.and.arrow.up")
                }
                .disabled(report.hasReviewIssue)
            }
        } else {
            Section("Storm Totals") { totalsRows(report.totals) }
            Section("Daily Breakdown") {
                ForEach(report.days) { day in
                    Button {
                        selectedDay = day.date
                        mode = .daily
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(TimekeeperReport.dateLabel(day.date)).font(.headline)
                                Spacer()
                                Text("\(day.totals.total, specifier: "%.2f") hrs").font(.headline)
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            Text("Push \(day.totals.push, specifier: "%.2f") · Standby \(day.totals.standby, specifier: "%.2f") · Broke \(day.totals.broke, specifier: "%.2f")")
                                .font(.subheadline).foregroundStyle(.secondary)
                            if let first = day.segments.first?.start, let last = day.segments.map(\.end).max() {
                                Text("First start \(TimekeeperReport.timeLabel(first)) · Last stop \(TimekeeperReport.stopLabel(last, workDay: day.date))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.buttonStyle(.plain)
                }
            }
            Section {
                Button { export(storm: storm, driver: driver, report: report, days: report.days) } label: {
                    Label("Export Storm Review CSV", systemImage: "square.and.arrow.up")
                }
                .disabled(report.hasReviewIssue)
            }
        }
    }

    @ViewBuilder private func totalsRows(_ totals: TimekeeperReport.Hours) -> some View {
        LabeledContent("Push") { Text("\(totals.push, specifier: "%.2f") hrs") }
        LabeledContent("Standby") { Text("\(totals.standby, specifier: "%.2f") hrs") }
        LabeledContent("Broke") { Text("\(totals.broke, specifier: "%.2f") hrs") }
        LabeledContent("Total") { Text("\(totals.total, specifier: "%.2f") hrs").fontWeight(.bold) }
    }

    private func segmentRow(_ segment: TimekeeperReport.Segment) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(segment.status.rawValue).font(.headline)
                Spacer()
                Text("\(segment.hours, specifier: "%.2f") hrs").font(.headline)
            }
            Text("\(TimekeeperReport.timeLabel(segment.start)) – \(TimekeeperReport.stopLabel(segment.end, workDay: segment.start))")
                .font(.subheadline).foregroundStyle(.secondary)
            if segment.provisional { Text("Open clock · provisional").font(.caption).foregroundStyle(.orange) }
            if !segment.notes.isEmpty { Text(segment.notes).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 3)
    }

    private func refresh() async {
        await stormStore.syncFromCloud()
        await driverStore.syncFromCloud()
        guard await statusStore.syncFromCloud(admin: admin) else { return }
        asOf = statusStore.lastSync ?? Date()
        if selectedStorm == nil {
            selectedStormID = stormStore.activeStormID ?? stormStore.storms.max(by: { $0.start < $1.start })?.id
        }
        chooseDriverIfNeeded()
    }

    private func chooseDriverIfNeeded() {
        guard selectedDriver == nil else { return }
        let worked = Set(statusStore.blocks.filter { $0.stormID == selectedStormID }.map(\.driverID))
        selectedDriverID = drivers.first { worked.contains($0.id) }?.id ?? drivers.first?.id
    }

    private func export(storm: Storm, driver: DriverChoice, report: TimekeeperReport, days: [TimekeeperReport.Day]) {
        guard statusStore.isReady, !statusStore.isBusy, !report.hasReviewIssue, !days.isEmpty else { return }
        do {
            let url = try TimekeeperReport.exportCSV(storm: storm, driver: driver.name, truck: driver.truck, category: driver.category, asOf: asOf, days: days, hasOpenClocks: report.hasOpenClocks)
            shareItem = ShareItem(url: url)
        } catch { exportError = error.localizedDescription }
    }
}

private struct TimekeeperReport {
    struct Hours {
        var push = 0.0
        var standby = 0.0
        var broke = 0.0
        var total: Double { push + standby + broke }
        mutating func add(_ status: BlockType, _ hours: Double) {
            switch status {
            case .push: push += hours
            case .standby: standby += hours
            case .broke: broke += hours
            }
        }
        mutating func add(_ other: Hours) {
            push += other.push; standby += other.standby; broke += other.broke
        }
    }
    struct Segment: Identifiable {
        let id: String
        let status: BlockType
        let start: Date
        let end: Date
        let notes: String
        let provisional: Bool
        var hours: Double { end.timeIntervalSince(start) / 3600 }
    }
    struct Day: Identifiable {
        let date: Date
        let segments: [Segment]
        var id: Date { date }
        var totals: Hours {
            segments.reduce(into: Hours()) { $0.add($1.status, $1.hours) }
        }
    }
    let days: [Day]
    let hasOpenClocks: Bool
    let hasReviewIssue: Bool
    var totals: Hours { days.reduce(into: Hours()) { $0.add($1.totals) } }

    static let timezone = TimeZone(identifier: "America/New_York") ?? TimeZone(secondsFromGMT: 0)!
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timezone
        return c
    }

    init(blocks: [DriverStatusBlock], storm: Storm, asOf: Date) {
        let calendar = Self.calendar
        var byDay: [Date: [Segment]] = [:]
        var issue = false
        var previousEnd: Date?
        let hasOpen = blocks.contains { $0.endTime == nil }
        var seenIDs = Set<UUID>()
        for block in blocks.sorted(by: { $0.startTime < $1.startTime }) {
            guard seenIDs.insert(block.id).inserted else { issue = true; continue }
            let end = block.endTime ?? min(asOf, storm.end ?? asOf)
            guard end >= block.startTime else { issue = true; continue }
            if block.startTime < storm.start || end > (storm.end ?? asOf) || (storm.end != nil && block.endTime == nil) { issue = true }
            if let previousEnd, block.startTime < previousEnd && end > block.startTime { issue = true }
            previousEnd = max(previousEnd ?? end, end)
            var cursor = block.startTime
            while cursor < end {
                let day = calendar.startOfDay(for: cursor)
                guard let nextMidnight = calendar.date(byAdding: .day, value: 1, to: day), nextMidnight > cursor else { issue = true; break }
                let stop = min(end, nextMidnight)
                byDay[day, default: []].append(Segment(id: "\(block.id.uuidString)-\(cursor.timeIntervalSince1970)", status: block.status, start: cursor, end: stop, notes: block.notes, provisional: block.endTime == nil))
                cursor = stop
            }
        }
        days = byDay.keys.sorted().map { Day(date: $0, segments: (byDay[$0] ?? []).sorted { $0.start < $1.start }) }
        hasOpenClocks = hasOpen
        hasReviewIssue = issue
    }

    static func dateLabel(_ date: Date) -> String { format(date, pattern: "M/d/yyyy") }
    static func timeLabel(_ date: Date) -> String { format(date, pattern: "h:mm a z") }
    static func timestamp(_ date: Date) -> String { format(date, pattern: "M/d/yyyy h:mm a z") }
    static func stopLabel(_ date: Date, workDay: Date) -> String {
        calendar.isDate(date, inSameDayAs: workDay) ? timeLabel(date) : timestamp(date)
    }
    private static func format(_ date: Date, pattern: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = timezone; f.dateFormat = pattern
        return f.string(from: date)
    }

    static func exportCSV(storm: Storm, driver: String, truck: String, category: String, asOf: Date, days: [Day], hasOpenClocks: Bool) throws -> URL {
        func field(_ raw: String) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let safe = trimmed.first.map { "=+-@".contains($0) } == true || raw.hasPrefix("\t") || raw.hasPrefix("\r") ? "'" + raw : raw
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        func number(_ number: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), number) }
        var lines = ["REPORT,SHARED CLOUDKIT REVIEW - BUILD 53 AND LATER ONLY", "STORM,\(field(storm.name))", "DRIVER,\(field(driver))", "TRUCK,\(field(truck))", "CATEGORY,\(field(category))", "TIME ZONE,America/New_York", "AS OF,\(field(timestamp(asOf)))", "OPEN CLOCKS,\(hasOpenClocks ? "YES - PROVISIONAL" : "NO")", "", "DATE,PUSH,STAND BY,BROKE,START,STOP,TOTAL HOURS"]
        var total = Hours()
        for day in days {
            let h = day.totals; total.add(h)
            let start = day.segments.first.map { timeLabel($0.start) } ?? ""
            let stop = day.segments.map(\.end).max().map { stopLabel($0, workDay: day.date) } ?? ""
            lines.append([field(dateLabel(day.date)), number(h.push), number(h.standby), number(h.broke), field(start), field(stop), number(h.total)].joined(separator: ","))
        }
        lines.append(["TOTAL", number(total.push), number(total.standby), number(total.broke), "", "", number(total.total)].joined(separator: ","))
        lines.append("")
        lines.append("DATE,TYPE,START,STOP,HOURS,NOTES,PROVISIONAL")
        for day in days {
            for segment in day.segments {
                lines.append([field(dateLabel(day.date)), field(segment.status.rawValue), field(timestamp(segment.start)), field(timestamp(segment.end)), number(segment.hours), field(segment.notes), segment.provisional ? "YES" : "NO"].joined(separator: ","))
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("VDOT-Timekeeper-SHARED-REVIEW-\(UUID().uuidString).csv")
        try lines.joined(separator: "\r\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
