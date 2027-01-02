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
/// Units that aren't listed are visible.
public struct SectionLayout: Hashable, Codable, Sendable {
    /// The units in the hidden section.
    public private(set) var hidden: [HideUnit]

    /// The units in the always-hidden section.
    public private(set) var alwaysHidden: [HideUnit]

    /// Creates a layout with the given sections.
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

    /// The hidden section that an item belongs to, either by itself or because
    /// all items of its app do.
    public func section(ofItem unit: HideUnit) -> HiddenSection? {
        section(of: unit) ?? unit.appUnit.flatMap(section(of:))
    }

    /// Returns the units that should be hidden right now.
    ///
    /// - Parameters:
    ///   - sections: The sections that are being shown.
    ///   - shown: Units to show regardless of their section.
    public func concealedUnits(revealing sections: Set<HiddenSection>, showing shown: Set<HideUnit> = []) -> Set<HideUnit> {
        let units = HiddenSection.allCases.filter { !sections.contains($0) }.flatMap(units(in:))
        return Set(units).filter { unit in
            // An app can't be hidden while one of its items has to be visible.
            !shown.contains { $0 == unit || $0 == unit.appUnit || $0.appUnit == unit }
        }
    }

    /// Returns a layout that only contains the units that satisfy a condition.
    public func filter(_ isIncluded: (HideUnit) -> Bool) -> SectionLayout {
        SectionLayout(hidden: hidden.filter(isIncluded), alwaysHidden: alwaysHidden.filter(isIncluded))
    }

    /// Replaces the entry for a whole app with entries for its items, so that
    /// they can be assigned to different sections.
    public mutating func split(app bundleID: String, into items: [HideUnit]) {
        let app = HideUnit.app(bundleID)
        func replace(in units: inout [HideUnit]) {
            guard let index = units.firstIndex(of: app) else {
                return
            }
            let new = items.filter { section(of: $0) == nil }
            units.replaceSubrange(index...index, with: new)
        }
        var (hidden, alwaysHidden) = (hidden, alwaysHidden)
        replace(in: &hidden)
        replace(in: &alwaysHidden)
        (self.hidden, self.alwaysHidden) = (hidden, alwaysHidden)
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
