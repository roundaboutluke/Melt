//
//  Triggers.swift
//  MeltCore
//

import Foundation

/// A rule that changes the menu bar for as long as a condition holds.
public struct Trigger: Hashable, Codable, Identifiable, Sendable {
    /// Something that has to be the case for the trigger to have an effect.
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

    /// The effect of the trigger.
    public enum Action: Hashable, Codable, Sendable {
        case showItems([HideUnit])
        case useProfile(UUID)
    }

    /// The trigger's identifier.
    public var id: UUID

    /// A Boolean value that indicates whether the trigger is enabled.
    public var isEnabled: Bool

    /// The condition that is checked.
    public var condition: Condition

    /// What happens while the condition is met.
    public var action: Action

    /// Creates a trigger.
    public init(id: UUID = UUID(), isEnabled: Bool = true, condition: Condition, action: Action) {
        self.id = id
        self.isEnabled = isEnabled
        self.condition = condition
        self.action = action
    }
}

/// The state of the Mac that conditions are checked against.
public struct TriggerEnvironment: Hashable, Sendable {
    /// The bundle identifiers of the running apps.
    public var runningBundleIDs: Set<String>

    /// The bundle identifier of the frontmost app.
    public var frontmostBundleID: String?

    /// The charge of the battery, or `nil` if the Mac doesn't have one.
    public var batteryPercent: Int?

    /// A Boolean value that indicates whether the Mac is running on battery power.
    public var isOnBattery: Bool

    /// A Boolean value that indicates whether an external display is connected.
    public var hasExternalDisplay: Bool

    /// The current time, in minutes after midnight.
    public var minuteOfDay: Int

    /// Creates a state.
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

    /// Returns a Boolean value that indicates whether a condition is met.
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

/// The combined effect of every trigger whose condition is met.
public struct TriggerOutcome: Hashable, Sendable {
    /// The units to show regardless of their section.
    public var shownUnits: Set<HideUnit> = []

    /// The profile to use instead of the selected one.
    ///
    /// If several triggers choose a profile, the first in the list wins.
    public var profileID: UUID?

    /// Creates an outcome with the given effects.
    public init(shownUnits: Set<HideUnit> = [], profileID: UUID? = nil) {
        self.shownUnits = shownUnits
        self.profileID = profileID
    }

    /// Creates the outcome of the given triggers.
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
