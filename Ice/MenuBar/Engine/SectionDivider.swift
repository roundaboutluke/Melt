//
//  SectionDivider.swift
//  Melt
//

import Cocoa
import MeltCore

/// Hides every item to the left of it.
///
/// A divider consists of blank items that don't fit in the menu bar. See
/// ``DividerMetrics`` for why that hides the items next to them. This only
/// takes public API, works for each item separately, and has no side effects
/// on the parts of the menu bar that belong to macOS.
@MainActor
final class SectionDivider {
    enum State {
        /// The divider isn't in the menu bar.
        case inactive
        /// The divider is in the menu bar, but doesn't hide anything. Used to
        /// find out where it is.
        case marker
        /// The divider hides the items to the left of it.
        case active
    }

    /// The prefix of the accessibility identifiers of all dividers.
    nonisolated static let identifierPrefix = "Melt.Divider."

    let name: String

    private(set) var state = State.inactive

    /// The position of the divider, in the unit that macOS uses to sort items.
    ///
    /// It increases from right to left, but doesn't correspond to anything on
    /// the screen exactly, so it can only be found by trying. It is `nil`
    /// until that has been done.
    private(set) var position: CGFloat? {
        didSet {
            UserDefaults.standard.set(position, forKey: positionKey)
        }
    }

    private var statusItems = [NSStatusItem]()
    private var metrics = DividerMetrics(displayWidths: [])

    private var positionKey: String { Self.positionKey(for: name) }

    /// The accessibility identifier of the item used as a marker.
    var markerIdentifier: String { identifier(at: 0) }

    init(name: String) {
        self.name = name
        self.position = UserDefaults.standard.object(forKey: positionKey) as? CGFloat
    }

    private static func positionKey(for name: String) -> String {
        "DividerPosition \(name)"
    }

    /// The position directly to the right of the divider with the given name.
    static func position(after name: String) -> CGFloat? {
        let position = UserDefaults.standard.object(forKey: positionKey(for: name)) as? CGFloat
        return position.map { max(0, $0 - 0.001) }
    }

    private func identifier(at index: Int) -> String {
        "\(Self.identifierPrefix)\(name).\(index)"
    }

    /// Changes the state of the divider.
    ///
    /// - Returns: Whether the menu bar was changed.
    @discardableResult
    func setState(_ newState: State) -> Bool {
        let newMetrics = DividerMetrics(displayWidths: NSScreen.screens.map(\.frame.width))
        guard newState != state || (newState == .active && newMetrics != metrics) else {
            return false
        }
        if newState == .active, position == nil {
            return false
        }
        // Items only move to their preferred position when they're added.
        for item in statusItems where item.isVisible {
            item.isVisible = false
        }
        state = newState
        metrics = newMetrics

        switch newState {
        case .inactive:
            break
        case .marker:
            show(count: 1, length: 0)
        case .active:
            show(count: metrics.count, length: metrics.length)
        }
        return true
    }

    /// Places the marker at a position.
    func showMarker(at position: CGFloat) {
        setState(.inactive)
        self.position = position
        setState(.marker)
    }

    /// Forgets the position, so that the divider can't be used until it has
    /// been placed again.
    func invalidatePosition() {
        setState(.inactive)
        position = nil
    }

    private func show(count: Int, length: CGFloat) {
        for index in 0..<count {
            let name = identifier(at: index)
            let item = index < statusItems.count ? statusItems[index] : makeStatusItem(named: name)
            // macOS forgets the position of an item when it's removed.
            ControlItemDefaults[.preferredPosition, name] = (position ?? 0) + CGFloat(index) / 1000
            item.length = length
            item.isVisible = true
        }
    }

    private func makeStatusItem(named name: String) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: 0)
        item.autosaveName = name
        // An item that is added before it has its final length doesn't hide
        // anything if the menu bar is already full.
        item.isVisible = false
        item.button?.isEnabled = false
        item.button?.setAccessibilityIdentifier(name)
        item.button?.setAccessibilityLabel("Hidden items")
        statusItems.append(item)
        return item
    }
}
