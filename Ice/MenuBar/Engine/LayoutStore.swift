//
//  LayoutStore.swift
//  Melt
//

import Combine
import Foundation
import MeltCore
import OSLog

/// Stores the user's profiles and triggers, and works out which layout applies.
@MainActor
final class LayoutStore: ObservableObject {
    @Published private(set) var library = ProfileLibrary()

    @Published var triggers = [Trigger]()

    /// The combined effect of the triggers that are currently active.
    @Published private(set) var outcome = TriggerOutcome()

    private let monitor = TriggerMonitor()
    private var cancellables = Set<AnyCancellable>()

    /// The profile in effect.
    var activeProfile: Profile {
        library.effectiveProfile(override: outcome.profileID)
    }

    func performSetup() {
        library = load(ProfileLibrary.self, forKey: .profiles) ?? library
        triggers = load([Trigger].self, forKey: .triggers) ?? triggers

        $library.dropFirst()
            .removeDuplicates()
            .sink { [weak self] in self?.save($0, forKey: .profiles) }
            .store(in: &cancellables)
        $triggers.dropFirst()
            .removeDuplicates()
            .sink { [weak self] in self?.save($0, forKey: .triggers) }
            .store(in: &cancellables)
        $triggers.combineLatest(monitor.$environment)
            .map { TriggerOutcome(triggers: $0, environment: $1) }
            .removeDuplicates()
            .sink { [weak self] in self?.outcome = $0 }
            .store(in: &cancellables)

        monitor.start()
    }

    /// Changes the layout of the active profile.
    func updateLayout(_ body: (inout SectionLayout) -> Void) {
        library.updateLayout(of: activeProfile.id, body)
    }

    func selectProfile(_ id: UUID) { library.select(id) }

    func addProfile(named name: String) {
        let profile = library.add(name: name, copying: activeProfile.id)
        library.select(profile.id)
    }

    func renameProfile(_ id: UUID, to name: String) { library.rename(id, to: name) }

    func removeProfile(_ id: UUID) {
        library.remove(id)
        // A trigger that points at a missing profile would silently do nothing.
        triggers.removeAll { $0.action == .useProfile(id) }
    }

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

    private func save(_ value: some Encodable, forKey key: Defaults.Key) {
        do {
            Defaults.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            Logger.serialization.error("Error encoding \(key.rawValue, privacy: .public): \(error, privacy: .public)")
        }
    }
}
