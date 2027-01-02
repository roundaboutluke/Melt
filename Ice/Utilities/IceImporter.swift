//
//  IceImporter.swift
//  Ice
//

import Foundation
import OSLog

/// Takes over the settings of Ice, which this app is based on.
enum IceImporter {
    /// The bundle identifier of Ice.
    private static let iceBundleID = "com.jordanbaird.Ice"

    /// The settings that mean the same thing in both apps.
    ///
    /// The section of each item isn't among them. Ice stored it as positions in
    /// the menu bar, and those can't be read while Ice isn't running.
    private static let keys: [Defaults.Key] = [
        .showIceIcon, .iceIcon, .customIceIconIsTemplate, .useIceBar, .iceBarLocation,
        .showOnClick, .showOnHover, .showOnScroll, .autoRehide, .rehideStrategy, .rehideInterval,
        .itemSpacingOffset, .hotkeys, .enableAlwaysHiddenSection, .hideApplicationMenus,
        .enableSecondaryContextMenu, .showOnHoverDelay, .tempShowInterval, .menuBarAppearanceConfigurationV2,
    ]

    /// Copies Ice's settings the first time the app runs. Ice's own settings
    /// are left alone.
    static func importIfNeeded() {
        guard !Defaults.bool(forKey: .hasImportedIceSettings) else {
            return
        }
        Defaults.set(true, forKey: .hasImportedIceSettings)

        guard let settings = UserDefaults.standard.persistentDomain(forName: iceBundleID) else {
            return
        }
        var count = 0
        for key in keys where Defaults.object(forKey: key) == nil {
            if let value = settings[key.rawValue] {
                Defaults.set(value, forKey: key)
                count += 1
            }
        }
        Logger.default.info("Imported \(count, privacy: .public) settings from Ice")
    }
}
