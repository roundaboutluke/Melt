//
//  IceBarDisplays.swift
//  Ice
//

import SwiftUI

/// Displays where the Ice Bar can be used.
enum IceBarDisplays: Int, CaseIterable, Identifiable {
    /// The Ice Bar will be used on every display.
    case all = 0

    /// The Ice Bar will only be used on the built-in display.
    case builtIn = 1

    /// The Ice Bar will only be used on displays up to a given width.
    case narrow = 2

    var id: Int { rawValue }

    /// Localized string key representation.
    var localized: LocalizedStringKey {
        switch self {
        case .all: "All displays"
        case .builtIn: "Built-in display"
        case .narrow: "Small displays"
        }
    }
}
