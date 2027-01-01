//
//  PositionStore.swift
//  Melt
//

import Foundation
import MeltCore

/// Reads and changes the positions that macOS remembers for menu bar items.
@MainActor
enum PositionStore {
    private static let key = "TrailingItemPreferredPositions" as CFString
    private static var domain: CFString { ProtectedFile.positions.preferencesDomain as CFString }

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

    private static func loadValues() -> [String: Any] {
        // Make sure to include what macOS wrote in the meantime.
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let value = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return value as? [String: Any] ?? [:]
    }
}
