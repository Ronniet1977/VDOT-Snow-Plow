import SwiftUI
import CloudKit
import UIKit
import Combine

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
// This store is device-local in Build 51; it is not a shared payroll ledger.
struct TimekeeperSummaryView: View {
    @ObservedObject var driverStore: CrewDriverStore
    @StateObject private var statusStore = DriverStatusStore()
    @StateObject private var stormStore = AdminStormStore()
    @State private var selectedStormID: UUID?
    @State private var selectedDriverID: UUID?
    @State private var selectedDay: Date?
    @State private var mode: SummaryMode = .daily
    @State private var asOf = Date()
    @State private var shareURL: URL?
    @State private var showingShare = false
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
                Label("Device-local records · review only", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Shows time entered into Status Board on this device. Hours entered elsewhere are not synchronized. Do not use this as a complete payroll report.")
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
            if let storm = selectedStorm, let driver = selectedDriver {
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
        .sheet(isPresented: $showingShare) {
            if let shareURL { ShareSheet(items: [shareURL]) }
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
            ContentUnavailableView("No Time Records on This Device", systemImage: "clock", description: Text("There are no recorded hours for this driver and storm in the local Status Board data."))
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
        statusStore.load()
        asOf = Date()
        await stormStore.syncFromCloud()
        await driverStore.syncFromCloud()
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
        guard !report.hasReviewIssue, !days.isEmpty else { return }
        do {
            shareURL = try TimekeeperReport.exportCSV(storm: storm, driver: driver.name, truck: driver.truck, category: driver.category, asOf: asOf, days: days, hasOpenClocks: report.hasOpenClocks)
            showingShare = true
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
        var lines = ["REPORT,DEVICE-LOCAL REVIEW ONLY - NOT A COMPLETE PAYROLL REPORT", "STORM,\(field(storm.name))", "DRIVER,\(field(driver))", "TRUCK,\(field(truck))", "CATEGORY,\(field(category))", "TIME ZONE,America/New_York", "AS OF,\(field(timestamp(asOf)))", "OPEN CLOCKS,\(hasOpenClocks ? "YES - PROVISIONAL" : "NO")", "", "DATE,PUSH,STAND BY,BROKE,START,STOP,TOTAL HOURS"]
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("VDOT-Timekeeper-LOCAL-REVIEW-\(UUID().uuidString).csv")
        try lines.joined(separator: "\r\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

// Build 52: isolated private CloudKit permission/concurrency pilot. No production
// time blocks, driver identities, storms, payroll records, or public database writes.
struct TimekeeperSharingPilotView: View {
    @StateObject private var pilot: TimekeeperSharingPilotStore
    @State private var shareLink = ""
    @State private var showingInvitation = false
    @State private var showingCreateConfirmation = false

    init(admin: AppUser) {
        _pilot = StateObject(wrappedValue: TimekeeperSharingPilotStore(admin: admin))
    }

    var body: some View {
        List {
            Section {
                Label("Test only — not payroll", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("This dummy clock is independent of Status Board, existing storms and every driver's local hours. The private invitation must be accepted using the intended iCloud account.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Create or Join a Test") {
                Button("Create Private Test Clock") { showingCreateConfirmation = true }
                    .disabled(pilot.isBusy || pilot.hasSavedTest)
                TextField("Private invitation URL", text: $shareLink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Accept Invitation") {
                    Task { await pilot.accept(link: shareLink); if pilot.payload != nil { shareLink = "" } }
                }
                .disabled(pilot.isBusy || pilot.hasSavedTest || shareLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Refresh Test Clock") { Task { await pilot.refresh() } }
                    .disabled(pilot.isBusy || !pilot.hasSavedTest)
            }
            if let payload = pilot.payload {
                Section("CloudKit Access") {
                    LabeledContent("Permission", value: pilot.permissionLabel)
                    LabeledContent("Database", value: pilot.isOwner ? "Private" : "Shared")
                    if pilot.isOwner, let share = pilot.share {
                        Button("Manage Private Invitations") { showingInvitation = true }
                        if let url = share.url { ShareLink(item: url) { Label("Copy or Share Invitation URL", systemImage: "square.and.arrow.up") } }
                        Text("Invite your other test account as View Only first; then use Manage Invitations to change it to Can Make Changes.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Dummy Clock") {
                    LabeledContent("Status", value: payload.status)
                    LabeledContent("Revision", value: String(payload.revision))
                    LabeledContent("Changed", value: payload.updatedAt.formatted(date: .abbreviated, time: .standard))
                    if pilot.canWrite {
                        ForEach(["PUSH", "STAND BY", "BROKE", "OFF DUTY"], id: \.self) { status in
                            Button(status) { Task { await pilot.changeStatus(to: status) } }
                                .disabled(pilot.isBusy || payload.status == status)
                        }
                    } else {
                        Label("Clock controls locked", systemImage: "lock.fill").foregroundStyle(.secondary)
                        if pilot.isReadOnly {
                            Button("Verify CloudKit Rejects Test Write") { Task { await pilot.probeReadOnlyPermission() } }
                                .disabled(pilot.isBusy)
                            Text("Attempts only a harmless change to this dummy record. A permission denial confirms the cloud is enforcing read-only access.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if pilot.isBusy { ProgressView("Contacting iCloud…") }
            if let message = pilot.message { Section("Result") { Text(message).font(.subheadline) } }
        }
        .navigationTitle("Clock Sharing Test")
        .task { await pilot.refresh() }
        .refreshable { await pilot.refresh() }
        .confirmationDialog("Create an isolated dummy clock?", isPresented: $showingCreateConfirmation, titleVisibility: .visible) {
            Button("Create Test Clock") { Task { await pilot.create() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("No existing clock records will be uploaded. This creates a private CloudKit test record only.") }
        .sheet(isPresented: $showingInvitation, onDismiss: { Task { await pilot.refresh() } }) {
            if let share = pilot.share, pilot.isOwner {
                TimekeeperPilotShareController(share: share, container: pilot.container) { result in
                    pilot.reportInvitationResult(result)
                }
            }
        }
    }
}

@MainActor
private final class TimekeeperSharingPilotStore: ObservableObject {
    struct Payload: Codable {
        var marker = "VDOT_TIMEKEEPER_PERMISSION_PILOT_V1"
        var status = "OFF DUTY"
        var revision = 0
        var updatedAt = Date()
    }
    private struct Locator: Codable {
        let recordName: String
        let zoneName: String
        let ownerName: String
        let owner: Bool
        init(recordID: CKRecord.ID, owner: Bool) {
            recordName = recordID.recordName
            zoneName = recordID.zoneID.zoneName
            ownerName = recordID.zoneID.ownerName
            self.owner = owner
        }
        var recordID: CKRecord.ID {
            CKRecord.ID(recordName: recordName, zoneID: CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName))
        }
    }
    enum PilotError: LocalizedError {
        case notAdmin, invalidShare, invalidRecord, missingSave, noTest, readOnly, stale
        var errorDescription: String? {
            switch self {
            case .notAdmin: return "An active administrator is required for this isolated test."
            case .invalidShare: return "This is not an invited private VDOT clock test share."
            case .invalidRecord: return "The record is not a valid test clock. No change was made."
            case .missingSave: return "CloudKit did not confirm the requested save. Refresh before trying again."
            case .noTest: return "Create or accept a test clock first."
            case .readOnly: return "CloudKit has not granted read/write permission."
            case .stale: return "Another device changed the test clock. Refresh and review before retrying."
            }
        }
    }

    let container = CKContainer.default()
    private let admin: AppUser
    private let storageKey: String
    private let recordType = "TimekeeperClockPilot"
    private let zonePrefix = "VDOTTimekeeperPilot-"
    private let recordPrefix = "vdot-timekeeper-pilot-"
    private var locator: Locator?
    private var record: CKRecord?
    @Published private(set) var payload: Payload?
    @Published private(set) var share: CKShare?
    @Published private(set) var isBusy = false
    @Published private(set) var message: String?

    init(admin: AppUser) {
        self.admin = admin
        storageKey = "VDOTTimekeeperSharingPilot.\(admin.id.uuidString)"
        if let data = UserDefaults.standard.data(forKey: storageKey) {
            locator = try? JSONDecoder().decode(Locator.self, from: data)
        }
    }
    var hasSavedTest: Bool { locator != nil }
    var isOwner: Bool { locator?.owner == true && share?.currentUserParticipant?.role == .owner }
    var canWrite: Bool {
        guard admin.isActive, admin.role == .admin,
              let share, share.publicPermission == .none,
              let participant = share.currentUserParticipant,
              participant.acceptanceStatus == .accepted else { return false }
        return participant.role == .owner || participant.permission == .readWrite
    }
    var isReadOnly: Bool {
        guard let share, share.publicPermission == .none, let participant = share.currentUserParticipant,
              participant.acceptanceStatus == .accepted else { return false }
        return participant.permission == .readOnly
    }
    var permissionLabel: String {
        if isOwner { return "Owner" }
        if canWrite { return "Read / Write" }
        if isReadOnly { return "Read Only" }
        return "Not verified"
    }
    private func requireAdmin() throws {
        guard admin.isActive, admin.role == .admin else { throw PilotError.notAdmin }
    }
    private func database(for locator: Locator) -> CKDatabase {
        locator.owner ? container.privateCloudDatabase : container.sharedCloudDatabase
    }
    private func isPilotID(_ id: CKRecord.ID) -> Bool {
        id.recordName.hasPrefix(recordPrefix) && id.zoneID.zoneName.hasPrefix(zonePrefix)
    }
    private func remember(_ item: Locator) throws {
        locator = item
        UserDefaults.standard.set(try JSONEncoder().encode(item), forKey: storageKey)
    }
    private func decode(_ record: CKRecord) throws -> Payload {
        guard record.recordType == recordType, isPilotID(record.recordID),
              let data = record["payload"] as? Data else { throw PilotError.invalidRecord }
        let decoded = try JSONDecoder().decode(Payload.self, from: data)
        guard decoded.marker == "VDOT_TIMEKEEPER_PERMISSION_PILOT_V1",
              ["PUSH", "STAND BY", "BROKE", "OFF DUTY"].contains(decoded.status), decoded.revision >= 0 else { throw PilotError.invalidRecord }
        return decoded
    }
    private func clearDisplayedState() {
        record = nil; payload = nil; share = nil
    }
    private func load() async throws {
        guard let locator, isPilotID(locator.recordID) else { throw PilotError.noTest }
        let db = database(for: locator)
        let root = try await db.record(for: locator.recordID)
        let value = try decode(root)
        guard let shareID = root.share?.recordID,
              let freshShare = try await db.record(for: shareID) as? CKShare,
              freshShare.publicPermission == .none,
              let participant = freshShare.currentUserParticipant,
              participant.acceptanceStatus == .accepted else { throw PilotError.invalidShare }
        record = root; payload = value; share = freshShare
    }
    private func perform(_ action: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true; message = nil
        defer { isBusy = false }
        do { try requireAdmin(); try await action() }
        catch { clearDisplayedState(); message = error.localizedDescription }
    }
    func refresh() async {
        guard locator != nil else { return }
        await perform { try await load(); message = "Test clock refreshed from CloudKit." }
    }
    func create() async {
        guard locator == nil else { return }
        await perform {
            let zone = CKRecordZone(zoneName: zonePrefix + UUID().uuidString)
            let db = container.privateCloudDatabase
            let zoneResult = try await db.modifyRecordZones(saving: [zone], deleting: [])
            guard let savedZone = zoneResult.saveResults[zone.zoneID] else { throw PilotError.missingSave }
            _ = try savedZone.get()
            let rootID = CKRecord.ID(recordName: recordPrefix + UUID().uuidString, zoneID: zone.zoneID)
            let root = CKRecord(recordType: recordType, recordID: rootID)
            root["payload"] = try JSONEncoder().encode(Payload()) as CKRecordValue
            let invitation = CKShare(rootRecord: root)
            invitation.publicPermission = .none
            invitation[CKShare.SystemFieldKey.title] = "VDOT Dummy Clock Test — No Payroll" as CKRecordValue
            let result = try await db.modifyRecords(saving: [root, invitation], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
            guard let savedRoot = result.saveResults[rootID], let savedShare = result.saveResults[invitation.recordID] else { throw PilotError.missingSave }
            _ = try savedRoot.get(); _ = try savedShare.get()
            try remember(Locator(recordID: rootID, owner: true))
            try await load()
            message = "Private dummy clock created. Manage invitations to add the other test account."
        }
    }
    func accept(link: String) async {
        guard locator == nil else { return }
        await perform {
            guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https" else { throw PilotError.invalidShare }
            let metadata: CKShare.Metadata = try await withCheckedThrowingContinuation { continuation in
                container.fetchShareMetadata(with: url) { result, error in
                    if let error { continuation.resume(throwing: error) }
                    else if let result { continuation.resume(returning: result) }
                    else { continuation.resume(throwing: PilotError.invalidShare) }
                }
            }
            guard metadata.containerIdentifier == container.containerIdentifier,
                  metadata.share.publicPermission == .none,
                  let rootID = metadata.hierarchicalRootRecordID, isPilotID(rootID),
                  metadata.participantRole != .owner else { throw PilotError.invalidShare }
            if metadata.participantStatus == .pending {
                _ = try await container.accept(metadata)
            } else if metadata.participantStatus != .accepted { throw PilotError.invalidShare }
            let item = Locator(recordID: rootID, owner: false)
            // Verify the exact test record and share before saving a local handle.
            let root = try await container.sharedCloudDatabase.record(for: rootID)
            _ = try decode(root)
            try remember(item)
            try await load()
            message = "Private test invitation accepted. Review CloudKit access before testing."
        }
    }
    func changeStatus(to status: String) async {
        await perform {
            guard canWrite, let record, var value = payload, let locator else { throw PilotError.readOnly }
            guard ["PUSH", "STAND BY", "BROKE", "OFF DUTY"].contains(status), status != value.status else { return }
            value.status = status; value.revision += 1; value.updatedAt = Date()
            try await save(value, record: record, locator: locator)
            try await load()
            message = "CloudKit confirmed the test clock change."
        }
    }
    private func save(_ value: Payload, record: CKRecord, locator: Locator) async throws {
        record["payload"] = try JSONEncoder().encode(value) as CKRecordValue
        do {
            let result = try await database(for: locator).modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
            guard let saved = result.saveResults[record.recordID] else { throw PilotError.missingSave }
            _ = try saved.get()
        } catch let error as CKError where error.code == .serverRecordChanged {
            throw PilotError.stale
        }
    }
    func probeReadOnlyPermission() async {
        await perform {
            // Deliberately test the cloud ACL using only the isolated dummy record.
            guard isReadOnly, let record, var value = payload, let locator else { throw PilotError.invalidShare }
            value.revision += 1
            do {
                try await save(value, record: record, locator: locator)
                try await load()
                message = "UNEXPECTED: CloudKit accepted the test write. Do not use this sharing setup for real time records."
            } catch {
                guard Self.isPermissionDenial(error) else { throw error }
                try await load()
                message = "PASS: CloudKit rejected the attempted write with permission denied."
            }
        }
    }
    private static func isPermissionDenial(_ error: Error) -> Bool {
        guard let ckError = error as? CKError else { return false }
        if ckError.code == .permissionFailure { return true }
        guard ckError.code == .partialFailure,
              let failures = ckError.partialErrorsByItemID, !failures.isEmpty else { return false }
        return failures.values.contains { isPermissionDenial($0) } && failures.values.allSatisfy {
            isPermissionDenial($0) || ($0 as? CKError)?.code == .batchRequestFailed
        }
    }
    func reportInvitationResult(_ result: String) { message = result }
}

private struct TimekeeperPilotShareController: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    let onResult: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onResult: onResult) }
    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadOnly, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let onResult: (String) -> Void
        init(onResult: @escaping (String) -> Void) { self.onResult = onResult }
        func itemTitle(for csc: UICloudSharingController) -> String? { "VDOT Dummy Clock Test" }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            onResult("Invitation save failed: \(error.localizedDescription)")
        }
        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) { onResult("Private invitation settings saved. Refresh the test clock.") }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) { onResult("Sharing stopped. No local time records were changed.") }
    }
}
