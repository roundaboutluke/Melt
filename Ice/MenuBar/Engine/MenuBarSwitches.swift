//
//  MenuBarSwitches.swift
//  Ice
//

import Cocoa
import MeltCore
import OSLog

/// Hides items by turning them off, the way System Settings does.
///
/// Every item has a switch, except for the clock and Control Center. See
/// ``MenuBarRestriction`` for those.
///
/// How macOS stores these settings was worked out by the Chest project
/// (https://github.com/boringbar/chest, MIT license).
@MainActor
final class MenuBarSwitches {
    /// The key that macOS stores the switches of apps with.
    private static let allowListKey = "trackedApplications" as CFString

    /// The key that the journal is stored with.
    private static let journalKey = "SwitchJournal"

    /// The logger for the switches.
    private let logger = Logger(category: "MenuBarSwitches")

    /// The items that were turned off by this app.
    private var journal: SwitchJournal {
        didSet {
            if journal != oldValue {
                save(journal)
            }
        }
    }

    /// Whether the journal has been compared to the state of the switches.
    private var isReconciled = false

    /// The apps that are turned off at the moment.
    private(set) var hiddenApps = Set<String>()

    /// The preferences that hide their item at the moment.
    private(set) var hiddenPreferences = Set<PreferenceSwitch>()

    /// The apps that macOS has no switch for. It adds one once it has shown
    /// one of their items.
    private(set) var unlistedApps = Set<String>()

    /// Creates an instance that continues where the last one left off.
    init() {
        let data = UserDefaults.standard.data(forKey: Self.journalKey)
        self.journal = data.flatMap { try? JSONDecoder().decode(SwitchJournal.self, from: $0) } ?? SwitchJournal()
    }

    /// Returns a Boolean value that indicates whether the items of a unit's
    /// app are turned off.
    func isHidden(_ unit: HideUnit) -> Bool {
        if let preference = PreferenceSwitch(unit: unit) {
            return hiddenPreferences.contains(preference)
        }
        guard case .app(let bundleID) = unit.appUnit else {
            return false
        }
        return hiddenApps.contains(bundleID)
    }

    /// Turns the given items off, and those off that were before back on.
    ///
    /// Items that the user turned off in System Settings are left alone.
    ///
    /// - Returns: Whether anything was changed.
    @discardableResult
    func hide(apps: Set<AllowList.App>, preferences: Set<PreferenceSwitch>) -> Bool {
        var list = loadAllowList()
        if let current = list, apps.contains(where: { $0.bundleID == HideUnit.overrideIndicatorBundleID }) {
            list = addIndicator(to: current)
        }
        let entries = Dictionary(uniqueKeysWithValues: apps.map { ($0, list?.entries(for: $0) ?? []) })

        if !isReconciled, let list {
            // The user may have changed something while the app wasn't running.
            isReconciled = true
            journal.forgetVisibleItems(isAllowed: list.isAllowed, value: Self.value)
        }

        var new = journal
        let changes = new.update(
            hiding: list == nil ? journal.entries : entries.values.reduce(into: []) { $0.formUnion($1) },
            preferences: preferences,
            isAllowed: { list?.isAllowed($0) },
            value: Self.value
        )
        if !changes.isEmpty {
            logger.debug("""
                Turning off \(changes.entriesToHide.sorted() + changes.preferencesToHide.map(\.key), privacy: .public), \
                on \(changes.entriesToShow.sorted() + changes.preferencesToRestore.keys.map(\.key), privacy: .public)
                """)
        }

        journal = journal.union(new)
        for entry in changes.entriesToHide {
            list?.setAllowed(false, for: entry)
        }
        for entry in changes.entriesToShow {
            list?.setAllowed(true, for: entry)
        }
        if let list, !changes.entriesToHide.isEmpty || !changes.entriesToShow.isEmpty {
            store(list)
        }
        for preference in changes.preferencesToHide {
            Self.setValue(preference.hiddenValue, for: preference)
        }
        for (preference, value) in changes.preferencesToRestore {
            Self.setValue(value, for: preference)
            if let agent = preference.agent {
                start(agent)
            }
        }
        journal = new

        hiddenApps = Set(entries.filter { !$1.isEmpty && $1.allSatisfy { list?.isAllowed($0) == false } }.keys.map(\.bundleID))
        unlistedApps = list == nil ? [] : Set(entries.filter(\.value.isEmpty).keys.map(\.bundleID))
        hiddenPreferences = preferences.filter { Self.value(of: $0) == $0.hiddenValue }
        for agent in hiddenPreferences.compactMap(\.agent) {
            stop(agent) // macOS starts them at login, no matter what.
        }
        return !changes.isEmpty
    }

    /// Adds a switch for the override indicator, if there is none.
    ///
    /// macOS only adds switches for the items of apps. It ignores a new one that
    /// is turned off, so this has to be stored before the indicator is hidden.
    private func addIndicator(to list: AllowList) -> AllowList {
        var new = list
        guard
            list.isAllowed(HideUnit.overrideIndicatorBundleID) == nil,
            new.addEntry(for: HideUnit.overrideIndicatorBundleID)
        else {
            return list
        }
        logger.debug("Adding a switch for the override indicator")
        store(new)
        return new
    }

    // MARK: Agents

    /// The bundle identifiers of the processes that are about to quit.
    private(set) var stoppingAgents = Set<String>()

    /// Starts an agent, unless its item is hidden again by then.
    private func start(_ agent: PreferenceSwitch.Agent) {
        guard !stoppingAgents.contains(agent.bundleID) else {
            // Nothing would happen, as it's still running.
            Task {
                try? await Task.sleep(for: .milliseconds(50))
                if !hiddenPreferences.contains(where: { $0.agent == agent }) {
                    start(agent)
                }
            }
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: URL(filePath: agent.path), configuration: configuration)
    }

    /// Stops an agent.
    private func stop(_ agent: PreferenceSwitch.Agent) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: agent.bundleID)
        guard !apps.isEmpty, stoppingAgents.insert(agent.bundleID).inserted else {
            return
        }
        Task {
            let deadline = ContinuousClock.now + .seconds(3)
            while ContinuousClock.now < deadline, apps.contains(where: { kill($0.processIdentifier, 0) == 0 }) {
                try? await Task.sleep(for: .milliseconds(50))
            }
            stoppingAgents.remove(agent.bundleID)
        }
        // As long as there is a job for it, the process would be restarted.
        let process = Process()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())/\(agent.bundleID)"]
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in
            apps.forEach { $0.terminate() }
        }
        do {
            try process.run()
        } catch {
            logger.error("Error stopping \(agent.bundleID, privacy: .public): \(error, privacy: .public)")
        }
    }

    // MARK: Storage

    /// The identifiers of the apps that macOS has a switch for.
    var listedApps: Set<String> {
        loadAllowList()?.identifiers ?? []
    }

    /// Stores the journal.
    private func save(_ journal: SwitchJournal) {
        do {
            UserDefaults.standard.set(try JSONEncoder().encode(journal), forKey: Self.journalKey)
        } catch {
            logger.error("Error saving the journal: \(error, privacy: .public)")
        }
    }

    /// Returns the switches of apps.
    private func loadAllowList() -> AllowList? {
        let domain = ProtectedFile.allowList.preferencesDomain as CFString
        // macOS adds entries while this app is running. Writing back an
        // outdated list would remove them.
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let value = CFPreferencesCopyValue(Self.allowListKey, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return (value as? Data).flatMap(AllowList.init)
    }

    /// Changes the switches of apps.
    private func store(_ list: AllowList) {
        do {
            let data = try list.encoded() as CFData
            let domain = ProtectedFile.allowList.preferencesDomain as CFString
            CFPreferencesSetValue(Self.allowListKey, data, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            if !CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) {
                logger.error("Couldn't write the allow list")
            }
        } catch {
            logger.error("Error encoding the allow list: \(error, privacy: .public)")
        }
    }

    /// Returns the value of a preference, or `nil` if it isn't set.
    private static func value(of preference: PreferenceSwitch) -> Int? {
        let domain = preference.domain as CFString
        let host = preference.isCurrentHost ? kCFPreferencesCurrentHost : kCFPreferencesAnyHost
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host)
        return (CFPreferencesCopyValue(preference.key as CFString, domain, kCFPreferencesCurrentUser, host) as? NSNumber)?.intValue
    }

    /// Changes the value of a preference.
    private static func setValue(_ value: Int, for preference: PreferenceSwitch) {
        let domain = preference.domain as CFString
        let host = preference.isCurrentHost ? kCFPreferencesCurrentHost : kCFPreferencesAnyHost
        let object: CFPropertyList? = if value == PreferenceSwitch.missing {
            nil
        } else if preference.isBoolean {
            (value != 0) as CFBoolean
        } else {
            value as CFNumber
        }
        CFPreferencesSetValue(preference.key as CFString, object, domain, kCFPreferencesCurrentUser, host)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host)
    }
}
