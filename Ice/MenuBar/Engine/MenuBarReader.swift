//
//  MenuBarReader.swift
//  Melt
//

import Cocoa
import MeltCore

/// The contents of the menu bar at a point in time.
struct MenuBarSnapshot: Sendable {
    /// The items, from left to right.
    var items = [MenuBarItem]()

    /// The elements used to interact with the items.
    var elements = [MenuBarItemTag: AXElement]()
}

/// Reads the menu bar using the Accessibility API.
///
/// Two sources are combined, as neither is enough on its own:
///
/// * MenuBarAgent's window contains exactly what is being drawn, including the
///   process that each item belongs to. Hidden items are missing from it.
/// * Each app lists its own items, whether hidden or not. But it doesn't know
///   when an item is hidden, and keeps reporting the last position it had.
enum MenuBarReader {
    static let agentBundleID = "com.apple.MenuBarAgent"

    /// How long to wait for an app. An app that is busy must not hold up the rest.
    private static let timeout: Float = 0.25

    /// The tallest an element can be to count as an item. Apps sometimes list
    /// open popovers alongside their items.
    private static let maximumItemHeight: CGFloat = 60

    /// An app to look for items in.
    struct App: Sendable {
        let pid: pid_t
        let bundleID: String?
        let name: String?
    }

    /// An item that MenuBarAgent is drawing.
    struct DrawnItem: Sendable {
        let pid: pid_t
        let frame: CGRect
        let element: AXElement
    }

    /// Returns the items that macOS is currently drawing on a display.
    nonisolated static func drawnItems(on display: CGDirectDisplayID?) -> [DrawnItem] {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleID).first else {
            return []
        }
        let windows = AXElement(pid: agent.processIdentifier, timeout: 1).windows
        let displayBounds = display.map(CGDisplayBounds)
        // There is one window for each display that has a menu bar.
        let window = windows.first { window in
            guard let displayBounds, let frame = window.frame else {
                return false
            }
            return displayBounds.contains(CGPoint(x: frame.midX, y: frame.minY + 1))
        }
        return (window ?? windows.first)?.children.compactMap { child in
            guard
                let element = child.children.first,
                let pid = element.pid,
                let frame = child.frame,
                frame.width > 0
            else {
                return nil
            }
            return DrawnItem(pid: pid, frame: frame, element: element)
        } ?? []
    }

    /// The position of an item, and the process it belongs to.
    struct DrawnPosition: Hashable, Sendable {
        let pid: pid_t
        let frame: CGRect
    }

    /// Returns the current positions of the items on a display.
    @concurrent
    nonisolated static func drawnPositions(on display: CGDirectDisplayID?) async -> Set<DrawnPosition> {
        Set(drawnItems(on: display).map { DrawnPosition(pid: $0.pid, frame: $0.frame) })
    }

    /// Reads the menu bar.
    @concurrent
    nonisolated static func read(apps: [App], display: CGDirectDisplayID?) async -> MenuBarSnapshot {
        let drawn = Dictionary(grouping: drawnItems(on: display), by: \.pid)

        let results = await withTaskGroup(of: [(MenuBarItem, AXElement)].self) { group in
            for app in apps {
                group.addTask {
                    read(app: app, drawn: drawn[app.pid] ?? [])
                }
            }
            return await group.reduce(into: []) { $0 += $1 }
        }

        var snapshot = MenuBarSnapshot()
        for (item, element) in results.sorted(by: { $0.0.bounds.minX < $1.0.bounds.minX }) {
            snapshot.items.append(item)
            snapshot.elements[item.tag] = element
        }
        return snapshot
    }

    private nonisolated static func read(app: App, drawn: [DrawnItem]) -> [(MenuBarItem, AXElement)] {
        if app.bundleID == agentBundleID {
            return drawn.compactMap { systemItem($0) }
        }
        if app.pid == ProcessInfo.processInfo.processIdentifier {
            return drawn.compactMap { ownItem($0) }
        }

        let elements = AXElement(pid: app.pid, timeout: timeout).extrasMenuBar?.children ?? []
        let candidates = elements
            .compactMap { element in element.frame.map { (element: element, frame: $0) } }
            .filter { $0.frame.height <= maximumItemHeight }
            .sorted { $0.frame.minX < $1.frame.minX }
        let frames = DrawnItems.match(reported: candidates.map(\.frame), drawn: drawn.map(\.frame))
        let namespace = MenuBarItemTag.Namespace.optional(app.bundleID ?? app.name)
        let appName = (app.name ?? app.bundleID ?? "Menu Bar Item")
            .replacing(/Menu(Bar)?(Extra|Item)?$/, with: "") // "PasswordsMenuBarExtra"

        let identifiers = candidates.map(\.element.identifier)

        return candidates.enumerated().map { index, candidate in
            // Labels often contain live information, such as the weather, so
            // they can't be used to recognize the item later on.
            let identifier = identifiers[index]
            let isUnique = identifiers.count { $0 == identifier } == 1
            let title = isUnique ? identifier ?? "Item" : "\(identifier ?? "Item")-\(index)"
            var displayName = appName
            if app.bundleID?.hasPrefix("com.apple.systemuiserver") == true {
                displayName = candidate.element.label ?? appName
            } else if candidates.count > 1 {
                displayName += " (\(candidate.element.label ?? String(index + 1)))"
            }
            let item = MenuBarItem(
                tag: MenuBarItemTag(namespace: namespace, title: title),
                ownerPID: app.pid,
                bounds: frames[index] ?? candidate.frame,
                isOnScreen: frames[index] != nil,
                unit: app.bundleID.map { .app($0) },
                displayName: displayName
            )
            return (item, candidate.element)
        }
    }

    /// Creates an item for one of Apple's items, such as the clock.
    private nonisolated static func systemItem(_ drawn: DrawnItem) -> (MenuBarItem, AXElement)? {
        guard
            let element = drawn.element.children.first ?? Optional(drawn.element),
            let identifier = element.identifier
        else {
            return nil // For example, the arrow that shows items that don't fit.
        }
        let known = SystemItem(accessibilityIdentifier: identifier)
        let item = MenuBarItem(
            tag: MenuBarItemTag(namespace: .menuBarAgent, title: identifier),
            ownerPID: drawn.pid,
            bounds: drawn.frame,
            isOnScreen: true,
            unit: known.map { .system($0) },
            displayName: known?.displayName ?? element.label ?? identifier
        )
        return (item, element)
    }

    /// Creates an item for one of this app's own items.
    private nonisolated static func ownItem(_ drawn: DrawnItem) -> (MenuBarItem, AXElement)? {
        guard let identifier = drawn.element.identifier else {
            return nil
        }
        let isIcon = identifier == ControlItem.Identifier.visible.rawValue
        let item = MenuBarItem(
            tag: MenuBarItemTag(namespace: .ice, title: identifier),
            ownerPID: drawn.pid,
            bounds: drawn.frame,
            isOnScreen: true,
            unit: nil,
            displayName: isIcon ? Constants.displayName : "Spacer"
        )
        return (item, drawn.element)
    }

    /// Creates a stand-in for one of Apple's items while it is hidden.
    ///
    /// Apple's items have no app that could list them, so they are unknown to
    /// the system for as long as they're hidden.
    nonisolated static func hiddenSystemItem(_ item: SystemItem) -> MenuBarItem {
        MenuBarItem(
            tag: MenuBarItemTag(namespace: .menuBarAgent, title: item.accessibilityIdentifier),
            ownerPID: 0,
            bounds: CGRect(x: 0, y: 0, width: 30, height: 24),
            isOnScreen: false,
            unit: .system(item),
            displayName: item.displayName
        )
    }
}
