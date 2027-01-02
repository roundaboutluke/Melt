//
//  LayoutStore.swift
//  Ice
//

import Combine
import Foundation
import MeltCore
import OSLog

/// Stores the user's profiles and triggers, and works out which layout applies.
@MainActor
final class LayoutStore: ObservableObject {
    /// The user's profiles.
    @Published private(set) var library = ProfileLibrary()

    /// The user's triggers.
    @Published var triggers = [Trigger]()

    /// The combined effect of the triggers that are currently active.
    @Published private(set) var outcome = TriggerOutcome()

    /// The object that checks the conditions of triggers.
    private let monitor = TriggerMonitor()

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    /// The profile in effect.
    var activeProfile: Profile {
        library.effectiveProfile(override: outcome.profileID)
    }

    /// Performs the initial setup of the store.
    func performSetup() {
        library = load(ProfileLibrary.self, forKey: .profiles) ?? library
        triggers = load([Trigger].self, forKey: .triggers) ?? triggers
        configureCancellables()
        monitor.start()
    }

    /// Configures the internal observers for the store.
    private func configureCancellables() {
        var c = Set<AnyCancellable>()

        $library
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] library in
                self?.save(library, forKey: .profiles)
            }
            .store(in: &c)

        $triggers
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] triggers in
                self?.save(triggers, forKey: .triggers)
            }
            .store(in: &c)

        $triggers
            .combineLatest(monitor.$environment)
            .map { triggers, environment in
                TriggerOutcome(triggers: triggers, environment: environment)
            }
            .removeDuplicates()
            .sink { [weak self] outcome in
                self?.outcome = outcome
            }
            .store(in: &c)

        cancellables = c
    }

    /// Changes the layout of the active profile.
    func updateLayout(_ body: (inout SectionLayout) -> Void) {
        library.updateLayout(of: activeProfile.id, body)
    }

    /// Changes the layouts of all profiles.
    func updateAllLayouts(_ body: (inout SectionLayout) -> Void) {
        for profile in library.profiles {
            library.updateLayout(of: profile.id, body)
        }
    }

    /// Selects a profile.
    func selectProfile(_ id: UUID) {
        library.select(id)
    }

    /// Adds a profile with the current layout, and selects it.
    func addProfile(named name: String) {
        let profile = library.add(name: name, copying: activeProfile.id)
        library.select(profile.id)
    }

    /// Renames a profile.
    func renameProfile(_ id: UUID, to name: String) {
        library.rename(id, to: name)
    }

    /// Removes a profile.
    func removeProfile(_ id: UUID) {
        library.remove(id)
        // A trigger that points at a missing profile would silently do nothing.
        triggers.removeAll { $0.action == .useProfile(id) }
    }

    /// Returns the stored value for a key.
    private func load<Value: Decodable>(_ type: Value.Type, forKey key: Defaults.Key) -> Value? {
        guard let data = Defaults.data(forKey: key) else {
            return nil
        }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            Logger.serialization.error("Error decoding \(key.rawValue, privacy: .public): \(error, privacy: .public)")
            return nil
        }
    }

    /// Stores the value for a key.
    private func save(_ value: some Encodable, forKey key: Defaults.Key) {
        do {
            Defaults.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            Logger.serialization.error("Error encoding \(key.rawValue, privacy: .public): \(error, privacy: .public)")
        }
    }
}
