import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject var vm: TimeViewModel
    
    @StateObject private var userStore =
    AppUserStore()
    
    @StateObject private var appleAccountStore =
    AppleAccountStore()
    
    @StateObject private var roleAssignmentStore = UserRoleAssignmentStore()

    @StateObject private var mapAssignmentStore =
    DriverMapAssignmentStore.shared
    @StateObject private var versionControlStore =
    AppVersionControlStore()
    
    private var currentUser: AppUser? {
        guard let base = appleAccountStore.matchingUser(from: userStore.users),
              userStore.hasLoaded, roleAssignmentStore.hasLoaded else { return nil }
        let effective = roleAssignmentStore.effectiveUser(from: base)
        return effective.isActive ? effective : nil
    }
    
    private var shouldShowMapsTab: Bool {
        
        guard let currentUser else {
            return true
        }
        
        guard currentUser.role == .driver else {
            return true
        }
        
        guard let driverID =
                currentUser.driverID
        else {
            return true
        }
        
        let hasActiveAssignment =
        mapAssignmentStore
            .activeAssignments
            .contains {
                $0.driverID == driverID &&
                $0.completedAt == nil
            }
        
        return hasActiveAssignment == false
    }
    
    var body: some View {
        
        Group {
            
            if versionControlStore.isChecking {
                
                ProgressView(
                    "Checking app version..."
                )
                
            } else if versionControlStore.requiresUpdate {
                
                updateRequiredView
                
            } else {
                
                TabView {
                    AdminTimeHomeView(userStore: userStore, appleAccountStore: appleAccountStore, roleAssignmentStore: roleAssignmentStore)
                        .tabItem {
                            Label(
                                "Times",
                                systemImage:
                                    "clock"
                            )
                        }
                    
                    if currentUser != nil && shouldShowMapsTab {
                        
                        MapsView()
                            .tabItem {
                                Label(
                                    "Maps",
                                    systemImage:
                                        "map"
                                )
                            }
                    }
                    
                    if let currentUser {
                        ExportView(
                            currentUser: currentUser
                        )
                        .tabItem { Label("Export", systemImage: "square.and.arrow.up") }
                    
                        NavigationStack {
                            SettingsView(isSetupMode: false, onContinue: nil)
                        }
                        .tabItem { Label("Settings", systemImage: "gear") }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .mapAssignmentChangedNotificationReceived)) { _ in
                    Task {
                        let before = mapAssignmentStore.activeAssignments.map(\.id)
                        for attempt in 0..<4 {
                            await mapAssignmentStore.syncFromCloud()
                            if before != mapAssignmentStore.activeAssignments.map(\.id) { break }
                            if attempt < 3 { try? await Task.sleep(for: .seconds(2)) }
                        }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    Task {
                        await userStore.syncFromCloud()
                        await roleAssignmentStore.syncFromCloud()
                        _ = await mapAssignmentStore.syncFromCloud()
                    }
                }
                .task(
                    id:
                        appleAccountStore
                        .appleUserID
                ) {
                    
                    await userStore
                        .syncFromCloud()
                    
                    await userStore
                        .createDefaultAdminIfNeeded(
                            appleUserID:
                                appleAccountStore
                                .appleUserID
                        )
                    
                    await roleAssignmentStore.syncFromCloud()
                    await mapAssignmentStore.syncFromCloud()
                }
            }
        }
        .task {
            
            await versionControlStore
                .checkVersion()
        }
    }
    
    @ViewBuilder
    private var updateRequiredView: some View {

        VStack(
            spacing: 20
        ) {

            Image(
                systemName:
                    "arrow.down.circle.fill"
            )
            .font(
                .system(size: 70)
            )

            Text(
                "Update Required"
            )
            .font(
                .largeTitle.bold()
            )

            Text(
                versionControlStore
                    .control?
                    .message
                ??
                "Please update VDOT Snow Plow to continue."
            )
            .multilineTextAlignment(
                .center
            )
            .foregroundStyle(
                .secondary
            )
            
            Button("Update App") {

                if let url = URL(
                    string: "itms-beta://beta.itunes.apple.com/"
                ) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)

            Text(
                AppVersionInfo.display
            )
            .font(
                .caption
            )
            .foregroundStyle(
                .secondary
            )
        }
        .padding()
    }
}
