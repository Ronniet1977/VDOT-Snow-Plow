//
//  UserRoleAssignmentStore.swift
//  VDOT Snow Plow
//
//  Created by Ronald Thayer Jr on 10/12/26.
//

import Foundation
import Combine

@MainActor
final class UserRoleAssignmentStore:
    ObservableObject {

    @Published var assignments:
        [UserRoleAssignment] = []

    @Published private(set) var hasLoaded = false
    private let cloud =
        CloudUserRoleAssignmentService.shared

    func syncFromCloud() async {

        do {

            let fresh = try await cloud.fetchAssignments()
            mergeAssignments(fresh)

            hasLoaded = true
            print(
                "☁️ User role assignments synced:",
                assignments.count
            )

        } catch {

            print(
                "❌ User role assignment sync failed:",
                error
            )
        }
    }

    private func mergeAssignments(_ fresh: [UserRoleAssignment]) {
        var merged: [UUID: UserRoleAssignment] = [:]
        for item in assignments { merged[item.id] = item }
        for item in fresh { merged[item.id] = item }
        assignments = Array(merged.values)
    }

    func latestAssignment(
        for appleUserID: String
    ) -> UserRoleAssignment? {

        assignments
            .filter {
                $0.appleUserID ==
                    appleUserID
            }
            .sorted {
                $0.updatedAt >
                    $1.updatedAt
            }
            .first
    }

    func effectiveUser(
        from user: AppUser
    ) -> AppUser {

        guard
            let appleUserID =
                user.appleUserID,
            let assignment =
                latestAssignment(
                    for:
                        appleUserID
                )
        else {
            return user
        }

        var effective =
            user

        effective.role =
            assignment.role

        effective.category =
            assignment.category

        effective.driverID =
            assignment.driverID

        effective.isAlsoDriver =
            assignment.isAlsoDriver

        effective.isAlsoSupervisor =
            assignment.isAlsoSupervisor

        effective.isActive =
            user.isActive && assignment.isActive

        return effective
    }

    enum AccountChangeError: LocalizedError {
        case notAdmin, noAccount, protectedAdmin, lastAdmin, alreadyRegistered, changed
        var errorDescription: String? {
            switch self {
            case .notAdmin: return "Only an active administrator can manage accounts."
            case .noAccount: return "This account is no longer available. Refresh and try again."
            case .protectedAdmin: return "You cannot deactivate or demote your own administrator account or the developer administrator."
            case .lastAdmin: return "At least one linked, active administrator is required."
            case .alreadyRegistered: return "This Apple account is already registered or has an older role record. Use Users to manage access, or ask the developer to review the old record."
            case .changed: return "This account changed since you opened it. Refresh and try again."
            }
        }
    }

    // Always check the full current cloud lists, including effective role overrides,
    // before making any account-management changes or role-sync side effects.
    func authorizedUsers(actorAppleID: String?) async throws -> [AppUser] {
        let baseUsers = try await CloudAppUserService.shared.fetchUsers()
        let freshAssignments = try await cloud.fetchAssignments()
        mergeAssignments(freshAssignments)
        hasLoaded = true
        let effective = baseUsers.map { base -> AppUser in
            var result = effectiveUser(from: base)
            result.isActive = base.isActive && result.isActive
            return result
        }
        guard let actorAppleID, effective.contains(where: {
            $0.appleUserID == actorAppleID && $0.isActive && $0.role == .admin
        }) else { throw AccountChangeError.notAdmin }
        return effective
    }

    func validateChange(from original: AppUser, to changed: AppUser, actorAppleID: String?) async throws -> AppUser {
        let users = try await authorizedUsers(actorAppleID: actorAppleID)
        guard let current = users.first(where: { $0.id == original.id }) else {
            throw AccountChangeError.noAccount
        }
        guard current == original else { throw AccountChangeError.changed }
        if current.role == .admin && (changed.role != .admin || !changed.isActive) {
            if current.appleUserID != nil && (current.appleUserID == actorAppleID || current.appleUserID == AppUserStore.developerAppleUserID) {
                throw AccountChangeError.protectedAdmin
            }
            guard users.contains(where: { $0.id != current.id && $0.role == .admin && $0.isActive && $0.appleUserID != nil }) else {
                throw AccountChangeError.lastAdmin
            }
        }
        return current
    }

    func saveCheckedAssignment(for user: AppUser, original: AppUser, actorAppleID: String?) async throws {
        _ = try await validateChange(from: original, to: user, actorAppleID: actorAppleID)
        try await saveAssignment(for: user)
    }

    private func saveAssignment(
        for user: AppUser
    ) async throws {

        guard let appleUserID =
            user.appleUserID
        else {
            return
        }

        let assignment =
            UserRoleAssignment(
                appleUserID:
                    appleUserID,
                role:
                    user.role,
                category:
                    user.category,
                driverID:
                    user.driverID,
                isAlsoDriver:
                    user.isAlsoDriver,
                isAlsoSupervisor:
                    user.isAlsoSupervisor,
                isActive:
                    user.isActive,
                updatedAt:
                    Date()
            )

        try await cloud
            .saveAssignment(
                assignment
            )

        mergeAssignments([assignment])

        print(
            "✅ Role assignment saved for:",
            user.name
        )
    }
}
