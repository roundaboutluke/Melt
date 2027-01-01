//
//  Triggers.swift
//  MeltCore
//

import Foundation

/// A rule that changes the menu bar for as long as a condition holds.
public struct Trigger: Hashable, Codable, Identifiable, Sendable {
    public enum Condition: Hashable, Codable, Sendable {
        case appRunning(bundleID: String)
        case appFrontmost(bundleID: String)
        case onBattery
        case batteryBelow(percent: Int)
        case externalDisplayConnected
        /// Times are minutes after midnight. A range that ends before it
        /// starts spans midnight.
        case timeOfDay(start: Int, end: Int)
    }

    public enum Action: Hashable, Codable, Sendable {
        case showItems([HideUnit])
        case useProfile(UUID)
    }

    public var id: UUID
    public var isEnabled: Bool
    public var condition: Condition
    public var action: Action

    public init(id: UUID = UUID(), isEnabled: Bool = true, condition: Condition, action: Action) {
        self.id = id
        self.isEnabled = isEnabled
        self.condition = condition
        self.action = action
    }
}

/// The state of the Mac that conditions are checked against.
public struct TriggerEnvironment: Hashable, Sendable {
    public var runningBundleIDs: Set<String>
    public var frontmostBundleID: String?
    /// `nil` on Macs without a battery.
    public var batteryPercent: Int?
    public var isOnBattery: Bool
    public var hasExternalDisplay: Bool
    public var minuteOfDay: Int

    public init(
        runningBundleIDs: Set<String> = [],
        frontmostBundleID: String? = nil,
        batteryPercent: Int? = nil,
        isOnBattery: Bool = false,
        hasExternalDisplay: Bool = false,
        minuteOfDay: Int = 0
    ) {
        self.runningBundleIDs = runningBundleIDs
        self.frontmostBundleID = frontmostBundleID
        self.batteryPercent = batteryPercent
        self.isOnBattery = isOnBattery
        self.hasExternalDisplay = hasExternalDisplay
        self.minuteOfDay = minuteOfDay
    }

    public func satisfies(_ condition: Trigger.Condition) -> Bool {
        switch condition {
        case .appRunning(let bundleID):
            runningBundleIDs.contains(bundleID)
        case .appFrontmost(let bundleID):
            frontmostBundleID == bundleID
        case .onBattery:
            isOnBattery
        case .batteryBelow(let percent):
            batteryPercent.map { $0 < percent } ?? false
        case .externalDisplayConnected:
            hasExternalDisplay
        case .timeOfDay(let start, let end):
            if start <= end {
                minuteOfDay >= start && minuteOfDay < end
            } else {
                minuteOfDay >= start || minuteOfDay < end
            }
        }
    }
}

/// The combined effect of every trigger whose condition currently holds.
///
/// This is recomputed from scratch on each change instead of tracking which
/// triggers have fired, so there is nothing to undo when a condition ends.
public struct TriggerOutcome: Hashable, Sendable {
    public var shownUnits: Set<HideUnit> = []
    /// If several triggers choose a profile, the first in the list wins.
    public var profileID: UUID?

    public init(shownUnits: Set<HideUnit> = [], profileID: UUID? = nil) {
        self.shownUnits = shownUnits
        self.profileID = profileID
    }

    public init(triggers: [Trigger], environment: TriggerEnvironment) {
        for trigger in triggers where trigger.isEnabled && environment.satisfies(trigger.condition) {
            switch trigger.action {
            case .showItems(let units):
                shownUnits.formUnion(units)
            case .useProfile(let id):
                profileID = profileID ?? id
            }
        }
    }
}
