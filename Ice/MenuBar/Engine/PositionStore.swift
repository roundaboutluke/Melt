//
//  PositionStore.swift
//  Ice
//

import Cocoa
import MeltCore

/// Reads and changes the positions that macOS remembers for menu bar items.
@MainActor
enum PositionStore {
    /// The key that macOS stores the positions with.
    private static let key = "TrailingItemPreferredPositions" as CFString

    /// The domain that macOS stores the positions in.
    private static var domain: CFString {
        ProtectedFile.positions.preferencesDomain as CFString
    }

    /// Returns the current positions.
    static func load() -> ItemPositions {
        ItemPositions(loadValues().compactMapValues { ($0 as? NSNumber)?.doubleValue })
    }

    /// Changes some of the positions. macOS applies them to items that appear
    /// afterwards.
    static func set(_ positions: [String: Double]) {
        let values = loadValues().merging(positions) { $1 }
        CFPreferencesSetValue(key, values as CFDictionary, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    /// Returns everything that is stored in place of the positions.
    private static func loadValues() -> [String: Any] {
        // Make sure to include what macOS wrote in the meantime.
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let value = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return value as? [String: Any] ?? [:]
    }
}

extension ItemPositions {
    /// The apps that have a position.
    var bundleIDs: Set<String> {
        Set(values.keys.compactMap(Self.bundleID))
    }

    /// The positions without those of apps that aren't running. macOS never
    /// forgets a position, even if the app was deleted.
    @MainActor
    var ofRunningApps: ItemPositions {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            // These are started to show their item.
            .union(PreferenceSwitch.all.compactMap(\.agent?.bundleID))
        return ItemPositions(values.filter { key, _ in
            Self.bundleID(of: key).map(running.contains) ?? true
        })
    }

    /// Returns the bundle identifier of the app that a key belongs to.
    private static func bundleID(of key: String) -> String? {
        let prefix = "status:"
        return key.hasPrefix(prefix) ? key.dropFirst(prefix.count).components(separatedBy: "::").first : nil
    }
}
