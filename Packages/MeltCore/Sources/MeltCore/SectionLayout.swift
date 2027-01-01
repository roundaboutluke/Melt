//
//  SectionLayout.swift
//  MeltCore
//

import Foundation

/// A section of the menu bar that can be hidden.
public enum HiddenSection: String, CaseIterable, Codable, Sendable {
    case hidden
    case alwaysHidden
}

/// Which units belong to which hidden section, in display order.
///
/// Units that aren't listed are visible. That makes "visible" the safe default:
/// a newly installed app can never vanish without the user having asked for it.
public struct SectionLayout: Hashable, Codable, Sendable {
    public private(set) var hidden: [HideUnit]
    public private(set) var alwaysHidden: [HideUnit]

    public init(hidden: [HideUnit] = [], alwaysHidden: [HideUnit] = []) {
        self.hidden = []
        self.alwaysHidden = []
        for unit in hidden {
            move(unit, to: .hidden)
        }
        for unit in alwaysHidden where section(of: unit) == nil {
            move(unit, to: .alwaysHidden)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Go through the designated initializer, so hand-edited files with
        // duplicates can't produce a unit that is in two sections at once.
        self.init(
            hidden: try container.decodeIfPresent([HideUnit].self, forKey: .hidden) ?? [],
            alwaysHidden: try container.decodeIfPresent([HideUnit].self, forKey: .alwaysHidden) ?? []
        )
    }

    /// The units in the given section.
    public func units(in section: HiddenSection) -> [HideUnit] {
        switch section {
        case .hidden: hidden
        case .alwaysHidden: alwaysHidden
        }
    }

    /// The hidden section that contains the unit, or `nil` if it is visible.
    public func section(of unit: HideUnit) -> HiddenSection? {
        HiddenSection.allCases.first { units(in: $0).contains(unit) }
    }

    /// Moves a unit to a section.
    ///
    /// - Parameters:
    ///   - unit: The unit to move.
    ///   - section: The destination, or `nil` to make the unit visible.
    ///   - successor: The unit to insert before. If it is `nil`, or isn't in
    ///     the destination section, the unit is placed at the end.
    public mutating func move(_ unit: HideUnit, to section: HiddenSection?, before successor: HideUnit? = nil) {
        if let successor, successor == unit {
            return
        }
        hidden.removeAll { $0 == unit }
        alwaysHidden.removeAll { $0 == unit }

        func insert(into units: inout [HideUnit]) {
            let index = successor.flatMap { units.firstIndex(of: $0) } ?? units.endIndex
            units.insert(unit, at: index)
        }
        switch section {
        case .hidden: insert(into: &hidden)
        case .alwaysHidden: insert(into: &alwaysHidden)
        case nil: break
        }
    }
}
