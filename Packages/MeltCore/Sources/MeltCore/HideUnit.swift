//
//  HideUnit.swift
//  MeltCore
//

import Foundation

/// Something that can be assigned to a section.
public enum HideUnit: Hashable, Sendable {
    /// Every menu bar item published by the app with this bundle identifier.
    case app(String)
    /// One of several items published by the same app.
    case item(bundleID: String, title: String)
    /// One of Apple's individually controllable items.
    case system(SystemItem)

    /// The unit for all items of the app that this item belongs to.
    public var appUnit: HideUnit? {
        switch self {
        case .app: self
        case .item(let bundleID, _): .app(bundleID)
        case .system: nil
        }
    }

    /// A Boolean value that indicates whether macOS doesn't allow the item to
    /// be moved, which means that it can't be hidden by a divider.
    public var isPinned: Bool {
        if case .system(let item) = self { item.isPinned } else { false }
    }
}

// MARK: - SystemItem

/// Apple's individually controllable menu bar items.
///
/// Raw values match the private `MBSystemItemIdentifier` enumeration.
public enum SystemItem: Int, CaseIterable, Codable, Sendable {
    case battery = 0
    case bluetooth = 1
    case clock = 2
    case displays = 3
    case keyboard = 4
    case sound = 5
    case wifi = 6
    case screenMirroring = 7
    case controlCenter = 8

    /// The prefix shared by the accessibility identifiers of Apple's items.
    public static let identifierPrefix = "com.apple.menuextra."

    /// The system processes that host Apple's items. They must never be hidden
    /// as apps, as that would take every item they host with them.
    public static let hostBundleIDs: Set<String> = [
        "com.apple.MenuBarAgent",
        "com.apple.controlcenter",
    ]

    /// The accessibility identifier of the item.
    public var accessibilityIdentifier: String {
        let suffix = switch self {
        case .battery: "battery"
        case .bluetooth: "bluetooth"
        case .clock: "clock"
        case .displays: "displays"
        case .keyboard: "keyboard"
        case .sound: "volume"
        case .wifi: "wifi"
        case .screenMirroring: "screenmirroring"
        case .controlCenter: "controlcenter"
        }
        return Self.identifierPrefix + suffix
    }

    public var displayName: String {
        switch self {
        case .battery: "Battery"
        case .bluetooth: "Bluetooth"
        case .clock: "Clock"
        case .displays: "Displays"
        case .keyboard: "Keyboard Brightness"
        case .sound: "Sound"
        case .wifi: "Wi-Fi"
        case .screenMirroring: "Screen Mirroring"
        case .controlCenter: "Control Center"
        }
    }

    /// An SF Symbol that stands in for the item when no image is available.
    public var symbolName: String {
        switch self {
        case .battery: "battery.100percent"
        case .bluetooth: "antenna.radiowaves.left.and.right"
        case .clock: "clock"
        case .displays: "display"
        case .keyboard: "keyboard"
        case .sound: "speaker.wave.2.fill"
        case .wifi: "wifi"
        case .screenMirroring: "rectangle.on.rectangle"
        case .controlCenter: "switch.2"
        }
    }

    /// A Boolean value that indicates whether macOS pins the item to the
    /// trailing end of the menu bar.
    public var isPinned: Bool {
        self == .clock || self == .controlCenter
    }

    public init?(accessibilityIdentifier: String) {
        let match = Self.allCases.first {
            $0.accessibilityIdentifier.caseInsensitiveCompare(accessibilityIdentifier) == .orderedSame
        }
        guard let match else {
            return nil
        }
        self = match
    }
}

// MARK: - HideUnit: Codable

/// Encoded as a readable string, such as `app:com.example.App` or `system:battery`,
/// so that exported profiles can be read and edited by hand.
extension HideUnit: Codable, CustomStringConvertible {
    public var description: String {
        switch self {
        case .app(let bundleID): "app:\(bundleID)"
        case .item(let bundleID, let title): "item:\(bundleID):\(title)"
        case .system(let item): "system:\(item)"
        }
    }

    public init?(_ string: String) {
        let parts = string.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[1].isEmpty else {
            return nil
        }
        switch parts[0] {
        case "app":
            self = .app(parts[1])
        case "item":
            let parts = parts[1].split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else {
                return nil
            }
            self = .item(bundleID: parts[0], title: parts[1])
        case "system":
            guard let item = SystemItem.allCases.first(where: { "\($0)" == parts[1] }) else {
                return nil
            }
            self = .system(item)
        default:
            return nil
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let unit = HideUnit(string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid unit '\(string)'")
        }
        self = unit
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
