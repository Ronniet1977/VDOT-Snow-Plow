import SwiftUI
import CloudKit

struct AdminTimeHomeView: View {
    
    @StateObject private var driverStore =
    CrewDriverStore()
    @StateObject private var supervisorStore =
    SupervisorSettingsStore()
    
    @ObservedObject var userStore: AppUserStore
    
    @StateObject private var requestStore =
        UserAccessRequestStore()
    @ObservedObject var appleAccountStore: AppleAccountStore
    @StateObject private var reviewRequestStore =
        MapReviewRequestStore()
    @StateObject private var inspectionStore =
        MapReviewInspectionStore()
    @ObservedObject var roleAssignmentStore: UserRoleAssignmentStore
    @StateObject private var userAppStatusStore =
        UserAppStatusStore()
    
    private var appleUser: AppUser? {

        guard let baseUser =
            appleAccountStore.matchingUser(
                from: userStore.users
            )
        else {
            return nil
        }

        let effective = roleAssignmentStore.effectiveUser(from: baseUser)
        return effective.isActive ? effective : nil
    }
    
    var body: some View {

        Group {

            if appleAccountStore.appleUserID != nil && (!roleAssignmentStore.hasLoaded || !userStore.hasLoaded) {
                VStack(spacing: 12) {
                    Text("Checking account access…")
                    Button("Retry") { Task { await userStore.syncFromCloud(); await roleAssignmentStore.syncFromCloud() } }
                    Button("Sign Out", role: .destructive) { appleAccountStore.signOut() }
                }
            } else if let appleUser {

                if appleUser.role == .driver {

                    DriverHomeView(
                        user: appleUser,
                        driverStore: driverStore,
                        appleAccountStore: appleAccountStore
                    )

                } else {

                    adminHome
                }

            } else if let signedInID = appleAccountStore.appleUserID,
                      userStore.users.contains(where: { $0.appleUserID == signedInID }) {
                VStack(spacing: 16) {
                    ContentUnavailableView("Account Inactive", systemImage: "person.crop.circle.badge.exclamationmark", description: Text("Contact your administrator to restore access."))
                    Button("Check Again") {
                        Task { await userStore.syncFromCloud(); await roleAssignmentStore.syncFromCloud() }
                    }
                    Button("Sign Out", role: .destructive) { appleAccountStore.signOut() }
                }
            } else if let appleUserID =
                        appleAccountStore.appleUserID {

                RequestAccessView(
                    requestStore: requestStore,
                    userStore: userStore,
                    appleUserID: appleUserID
                )

            } else {

                AppleSignInView(
                    requestStore: requestStore,
                    appleAccountStore: appleAccountStore,
                    userStore: userStore
                )
            }
        }
        // main startup task
        .task {

            await driverStore
                .syncFromCloud()

            await supervisorStore
                .syncFromCloud()

            await requestStore
                .syncFromCloud()
            
            await reviewRequestStore
                .syncFromCloud()
            
            await inspectionStore
                .syncFromCloud()
        }
        .task(
            id:
                "\(appleUser?.id.uuidString ?? "none")-\(appleUser?.role.rawValue ?? "none")-\(appleUser?.driverID?.uuidString ?? "none")-\(appleUser?.isAlsoDriver ?? false)"
        ) {

            guard let appleUser else {
                return
            }
            
            await NotificationManager.shared.subscribeForMapCompletions()

            await userAppStatusStore
                .syncFromCloud()

            if let appleUserID =
                appleUser.appleUserID {

                await userAppStatusStore
                    .updateCurrentUser(
                        appleUserID:
                            appleUserID
                    )
            }

            await NotificationManager.shared
                .requestPermission()

            if appleUser.role == .driver ||
                appleUser.isAlsoDriver {

                if let driverID = appleUser.driverID {

                    await NotificationManager.shared
                        .subscribeForMapReviewNotes(
                            driverID: driverID
                        )
                }
            }

            if let appleUserID =
                appleUser.appleUserID {

                await NotificationManager.shared
                    .subscribeForUserChanges(
                        appleUserID:
                            appleUserID
                    )
            }
            
            if let appleUserID =
                appleUser.appleUserID {

                await NotificationManager.shared
                    .subscribeForUserRoleAssignments(
                        appleUserID:
                            appleUserID
                    )
            }

            if appleUser.role == .admin {

                await NotificationManager.shared
                    .subscribeForAccessRequests()

                await NotificationManager.shared
                    .subscribeForMapAcknowledgements()

                await NotificationManager.shared
                    .subscribeForMapReviewInspections()

                await NotificationManager.shared
                    .subscribeForMapReviewNoteAcknowledgements()

                if let adminDriver {

                    await NotificationManager.shared
                        .subscribeForMapAssignments(
                            driverID:
                                adminDriver.id
                        )
                }
            }

            if appleUser.role == .supervisor ||
                (
                    appleUser.role == .admin &&
                    appleUser.isAlsoSupervisor
                ) {

                await NotificationManager.shared
                    .subscribeForMapReviewRequests()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .accessRequestNotificationReceived
            )
        ) { _ in

            Task {

                print(
                    "🔄 Refreshing access requests after push"
                )

                for attempt in 1...4 {

                    await requestStore
                        .syncFromCloud()

                    if !requestStore.requests.isEmpty {

                        print(
                            "🔴 Access request found on attempt",
                            attempt
                        )

                        break
                    }

                    try? await Task.sleep(
                        for: .seconds(2)
                    )
                }
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for:
                    .userRoleChangedNotificationReceived
            )
        ) { _ in

            Task {

                print(
                    "🔄 Refreshing user after role change"
                )

                let oldRole =
                    appleUser?.role

                for attempt in 1...4 {

                    await userStore
                        .syncFromCloud()

                    if appleUser?.role != oldRole {

                        print(
                            "✅ User role changed on attempt",
                            attempt
                        )

                        break
                    }

                    print(
                        "⏳ Role change not visible yet, attempt",
                        attempt
                    )

                    try? await Task.sleep(
                        for: .seconds(2)
                    )
                }
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for:
                    .mapReviewRequestNotificationReceived
            )
        ) { _ in

            Task {

                print(
                    "🔄 Refreshing supervisor review requests"
                )

                let previousCount =
                    reviewRequestStore
                        .requests
                        .count

                for attempt in 1...4 {

                    await reviewRequestStore
                        .syncFromCloud()

                    if reviewRequestStore
                        .requests
                        .count > previousCount {

                        print(
                            "✅ New map review request found on attempt",
                            attempt
                        )

                        break
                    }

                    print(
                        "⏳ Review request not visible yet, attempt",
                        attempt
                    )

                    try? await Task.sleep(
                        for: .seconds(2)
                    )
                }
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for:
                    .mapReviewInspectionNotificationReceived
            )
        ) { _ in

            Task {

                print(
                    "🔄 Refreshing admin map inspections"
                )

                for attempt in 1...4 {

                    await inspectionStore
                        .syncFromCloud()

                    print(
                        "🔎 Inspection refresh attempt:",
                        attempt,
                        "count:",
                        inspectionStore
                            .inspections
                            .count
                    )

                    if attempt < 4 {

                        try? await Task.sleep(
                            for:
                                .seconds(2)
                        )
                    }
                }

                print(
                    "✅ Admin map inspections refreshed"
                )
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for:
                    .userRoleAssignmentChangedNotificationReceived
            )
        ) { _ in

            Task {

                print(
                    "🔄 Refreshing effective role assignment"
                )

                for attempt in 1...4 {

                    await roleAssignmentStore
                        .syncFromCloud()

                    print(
                        "✅ Role assignment refresh attempt:",
                        attempt
                    )

                    if attempt < 4 {

                        try? await Task.sleep(
                            for: .seconds(2)
                        )
                    }
                }
            }
        }
    }
    
    private var adminDriver: CrewDriver? {

        guard let appleUser,
              appleUser.role == .admin
        else {
            return nil
        }

        return driverStore.drivers.first {
            $0.name.localizedCaseInsensitiveCompare(
                appleUser.name
            ) == .orderedSame
        }
    }
        
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmSignOut = false

    private var pendingAccessCount: Int {
        requestStore.requests.filter { request in
            request.status == "pending" &&
            !userStore.users.contains { $0.appleUserID == request.appleUserID }
        }.count
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 600 : 300), spacing: 14)]
    }

    private var adminHome: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let account = appleUser {
                        Label(account.name, systemImage: "person.crop.circle")
                            .foregroundStyle(.secondary)
                        if account.role == .admin || account.role == .supervisor {
                            Text("Operations").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: columns, spacing: 14) {
                                NavigationLink {
                                    AdminStatusBoardView(
                                        driverStore: driverStore,
                                        canEdit: appleUser?.role == .admin,
                                        supervisorCategory:
                                            appleUser?.role == .supervisor
                                            ? appleUser?.category
                                            : nil,
                                        currentUser:
                                            appleUser,
                                        userStore:
                                            userStore,
                                        roleAssignmentStore:
                                            roleAssignmentStore,
                                        inspectionStore:
                                            inspectionStore,
                                        reviewRequestStore: reviewRequestStore
                                    )
                                } label: {
                                    tile("Status Board", "Crew hours and map assignments", "clock.fill", .blue)
                                }
                                if account.role == .admin {
                                    NavigationLink {
                                        AdminMapProgressView(adminName: account.name, driverStore: driverStore)
                                    } label: {
                                        tile("Map Progress", "See which maps are open or done", "map.fill", .green)
                                    }
                                    NavigationLink {
                                        TimekeeperSummaryView(driverStore: driverStore, admin: account)
                                    } label: {
                                        tile("Timekeeper Summary", "Individual daily and storm timesheets", "list.clipboard", .teal)
                                    }
                                }
                                if account.role == .supervisor || account.isAlsoSupervisor {
                                    NavigationLink {
                                        SupervisorMapReviewView(reviewRequestStore: reviewRequestStore, driverStore: driverStore, supervisorUser: account, userStore: userStore, roleAssignmentStore: roleAssignmentStore)
                                    } label: {
                                        tile("Pending Map Checks", "Review map check requests", "checklist", .orange)
                                    }
                                }
                                if account.isAlsoDriver, let driverID = account.driverID,
                                   let linkedDriver = driverStore.drivers.first(where: { $0.id == driverID }) {
                                    NavigationLink {
                                        DriverHomeView(
                                            user: driverUser(
                                                from: account,
                                                driverID: linkedDriver.id
                                            ),
                                            driverStore: driverStore,
                                            appleAccountStore: appleAccountStore
                                        )
                                    } label: {
                                        tile("Driver View", "Open my assigned maps", "steeringwheel", .indigo)
                                    }
                                }
                            }
                        }

                        Text("Crew").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            .padding(.top, 8)
                        Text("\(driverStore.drivers.filter { $0.isActive }.count) active drivers")
                            .foregroundStyle(.secondary)
                        if account.role == .admin {
                            VStack(spacing: 0) {
                                NavigationLink {
                                    UserAccessRequestsView(
                                        requestStore: requestStore,
                                        userStore: userStore,
                                        driverStore: driverStore,
                                        supervisorStore: supervisorStore,
                                        roleAssignmentStore: roleAssignmentStore,
                                        currentAppleUserID: appleAccountStore.appleUserID
                                    )
                                } label: {
                                    row("Access Requests", "person.badge.plus", count: pendingAccessCount)
                                }
                                Divider()
                                NavigationLink {
                                    CrewDriversView(
                                        store:
                                            driverStore
                                    )
                                } label: {
                                    row("Drivers", "person.3", total: driverStore.drivers.count)
                                }
                                Divider()
                                NavigationLink {
                                    SupervisorSettingsView(
                                        userStore:
                                            userStore
                                    )
                                } label: {
                                    row("Supervisors", "person.2.badge.gearshape")
                                }
                                Divider()
                                NavigationLink {
                                    AppUsersView(
                                        userAppStatusStore:
                                            userAppStatusStore,
                                        store:
                                            userStore,
                                        driverStore:
                                            driverStore,
                                        supervisorStore:
                                            supervisorStore,
                                        roleAssignmentStore:
                                            roleAssignmentStore,
                                        currentAppleUserID:
                                            appleAccountStore.appleUserID
                                    )
                                } label: {
                                    row("Users", "person.crop.circle.badge.checkmark")
                                }
                            }
                            .padding(.horizontal)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                        }

                        Button(role: .destructive) {
                            confirmSignOut = true
                        } label: {
                            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                                .foregroundStyle(.red)
                                .frame(minHeight: 48)
                        }
                        .confirmationDialog("Sign out of \\(account.name)?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                            Button("Sign Out", role: .destructive) { appleAccountStore.signOut() }
                            Button("Cancel", role: .cancel) {}
                        }
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 920, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(appleUser?.role == .supervisor ? "Supervisor Dashboard" : "Admin Dashboard")
        }
    }

    private func tile(_ title: String, _ detail: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color)
                    .frame(width: 42, height: 42)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .padding()
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .contentShape(Rectangle())
    }

    private func row(_ title: String, _ icon: String, count: Int = 0, total: Int? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.blue).frame(width: 30).accessibilityHidden(true)
            Text(title)
            Spacer()
            if count > 0 {
                Text("\\(count)").font(.subheadline.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.red, in: Capsule())
                    .accessibilityLabel("\\(count) pending")
            }
            if let total {
                Text("\\(total)").foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private func driverUser(
        from user: AppUser,
        driverID: UUID
    ) -> AppUser {

        var copy = user
        copy.driverID = driverID
        return copy
    }
}
