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

    /// The items that macOS put behind its arrow, as they don't fit.
    var overflowingTags = Set<MenuBarItemTag>()

    /// The frame of that arrow. Clicking it shows them to the left of the
    /// others, in place of the menus of the frontmost app.
    var arrowFrame: CGRect?

    /// Where macOS draws anything, including its own indicators and the items
    /// of apps that didn't respond.
    var drawnFrames = [CGRect]()

    /// Whether every app with an item in the menu bar has responded. Apps don't
    /// while they're busy, such as with an open menu.
    var isComplete = true
}

/// Reads the menu bar using the Accessibility API.
///
/// Two sources are combined, as neither is enough on its own:
///
/// * MenuBarAgent's window contains what is being drawn, including the process
///   that each item belongs to. Hidden items are missing from it. Those that
///   don't fit are on top of each other, behind an arrow.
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
        /// Whether the item is behind the arrow, rather than visible.
        let isOverflowing: Bool
    }

    /// Returns the items that macOS is currently drawing on a display, and the
    /// arrow that it adds if there are too many.
    nonisolated static func drawnItems(on display: CGDirectDisplayID?) -> (items: [DrawnItem], arrowFrame: CGRect?) {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleID).first else {
            return ([], nil)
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
        let children = ((window ?? windows.first)?.children ?? []).map { ($0, $0.children.first) }
        // The arrow is the only child that doesn't contain an item.
        let arrow = children.first { $0.1 == nil && $0.0.role == kAXButtonRole }?.0.frame
        let items: [DrawnItem] = children.compactMap { child, element in
            guard let element, let pid = element.pid, let frame = child.frame, frame.width > 0 else {
                return nil
            }
            let isOverflowing = arrow.map { frame.minX < $0.maxX - 1 && frame.maxX > $0.minX + 1 } ?? false
            return DrawnItem(pid: pid, frame: frame, element: element, isOverflowing: isOverflowing)
        }
        return (items, arrow)
    }

    /// Returns whether macOS draws something at a point, which may also be one
    /// of its own indicators. If it can't be determined, this returns `true`.
    @concurrent
    nonisolated static func isDrawn(at point: CGPoint, on display: CGDirectDisplayID?) async -> Bool {
        let items = drawnItems(on: display).items
        return items.isEmpty || items.contains { $0.frame.contains(point) }
    }

    /// The position of an item, and the process it belongs to.
    struct DrawnPosition: Hashable, Sendable {
        let pid: pid_t
        let frame: CGRect
    }

    /// Returns the current positions of the items on a display.
    @concurrent
    nonisolated static func drawnPositions(on display: CGDirectDisplayID?) async -> Set<DrawnPosition> {
        Set(drawnItems(on: display).items.map { DrawnPosition(pid: $0.pid, frame: $0.frame) })
    }

    /// Reads the menu bar.
    @concurrent
    nonisolated static func read(apps: [App], display: CGDirectDisplayID?) async -> MenuBarSnapshot {
        let (drawnItems, arrowFrame) = drawnItems(on: display)
        let drawn = Dictionary(grouping: drawnItems, by: \.pid)

        let results = await withTaskGroup(of: [(MenuBarItem, AXElement, Bool)].self) { group in
            for app in apps {
                group.addTask {
                    read(app: app, drawn: drawn[app.pid] ?? [])
                }
            }
            return await group.reduce(into: []) { $0 += $1 }
        }

        var snapshot = MenuBarSnapshot(arrowFrame: arrowFrame, drawnFrames: drawnItems.map(\.frame))
        let appPIDs = Set(apps.lazy.filter { $0.bundleID != agentBundleID }.map(\.pid))
            .subtracting([ProcessInfo.processInfo.processIdentifier])
        snapshot.isComplete = drawnItems.allSatisfy { drawn in
            !appPIDs.contains(drawn.pid) || results.contains { $0.0.ownerPID == drawn.pid && $0.0.bounds == drawn.frame }
        }
        for (item, element, isOverflowing) in results.sorted(by: { $0.0.bounds.minX < $1.0.bounds.minX }) {
            snapshot.items.append(item)
            snapshot.elements[item.tag] = element
            if isOverflowing {
                snapshot.overflowingTags.insert(item.tag)
            }
        }
        return snapshot
    }

    private nonisolated static func read(app: App, drawn: [DrawnItem]) -> [(MenuBarItem, AXElement, Bool)] {
        if app.bundleID == agentBundleID {
            return drawn.compactMap { systemItem($0) }
        }
        if app.pid == ProcessInfo.processInfo.processIdentifier {
            return drawn.compactMap { ownItem($0) }
        }

        let elements = AXElement(pid: app.pid, timeout: timeout).extrasMenuBar?.children ?? []
        let candidates = elements
            .compactMap { element in element.frame.map { (element: element, frame: $0) } }
            // Keep the order that the app lists them in. Unlike the order in the
            // menu bar, it doesn't change, and it may be all there is to tell
            // the items of an app apart.
            .filter { $0.frame.height <= maximumItemHeight }
        let frames = DrawnItems.match(reported: candidates.map(\.frame), drawn: drawn.map(\.frame))
        let namespace = MenuBarItemTag.Namespace.optional(app.bundleID ?? app.name)
        let appName = (app.name ?? app.bundleID ?? "Menu Bar Item")
            .replacing(/Menu(Bar)?(Extra|Item)?$/, with: "") // "PasswordsMenuBarExtra"

        let identifiers = candidates.map(\.element.identifier)

        let overflowingFrames = Set(drawn.lazy.filter(\.isOverflowing).map(\.frame))

        return candidates.enumerated().map { index, candidate in
            let isOverflowing = frames[index].map(overflowingFrames.contains) ?? false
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
                isOnScreen: frames[index] != nil && !isOverflowing,
                unit: app.bundleID.map { bundleID in
                    candidates.count > 1 ? .item(bundleID: bundleID, title: title) : .app(bundleID)
                },
                displayName: displayName
            )
            return (item, candidate.element, isOverflowing)
        }
    }

    /// Creates an item for one of Apple's items, such as the clock.
    private nonisolated static func systemItem(_ drawn: DrawnItem) -> (MenuBarItem, AXElement, Bool)? {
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
            isOnScreen: !drawn.isOverflowing,
            unit: known.map { .system($0) },
            displayName: known?.displayName ?? element.label ?? identifier
        )
        return (item, element, drawn.isOverflowing)
    }

    /// Creates an item for one of this app's own items.
    private nonisolated static func ownItem(_ drawn: DrawnItem) -> (MenuBarItem, AXElement, Bool)? {
        guard
            let identifier = drawn.element.identifier,
            !identifier.hasPrefix(ItemDivider.identifierPrefix)
        else {
            return nil
        }
        let isIcon = identifier == ControlItem.Identifier.visible.rawValue
        let item = MenuBarItem(
            tag: MenuBarItemTag(namespace: .ice, title: identifier),
            ownerPID: drawn.pid,
            bounds: drawn.frame,
            isOnScreen: !drawn.isOverflowing,
            unit: nil,
            displayName: isIcon ? Constants.displayName : "Spacer"
        )
        return (item, drawn.element, drawn.isOverflowing)
    }

    /// Creates a stand-in for one of Apple's items while it is hidden.
    ///
    /// These have no app that could list them, or none that is running, so they
    /// are unknown to the system for as long as they're hidden.
    nonisolated static func hiddenItem(for unit: HideUnit) -> MenuBarItem? {
        let (tag, displayName): (MenuBarItemTag, String)
        switch unit {
        case .system(let item):
            tag = MenuBarItemTag(namespace: .menuBarAgent, title: item.accessibilityIdentifier)
            displayName = item.displayName
        case .app(let bundleID):
            guard PreferenceSwitch(unit: unit)?.agent != nil else {
                return nil
            }
            tag = MenuBarItemTag(namespace: .optional(bundleID), title: "Item")
            displayName = "Weather"
        case .item:
            return nil
        }
        return MenuBarItem(
            tag: tag,
            ownerPID: 0,
            bounds: CGRect(x: 0, y: 0, width: 30, height: 24),
            isOnScreen: false,
            unit: unit,
            displayName: displayName
        )
    }
}
