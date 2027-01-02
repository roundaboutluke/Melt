//
//  PreferenceSwitch.swift
//  MeltCore
//

/// A preference that controls one of Apple's menu bar items.
///
/// These are the checkboxes of System Settings › Menu Bar › Menu Bar Controls.
/// macOS applies changes immediately.
public struct PreferenceSwitch: Hashable, Sendable {
    /// A process that only exists to show an item. Its preference has no effect
    /// by itself, so System Settings also starts and stops the process.
    public struct Agent: Hashable, Sendable {
        /// The bundle identifier, which is also the name of its `launchd` job.
        public let bundleID: String

        /// The path of the agent's bundle.
        public let path: String
    }

    /// Stands for a preference that isn't set.
    public static let missing = -1

    /// The domain of the preference.
    public let domain: String

    /// The key of the preference.
    public let key: String

    /// A Boolean value that indicates whether the preference only applies to
    /// this Mac.
    public let isCurrentHost: Bool

    /// A Boolean value that indicates whether the preference is a Boolean value.
    public let isBoolean: Bool

    /// The value that hides the item.
    public let hiddenValue: Int

    /// The process that shows the item, if it has one of its own.
    public private(set) var agent: Agent?

    /// Identifies the preference in a ``SwitchJournal``.
    public var id: String { "\(domain)/\(key)" }

    /// The preferences that don't belong to a ``SystemItem``, by bundle identifier.
    private static let others: [String: PreferenceSwitch] = [
        // Spotlight's item belongs to a service called Campo.
        "com.apple.campo": PreferenceSwitch(
            domain: "com.apple.Spotlight", key: "MenuItemHidden", isCurrentHost: true, isBoolean: true, hiddenValue: 1
        ),
        "com.apple.TextInputMenuAgent": PreferenceSwitch(
            domain: "com.apple.TextInputMenu", key: "visible", isCurrentHost: false, isBoolean: true, hiddenValue: 0
        ),
        "com.apple.weather.menu": controlCenter("Weather", agent: Agent(
            bundleID: "com.apple.weather.menu",
            path: "/System/Applications/Weather.app/Contents/Library/LoginItems/WeatherMenu.app"
        )),
    ]

    /// Returns the preference that Control Center uses for an item.
    private static func controlCenter(_ key: String, agent: Agent? = nil) -> PreferenceSwitch {
        var result = PreferenceSwitch(
            domain: "com.apple.controlcenter", key: key, isCurrentHost: true, isBoolean: false, hiddenValue: 8
        )
        result.agent = agent
        return result
    }

    /// Every preference that can hide an item.
    public static let all: [PreferenceSwitch] =
        SystemItem.allCases.compactMap { PreferenceSwitch(unit: .system($0)) } + others.values

    /// The preference that controls a unit, or `nil` if it isn't controlled by one.
    public init?(unit: HideUnit) {
        switch unit {
        case .system(let item):
            guard let key = item.preferenceKey else {
                return nil
            }
            self = Self.controlCenter(key)
        case .app(let bundleID), .item(let bundleID, _):
            guard let other = Self.others[bundleID] else {
                return nil
            }
            self = other
        }
    }

    /// Creates a preference.
    private init(domain: String, key: String, isCurrentHost: Bool, isBoolean: Bool, hiddenValue: Int) {
        self.domain = domain
        self.key = key
        self.isCurrentHost = isCurrentHost
        self.isBoolean = isBoolean
        self.hiddenValue = hiddenValue
    }
}
