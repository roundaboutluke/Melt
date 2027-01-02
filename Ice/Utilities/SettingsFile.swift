//
//  SettingsFile.swift
//  Ice
//

import Foundation

/// A type that exports the app's settings to a file, and imports them again.
enum SettingsFile {
    /// An error that can occur when importing settings.
    enum ImportError: LocalizedError {
        case invalidFile

        var errorDescription: String? {
            switch self {
            case .invalidFile: "This file doesn't contain any settings."
            }
        }

        var recoverySuggestion: String? {
            switch self {
            case .invalidFile: "Choose a file that was exported from Melt."
            }
        }
    }

    /// The keys of the settings to include in the file.
    private static var keys: [Defaults.Key] {
        // These describe the state of this Mac.
        Defaults.Key.allCases.filter { $0 != .hasImportedIceSettings && $0 != .knownApps }
    }

    /// Exports the current settings to the given URL.
    static func exportSettings(to url: URL) throws {
        var settings = [String: Any]()
        for key in keys {
            settings[key.rawValue] = Defaults.object(forKey: key)
        }
        let data = try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
        try data.write(to: url, options: .atomic)
    }

    /// Replaces the current settings with the ones at the given URL.
    ///
    /// The app must be relaunched for the new settings to take effect.
    static func importSettings(from url: URL) throws {
        let data = try Data(contentsOf: url)
        guard
            let settings = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            keys.contains(where: { settings[$0.rawValue] != nil })
        else {
            throw ImportError.invalidFile
        }
        for key in keys {
            Defaults.set(settings[key.rawValue], forKey: key)
        }
    }
}
