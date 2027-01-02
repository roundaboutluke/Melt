//
//  ItemDivider.swift
//  Ice
//

import Cocoa
import MeltCore

/// Hides every item to the left of it.
///
/// macOS can only turn off all items of an app at once. To hide just some of
/// them, they are put at the left end of the menu bar, next to a divider that
/// doesn't fit in the menu bar. See ``DividerMetrics``.
@MainActor
final class ItemDivider {
    /// The prefix of the accessibility identifiers of the divider's items.
    nonisolated static let identifierPrefix = ItemPositions.dividerPrefix

    /// The position of the divider, or `nil` if it isn't in the menu bar.
    private(set) var position: Double?

    /// The blank items that the divider consists of.
    private var statusItems = [NSStatusItem]()

    /// The size of the blank items.
    private var metrics = DividerMetrics(displayWidths: [])

    /// Shows the divider at a position, or removes it from the menu bar.
    ///
    /// - Returns: Whether the menu bar was changed.
    @discardableResult
    func setPosition(_ newPosition: Double?) -> Bool {
        let newMetrics = DividerMetrics(displayWidths: NSScreen.screens.map(\.frame.width))
        guard newPosition != position || (newPosition != nil && newMetrics != metrics) else {
            return false
        }
        // Items only move to their preferred position when they're added.
        for item in statusItems where item.isVisible {
            item.isVisible = false
        }
        position = newPosition
        metrics = newMetrics
        guard let newPosition else {
            return true
        }
        for index in 0..<metrics.count {
            let item = index < statusItems.count ? statusItems[index] : makeStatusItem(at: index)
            // macOS forgets the position of an item when it's removed.
            ControlItemDefaults[.preferredPosition, identifier(at: index)] = CGFloat(newPosition) + CGFloat(index) / 1000
            item.length = metrics.length
            item.isVisible = true
        }
        return true
    }

    /// Returns the identifier of the blank item at an index.
    private func identifier(at index: Int) -> String {
        "\(Self.identifierPrefix)\(index)"
    }

    /// Creates the blank item at an index.
    private func makeStatusItem(at index: Int) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: 0)
        item.autosaveName = identifier(at: index)
        // An item that is added before it has its final length doesn't hide
        // anything if the menu bar is already full.
        item.isVisible = false
        item.button?.isEnabled = false
        item.button?.setAccessibilityIdentifier(identifier(at: index))
        item.button?.setAccessibilityLabel("Hidden items")
        statusItems.append(item)
        return item
    }
}
