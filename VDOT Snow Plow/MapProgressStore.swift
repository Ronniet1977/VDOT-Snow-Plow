
import Foundation
import Combine

@MainActor
final class MapProgressStore: ObservableObject {
    
    @Published private(set) var refreshFailed = false
    @Published var reports: [MapProgressReport] = []
    @Published var resets: [MapProgressReset] = []
    
    private let resetCloud =
    CloudMapProgressResetService.shared
    
    private let cloud = CloudMapProgressService.shared
    private var refreshID = UUID()
    
    // MARK: - Load CloudKit Reports
    
    
    func syncFromCloud() async {

        let token = UUID()
        refreshID = token

        do {

            let fetchedReports =
                try await cloud.fetchReports()

            let fetchedResets =
                try await resetCloud.fetchResets()

            guard token == refreshID,
                  !Task.isCancelled else {
                return
            }

            reports = fetchedReports
            resets = fetchedResets
            refreshFailed = false

            print(
                "☁️ Map progress loaded:",
                reports.count,
                "reports,",
                resets.count,
                "resets"
            )

        } catch {

            guard token == refreshID,
                  !Task.isCancelled else {
                return
            }

            refreshFailed = true

            print(
                "❌ Map progress sync failed:",
                error
            )
        }
    }
    
    // Refresh that reports errors to the caller.
    // Used before confirming driver progress.
    private func refreshBeforeConfirmation()
    async throws {
        
        let fetchedReports =
        try await cloud.fetchReports()
        
        let fetchedResets =
        try await resetCloud.fetchResets()
        
        reports = fetchedReports
        resets = fetchedResets
    }
    
    // MARK: - Driver Confirms Roads Opened
    
    
    // MARK: - Driver Confirms Roads Opened
    
    func confirmRoadsOpened(
        stormID: UUID,
        mapNumber: String,
        driverID: UUID,
        resetVersion: Int,
        since: Date
    ) async throws {
        
        try await refreshBeforeConfirmation()
        
        guard currentProgress(
            stormID: stormID,
            mapNumber: mapNumber,
            driverID: driverID,
            since: since
        )?.roadsOpened != true else {
            
            print("✅ Roads already confirmed")
            return
        }
        
        let report = MapProgressReport(
            stormID: stormID,
            mapNumber: mapNumber,
            driverID: driverID,
            roadsOpened: true,
            roadsOpenedAt: Date(),
            resetVersion: resetVersion
        )
        
        try await cloud.saveReport(report)
        
        reports.append(report)
    }
    
    // MARK: - Driver Confirms Curb To Curb
    
    func confirmCurbToCurb(
        stormID: UUID,
        mapNumber: String,
        driverID: UUID,
        resetVersion: Int,
        since: Date
    ) async throws {
        
        try await refreshBeforeConfirmation()
        
        guard let latest = currentProgress(
            stormID: stormID,
            mapNumber: mapNumber,
            driverID: driverID,
            since: since
        ), latest.roadsOpened else {
            return
        }
        
        let report = MapProgressReport(
            stormID: stormID,
            mapNumber: mapNumber,
            driverID: driverID,
            roadsOpened: true,
            curbToCurbComplete: true,
            roadsOpenedAt: latest.roadsOpenedAt,
            curbToCurbCompletedAt: Date(),
            resetVersion: resetVersion
        )
        
        try await cloud.saveReport(report)
        
        reports.append(report)
    }
    
    // MARK: - Latest Driver Report
    
    func latestReport(
        stormID: UUID,
        mapNumber: String,
        driverID: UUID,
        resetVersion: Int
    ) -> MapProgressReport? {
        
        let resetDate = latestResetDate(
            stormID: stormID,
            mapNumber: mapNumber,
            driverID: driverID
        )
        
        return reports
            .filter { report in
                
                report.stormID == stormID &&
                report.mapNumber == mapNumber &&
                report.driverID == driverID &&
                report.resetVersion == resetVersion &&
                (
                    resetDate == nil ||
                    report.updatedAt > resetDate!
                )
            }
            .max {
                $0.updatedAt < $1.updatedAt
            }
    }
    
    // MARK: - Overall Map Status
    
    
    func mapStage(_ stages: [MapProgressStage]) -> MapProgressStage {
        guard !stages.isEmpty else { return .notStarted }
        if stages.allSatisfy({ $0 == .done }) {
            return .done
        }
        
        if stages.allSatisfy({
            $0 == .openedUp || $0 == .done
        }) {
            return .openedUp
        }
        
        return .notStarted
    }
    
    // MARK: - Latest Applicable Admin Reset
    
    func latestResetDate(
        stormID: UUID,
        mapNumber: String,
        driverID: UUID
    ) -> Date? {
        
        resets
            .filter { reset in
                reset.stormID == stormID &&
                reset.mapNumber == mapNumber &&
                (
                    reset.driverID == nil ||
                    reset.driverID == driverID
                )
            }
            .map(\.resetAt)
            .max()
    }
    
    
    func currentProgress(
        stormID: UUID,
        mapNumber: String,
        driverID: UUID,
        since: Date
    ) -> MapProgressReport? {
        
        let resetDate = latestResetDate(
            stormID: stormID,
            mapNumber: mapNumber,
            driverID: driverID
        )
        
        return reports
            .filter { report in
                report.stormID == stormID &&
                report.mapNumber == mapNumber &&
                report.driverID == driverID &&
                report.updatedAt >= since &&
                (
                    resetDate == nil ||
                    report.updatedAt > resetDate!
                )
            }
            .max {
                $0.updatedAt < $1.updatedAt
            }
    }
    
    // MARK: - Admin Clear Progress
    
    func clearProgress(
        stormID: UUID,
        mapNumber: String,
        driverID: UUID? = nil,
        resetBy: String
    ) async throws {
        
        let reset = MapProgressReset(
            stormID: stormID,
            mapNumber: mapNumber,
            driverID: driverID,
            resetBy: resetBy,
            resetAt: Date()
        )
        
        // Save first, then update the screen.
        try await resetCloud.saveReset(reset)
        
        resets.append(reset)
        
        print(
            "✅ Admin cleared map progress:",
            mapNumber,
            driverID?.uuidString ?? "All drivers",
            "by:",
            resetBy
        )
    }
}


