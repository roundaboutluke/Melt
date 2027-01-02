//
//  MenuBarItem.swift
//  Ice
//

import Cocoa
import MeltCore

/// A representation of an item in the menu bar.
struct MenuBarItem: Hashable, CustomStringConvertible {
    /// The tag associated with this item.
    let tag: MenuBarItemTag

    /// The identifier of the process that created the item.
    let ownerPID: pid_t

    /// The item's bounds, specified in screen coordinates.
    ///
    /// If ``isOnScreen`` is `false`, this is the last position the item had,
    /// and only its size is meaningful.
    let bounds: CGRect

    /// A Boolean value that indicates whether macOS is drawing the item.
    var isOnScreen: Bool

    /// What identifies this item in a layout, or `nil` if it always stays
    /// visible.
    let unit: HideUnit?

    /// A name associated with the item, suited for display.
    let displayName: String

    /// A Boolean value that indicates whether this item can be moved.
    var isMovable: Bool {
        switch unit {
        case .system(let item): !item.isPinned
        case .app, .item: true
        case nil: tag.namespace == .ice
        }
    }

    /// A Boolean value that indicates whether this item is the privacy warning
    /// about System & App Protection Override.
    var isPrivacyIndicator: Bool {
        sourceApplication?.bundleIdentifier.map(HideUnit.app) == .privacyIndicator
    }

    /// A Boolean value that indicates whether this item can be hidden.
    var canBeHidden: Bool {
        unit != nil
    }

    /// The application that created the item.
    var sourceApplication: NSRunningApplication? {
        NSRunningApplication(processIdentifier: ownerPID)
    }

    /// An image that represents the item when there is no picture of it.
    @MainActor
    var fallbackImage: NSImage {
        if case .system(let item) = unit {
            let image = NSImage(systemSymbolName: item.symbolName, accessibilityDescription: displayName)
            return image?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium)) ?? NSImage()
        }
        guard let icon = sourceApplication?.icon?.copy() as? NSImage else {
            return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: displayName) ?? NSImage()
        }
        icon.size = CGSize(width: 18, height: 18)
        return icon
    }

    var description: String {
        "\(displayName) (\(tag))"
    }
}
