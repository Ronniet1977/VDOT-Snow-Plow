import Foundation
import SwiftUI
import Combine

@MainActor
final class CrewDriverStore: ObservableObject {
    
    @Published var drivers:
    [CrewDriver] = []
    
    @Published private(set) var pendingRosterChanges: Set<UUID> = []
    @Published var rosterError: String?
    private var rosterRevision = 0

    private let fileName =
    "CrewDrivers.json"
    
    private let cloud =
        CloudDriverService.shared
    
    init() {
        load()
    }
    
    func load() {
        
        drivers =
        LocalStore.shared.load(
            [CrewDriver].self,
            fileName: fileName,
            defaultValue: []
        )
    }
    
    func save() {
        
        LocalStore.shared.save(
            drivers,
            fileName: fileName
        )
    }
    
    func add(
        name: String,
        truckNumber: String,
        category: CrewCategory
    ) {
        
        let driver =
        CrewDriver(
            name: name,
            truckNumber: truckNumber,
            category: category
        )
        
        drivers.append(driver)
        
        drivers.sort {
            $0.name.localizedCaseInsensitiveCompare(
                $1.name
            ) == .orderedAscending
        }
        
        save()
        
        Task {

            do {

                try await cloud.saveDriver(
                    driver
                )

                print(
                    "☁️ Driver uploaded:",
                    driver.name
                )

            } catch {

                print(
                    "❌ Driver CloudKit save failed:",
                    error
                )
            }
        }
    }
    
    func update(
        _ driver: CrewDriver
    ) {
        
        guard
            let index =
                drivers.firstIndex(
                    where: {
                        $0.id == driver.id
                    }
                )
        else {
            return
        }
        
        drivers[index] = driver
        
        save()
        
        Task {

            do {

                try await cloud.saveDriver(
                    driver
                )

                print(
                    "☁️ Driver updated:",
                    driver.name
                )

            } catch {

                print(
                    "❌ Driver CloudKit update failed:",
                    error
                )
            }
        }
    }
    
    func delete(
        _ driver: CrewDriver
    ) {
        
        drivers.removeAll {
            $0.id == driver.id
        }
        
        save()
        
        Task {

            do {

                try await cloud.deleteDriver(
                    driver
                )

                print(
                    "☁️ Driver deleted:",
                    driver.name
                )

            } catch {

                print(
                    "❌ Driver CloudKit delete failed:",
                    error
                )
            }
        }
    }
    
    func setActive(
        _ driver: CrewDriver,
        active: Bool
    ) {

        guard
            let index =
                drivers.firstIndex(
                    where: {
                        $0.id == driver.id
                    }
                )
        else {
            return
        }

        drivers[index].isActive =
            active

        let updatedDriver =
            drivers[index]

        save()

        Task {

            do {

                try await cloud
                    .saveDriver(
                        updatedDriver
                    )

                print(
                    "☁️ Driver active updated:",
                    updatedDriver.name,
                    active
                )

            } catch {

                print(
                    "❌ Driver active CloudKit update failed:",
                    error
                )
            }
        }
    }
    
    // The manual roster toggle stays at its last confirmed value while saving.
    func setActiveConfirmed(_ driver: CrewDriver, active: Bool) async {
        guard drivers.contains(where: { $0.id == driver.id }),
              !pendingRosterChanges.contains(driver.id) else { return }
        pendingRosterChanges.insert(driver.id)
        rosterRevision += 1
        defer {
            pendingRosterChanges.remove(driver.id)
            rosterRevision += 1
        }
        do {
            try await cloud.saveActive(driverID: driver.id, active: active)
            if let index = drivers.firstIndex(where: { $0.id == driver.id }) {
                drivers[index].isActive = active
                save()
            }
        } catch {
            // A failed or ambiguous save must not silently appear successful.
            rosterError = "\(driver.name): could not confirm the roster change. Refresh and try again. \(error.localizedDescription)"
        }
    }

    func syncFromCloud() async {

        do {

            let revision = rosterRevision
            guard pendingRosterChanges.isEmpty else { return }
            var cloudDrivers = try await cloud.fetchDrivers()
            guard revision == rosterRevision, pendingRosterChanges.isEmpty else { return }

            // Query results can lag a record save. A changed roster flag is
            // confirmed by record ID before it replaces the local flag.
            for index in cloudDrivers.indices {
                let item = cloudDrivers[index]
                if let local = drivers.first(where: { $0.id == item.id }),
                   local.isActive != item.isActive {
                    let verified = try await cloud.fetchActive(driverID: item.id)
                    guard revision == rosterRevision, pendingRosterChanges.isEmpty else { return }
                    cloudDrivers[index].isActive = verified
                }
            }

            guard revision == rosterRevision, pendingRosterChanges.isEmpty else { return }
            for cloudDriver in cloudDrivers {

                if let index =
                    drivers.firstIndex(
                        where: {
                            $0.id ==
                            cloudDriver.id
                        }
                    ) {

                    drivers[index] =
                        cloudDriver

                } else {

                    drivers.append(
                        cloudDriver
                    )
                }
            }

            drivers.sort {
                $0.name
                    .localizedCaseInsensitiveCompare(
                        $1.name
                    )
                ==
                .orderedAscending
            }

            save()

            print(
                "☁️ Drivers merged from CloudKit:",
                cloudDrivers.count
            )

        } catch {

            print(
                "❌ Driver CloudKit fetch failed:",
                error
            )
        }
    }
}

