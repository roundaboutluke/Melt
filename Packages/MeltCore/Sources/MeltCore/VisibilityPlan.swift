//
//  VisibilityPlan.swift
//  MeltCore
//

import Foundation

/// What the menu bar should show right now, as far as it can't be achieved by
/// turning items off. This is only used for the clock and Control Center.
///
/// macOS takes an *allow* list, while people think in terms of what to *hide*.
/// This type is the translation between the two.
public struct VisibilityPlan: Hashable, Sendable {
    /// The apps whose items may be drawn.
    public let allowedBundleIDs: Set<String>

    /// The Apple items that may be drawn.
    public let allowedSystemItems: Set<SystemItem>

    /// The units that this plan hides.
    public let concealed: Set<HideUnit>

    /// The state a plan is derived from.
    public struct Input: Sendable {
        public var layout: SectionLayout
        public var revealedSections: Set<HiddenSection>
        /// Units that are shown regardless of their section, such as an item
        /// the user just opened from search, or one shown by a trigger.
        public var exemptUnits: Set<HideUnit>
        public var runningBundleIDs: Set<String>
        /// The bundle identifier of this app, which must always be allowed.
        /// Its icon is the way back.
        public var ownBundleID: String

        public init(
            layout: SectionLayout,
            revealedSections: Set<HiddenSection> = [],
            exemptUnits: Set<HideUnit> = [],
            runningBundleIDs: Set<String>,
            ownBundleID: String
        ) {
            self.layout = layout
            self.revealedSections = revealedSections
            self.exemptUnits = exemptUnits
            self.runningBundleIDs = runningBundleIDs
            self.ownBundleID = ownBundleID
        }
    }

    /// Creates a plan, or returns `nil` if nothing needs to be hidden.
    ///
    /// Returning `nil` matters: while any restriction is active, macOS also
    /// hides a few of its own items that can't be allowed individually.
    public init?(_ input: Input) {
        var concealed = Set<HideUnit>()
        for section in HiddenSection.allCases where !input.revealedSections.contains(section) {
            concealed.formUnion(input.layout.units(in: section))
        }
        concealed.subtract(input.exemptUnits)
        concealed = concealed.filter { unit in
            switch unit {
            case .app(let bundleID):
                // Hiding an app that isn't running achieves nothing, and would
                // needlessly activate the restriction.
                bundleID != input.ownBundleID &&
                !SystemItem.hostBundleIDs.contains(bundleID) &&
                input.runningBundleIDs.contains(bundleID)
            case .item:
                false // This only works for whole apps.
            case .system:
                true
            }
        }
        guard !concealed.isEmpty else {
            return nil
        }

        self.concealed = concealed
        self.allowedSystemItems = Set(SystemItem.allCases.filter(\.isRestrictable)).filter { !concealed.contains(.system($0)) }
        self.allowedBundleIDs = input.runningBundleIDs
            .union(SystemItem.hostBundleIDs)
            .union([input.ownBundleID])
            .filter { !concealed.contains(.app($0)) }
    }

    /// Returns a Boolean value that indicates whether replacing `current` with
    /// this plan would change what is drawn.
    ///
    /// Replacing a plan makes the whole menu bar lay itself out again, so it is
    /// skipped when the only difference is that an allowed app has quit.
    public func requiresUpdate(from current: VisibilityPlan?) -> Bool {
        guard let current else {
            return true
        }
        return concealed != current.concealed ||
        allowedSystemItems != current.allowedSystemItems ||
        !allowedBundleIDs.isSubset(of: current.allowedBundleIDs)
    }
}
