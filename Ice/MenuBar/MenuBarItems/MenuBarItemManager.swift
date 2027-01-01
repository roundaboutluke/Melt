//
//  MenuBarItemManager.swift
//  Ice
//

import Cocoa
import Combine
import MeltCore
import OSLog

/// Manager for menu bar items.
///
/// Keeps ``itemCache`` up to date, hides and shows items according to the
/// layout, and performs clicks and moves.
@MainActor
final class MenuBarItemManager: ObservableObject {
    /// The current menu bar items, grouped by section.
    @Published private(set) var itemCache = ItemCache()

    /// A problem that prevents items from being hidden, if there is one.
    @Published private(set) var issue: Issue?

    private let logger = Logger(category: "MenuBarItemManager")

    private let visibility = VisibilityController()

    /// The elements used to interact with the items.
    private var elements = [MenuBarItemTag: AXElement]()

    /// Units that are shown for a short while, regardless of their section.
    private var temporarilyShown = Set<HideUnit>()
    private var rehideTask: Task<Void, Never>?

    /// A Boolean value that indicates whether everything is shown for a short
    /// while, because macOS wouldn't open Notification Center otherwise.
    private var isSuspended = false

    /// The current read. Later requests wait for it, then start another one.
    private var cacheTask: Task<Void, Never>?

    private var lastMove: ContinuousClock.Instant?
    private var lastVisibilityChange: ContinuousClock.Instant?
    private var cancellables = Set<AnyCancellable>()

    private(set) weak var appState: AppState?

    /// Reasons why hiding can't work.
    enum Issue {
        /// This version of macOS lacks the required functionality.
        case unsupported
        /// macOS refused to hide the items.
        case rejected
        /// macOS only keeps showing the app's own icon while hiding others if
        /// the app is in the Applications folder.
        case notInApplications
    }

    // MARK: Setup

    func performSetup(with appState: AppState) async {
        self.appState = appState
        if effectiveLayout != SectionLayout() {
            // Last chance to take pictures of the items that are about to be hidden.
            await cacheItems()
            await appState.imageCache.updateCache()
        }
        configureCancellables(with: appState)
        updateVisibility()
        await cacheItems()
    }

    private func configureCancellables(with appState: AppState) {
        // Anything that affects what should be hidden.
        Publishers.MergeMany(appState.menuBarManager.sections.map { $0.controlItem.$state.replace(with: ()) })
            .merge(
                with: appState.layoutStore.objectWillChange.replace(with: ()),
                appState.settings.advanced.$enableAlwaysHiddenSection.replace(with: ())
            )
            // These publish before the value changes, so wait for the change.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.updateVisibility()
                self?.rebuildCache()
            }
            .store(in: &cancellables)

        // A new app has to be allowed explicitly, so don't debounce this.
        NSWorkspace.shared.publisher(for: \.runningApplications)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateVisibility()
            }
            .store(in: &cancellables)

        NSWorkspace.shared.publisher(for: \.runningApplications)
            .replace(with: ())
            .merge(
                with: Timer.publish(every: 5, tolerance: 1, on: .main, in: .default).autoconnect().replace(with: ()),
                NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).replace(with: ())
            )
            .debounce(for: 1, scheduler: DispatchQueue.main)
            .sink { [weak self] in
                Task {
                    await self?.cacheItems()
                }
            }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateVisibility()
            }
            .store(in: &cancellables)
    }

    /// Returns a Boolean value that indicates whether the most recent
    /// move operation occurred within the given duration.
    func lastMoveOperationOccurred(within duration: Duration) -> Bool {
        lastMove.map { $0.duration(to: .now) <= duration } ?? false
    }

    /// A Boolean value that indicates whether items may still be on their way
    /// to their new position.
    var isRearranging: Bool {
        // macOS animates items after others have been hidden or shown.
        lastMoveOperationOccurred(within: .seconds(1)) ||
        lastVisibilityChange.map { $0.duration(to: .now) <= .milliseconds(600) } ?? false
    }

    /// Returns a Boolean value that indicates whether an item is only shown
    /// for as long as it's being used.
    func isTemporarilyShown(_ item: MenuBarItem) -> Bool {
        item.unit.map(temporarilyShown.contains) ?? false
    }

    // MARK: Visibility

    /// The layout in effect, accounting for the always-hidden section being off.
    private var effectiveLayout: SectionLayout {
        guard let appState else {
            return SectionLayout()
        }
        let layout = appState.layoutStore.activeProfile.layout
        if appState.settings.advanced.enableAlwaysHiddenSection {
            return layout
        }
        return SectionLayout(hidden: layout.hidden + layout.alwaysHidden)
    }

    /// Hides and shows items to match the current state.
    private func updateVisibility() {
        guard let appState else {
            return
        }

        var revealed = Set<HiddenSection>()
        for section in appState.menuBarManager.sections where section.controlItem.state == .showSection {
            switch section.name {
            case .visible: break // Its state only determines the icon's image.
            case .hidden: revealed.insert(.hidden)
            case .alwaysHidden: revealed.insert(.alwaysHidden)
            }
        }

        let plan = isSuspended ? nil : VisibilityPlan(.init(
            layout: effectiveLayout,
            revealedSections: revealed,
            exemptUnits: temporarilyShown.union(appState.layoutStore.outcome.shownUnits),
            runningBundleIDs: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)),
            ownBundleID: Constants.bundleIdentifier
        ))

        if visibility.apply(plan) {
            lastVisibilityChange = .now
            Task {
                // Give macOS a moment to lay out the menu bar.
                try? await Task.sleep(for: .milliseconds(150))
                await cacheItems()
            }
        }
        updateIssue()
    }

    private func updateIssue() {
        let new: Issue? = if !MenuBarRestriction.isSupported {
            .unsupported
        } else if visibility.wasRejected {
            .rejected
        } else if !Bundle.main.bundlePath.hasPrefix("/Applications/") {
            .notInApplications
        } else {
            nil
        }
        if issue != new {
            issue = new
        }
    }

    /// Shows everything. Call this before the app quits.
    func showAllItems() {
        visibility.apply(nil)
    }
}

// MARK: - Item Cache

extension MenuBarItemManager {
    /// Cache for menu bar items.
    struct ItemCache: Hashable {
        private var storage = [MenuBarSection.Name: [MenuBarItem]]()

        /// The identifier of the display with the active menu bar at
        /// the time this cache was created.
        var displayID: CGDirectDisplayID?

        /// All items, from every section.
        var managedItems: [MenuBarItem] {
            MenuBarSection.Name.allCases.flatMap { self[$0] }
        }

        /// The left edge of the first item in the menu bar.
        var leadingEdge: CGFloat? {
            managedItems.lazy.filter(\.isOnScreen).map(\.bounds.minX).min()
        }

        subscript(section: MenuBarSection.Name) -> [MenuBarItem] {
            get { storage[section, default: []] }
            set { storage[section] = newValue }
        }
    }

    /// Reads the menu bar and updates the cache.
    func cacheItems() async {
        // Wait for a read that has already begun, as it may have missed
        // whatever this call is about.
        await cacheTask?.value
        if let cacheTask {
            return await cacheTask.value // Another caller got here first.
        }
        let task = Task {
            let displayID = Bridging.getActiveMenuBarDisplayID()
            let apps = NSWorkspace.shared.runningApplications.map {
                MenuBarReader.App(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier, name: $0.localizedName)
            }
            let snapshot = await MenuBarReader.read(apps: apps, display: displayID)
            elements = snapshot.elements
            rebuildCache(items: snapshot.items, displayID: displayID)
        }
        cacheTask = task
        await task.value
        if cacheTask == task {
            cacheTask = nil
        }
    }

    /// Sorts the items that are already known into sections again.
    private func rebuildCache() {
        rebuildCache(items: itemCache.managedItems, displayID: itemCache.displayID)
    }

    private func rebuildCache(items allItems: [MenuBarItem], displayID: CGDirectDisplayID?) {
        let layout = effectiveLayout
        let items = allItems.removingDuplicates()

        func hiddenItems(in section: HiddenSection) -> [MenuBarItem] {
            layout.units(in: section).flatMap { unit in
                let matches = items.filter { $0.unit == unit }
                if matches.isEmpty, case .system(let item) = unit {
                    return [MenuBarReader.hiddenSystemItem(item)]
                }
                return matches
            }
        }

        var cache = ItemCache()
        cache.displayID = displayID
        cache[.visible] = items
            .filter { item in
                // Drop stand-ins for Apple's items once they're visible again.
                // The next read finds the real ones.
                guard item.ownerPID != 0 else {
                    return false
                }
                guard let unit = item.unit else {
                    return true
                }
                return layout.section(of: unit) == nil
            }
            .sorted { $0.bounds.minX < $1.bounds.minX }
        cache[.hidden] = hiddenItems(in: .hidden)
        cache[.alwaysHidden] = hiddenItems(in: .alwaysHidden)

        if itemCache != cache {
            itemCache = cache
        }
    }

    /// Returns a Boolean value that indicates whether a point, in Core Graphics
    /// coordinates, is inside an item that is currently drawn.
    func isItem(at point: CGPoint) -> Bool {
        itemCache.managedItems.contains { $0.isOnScreen && $0.bounds.contains(point) }
    }

    /// The current state of an item that may have changed since.
    private func current(_ item: MenuBarItem) -> MenuBarItem? {
        itemCache.managedItems.first(matching: item.tag)
    }
}

// MARK: - Layout

extension MenuBarItemManager {
    /// An item's position relative to another item.
    enum MoveDestination {
        case leftOfItem(MenuBarItem)
        case rightOfItem(MenuBarItem)

        var targetItem: MenuBarItem {
            switch self {
            case .leftOfItem(let item), .rightOfItem(let item): item
            }
        }
    }

    enum MoveError: LocalizedError {
        case notMovable(String)
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notMovable(let name): "macOS doesn't allow “\(name)” to be moved."
            case .failed(let name): "“\(name)” could not be moved."
            }
        }

        var recoverySuggestion: String? {
            switch self {
            case .notMovable: nil
            case .failed: "Try holding ⌘ Command and dragging it in the menu bar."
            }
        }
    }

    /// Assigns an item to a section, optionally at a position in it.
    func assign(_ item: MenuBarItem, to section: MenuBarSection.Name, at destination: MoveDestination? = nil) async throws {
        guard let appState else {
            return
        }

        let hiddenSection: HiddenSection? = switch section {
        case .visible: nil
        case .hidden: .hidden
        case .alwaysHidden: .alwaysHidden
        }

        if let unit = item.unit {
            // Hidden items have no position in the menu bar, so their order is
            // ours to store.
            let successor: HideUnit? = switch destination {
            case .leftOfItem(let target):
                target.unit
            case .rightOfItem(let target):
                itemCache[section].drop { $0.tag != target.tag }.first { $0.unit != target.unit && $0.unit != unit }?.unit
            case nil:
                nil
            }
            appState.layoutStore.updateLayout { layout in
                layout.move(unit, to: hiddenSection, before: successor)
            }
        }

        guard section == .visible, let destination else {
            return
        }
        updateVisibility()
        guard await waitUntilDrawn(item) else {
            return
        }
        try await move(item, to: destination)
    }

    /// Moves a visible item next to another visible item.
    ///
    /// macOS only lets the user change the order of items, so this does what
    /// the user would do, and ⌘ Command + drags the item.
    private func move(_ item: MenuBarItem, to destination: MoveDestination) async throws {
        guard item.isMovable else {
            throw MoveError.notMovable(item.displayName)
        }
        for _ in 0..<3 {
            await cacheItems()
            guard
                let item = current(item), item.isOnScreen,
                let target = current(destination.targetItem), target.isOnScreen
            else {
                throw MoveError.failed(item.displayName)
            }
            if isPositioned(item, at: destination) {
                return
            }
            // Items swap places once the dragged one passes another's center,
            // so aim for just inside the near edge of the target.
            let inset = min(4, target.bounds.width / 4)
            let x = switch destination {
            case .leftOfItem: target.bounds.minX + inset
            case .rightOfItem: target.bounds.maxX - inset
            }
            lastMove = .now
            // Don't mistake the simulated input for the user's.
            appState?.hidEventManager.stopAll()
            await MenuBarItemDrag.perform(from: item.bounds.center, toX: x)
            appState?.hidEventManager.startAll()
            lastMove = .now
            try? await Task.sleep(for: .milliseconds(350))
        }
        await cacheItems()
        if let item = current(item), !isPositioned(item, at: destination) {
            throw MoveError.failed(item.displayName)
        }
    }

    private func isPositioned(_ item: MenuBarItem, at destination: MoveDestination) -> Bool {
        let drawn = itemCache.managedItems.filter(\.isOnScreen).sorted { $0.bounds.minX < $1.bounds.minX }
        guard
            let index = drawn.firstIndex(matching: item.tag),
            let targetIndex = drawn.firstIndex(matching: destination.targetItem.tag)
        else {
            return false
        }
        return switch destination {
        case .leftOfItem: index == targetIndex - 1
        case .rightOfItem: index == targetIndex + 1
        }
    }
}

// MARK: - Activating Items

extension MenuBarItemManager {
    /// Clicks an item. If it's hidden, it is shown first, and hidden again later.
    func activate(_ item: MenuBarItem, with button: CGMouseButton = .left) async {
        if let unit = item.unit, current(item)?.isOnScreen != true {
            temporarilyShown.insert(unit)
            updateVisibility()
        }
        guard await waitUntilDrawn(item) else {
            logger.error("\(item.description, privacy: .public) didn't appear in time")
            scheduleRehide()
            return
        }
        await press(item, with: button)
        scheduleRehide()
    }

    /// Opens Notification Center if the clock is at the given point.
    ///
    /// For as long as items are hidden, macOS ignores clicks on the clock. So
    /// show everything until Notification Center is closed again.
    func handleClockClick(at point: CGPoint) {
        guard
            !isSuspended,
            visibility.currentPlan != nil,
            let clock = itemCache.managedItems.first(where: { $0.unit == .system(.clock) }),
            clock.isOnScreen, clock.bounds.contains(point),
            let element = elements[clock.tag]
        else {
            return
        }
        isSuspended = true
        updateVisibility()
        Task {
            // The click itself may still get through. Another press would then
            // close Notification Center again, so give it time to open.
            var isOpen = await waitForNotificationCenter(toBeOpen: true, timeout: .milliseconds(400))
            for _ in 0..<2 where !isOpen {
                _ = await Task.detached { element.perform(kAXPressAction) }.value
                isOpen = await waitForNotificationCenter(toBeOpen: true, timeout: .seconds(1.5))
            }
            if isOpen {
                await waitForNotificationCenter(toBeOpen: false, timeout: nil)
            }
            isSuspended = false
            updateVisibility()
        }
    }

    /// Waits until Notification Center is open or closed.
    ///
    /// - Returns: Whether that happened before the timeout.
    @discardableResult
    private func waitForNotificationCenter(toBeOpen isOpen: Bool, timeout: Duration?) async -> Bool {
        let start = ContinuousClock.now
        while isNotificationCenterOpen != isOpen {
            if let timeout, start.duration(to: .now) > timeout {
                return false
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    private var isNotificationCenterOpen: Bool {
        WindowInfo.createWindows(option: .onScreen).contains { window in
            window.layer > kCGNormalWindowLevel &&
            window.owningApplication?.bundleIdentifier == "com.apple.notificationcenterui"
        }
    }

    /// Waits until an item is drawn, and the cache reflects that.
    private func waitUntilDrawn(_ item: MenuBarItem) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            await cacheItems()
            if current(item)?.isOnScreen == true {
                return true
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private func press(_ item: MenuBarItem, with button: CGMouseButton) async {
        guard let item = current(item), let element = elements[item.tag] else {
            return
        }
        let action = button == .left ? kAXPressAction : kAXShowMenuAction
        let isHandled = await Task.detached {
            element.actions.contains(action) && element.perform(action)
        }.value
        if isHandled {
            return
        }
        // Few apps offer a "show menu" action, so fall back to a real click.
        MenuBarItemDrag.click(at: item.bounds.center, button: button)
    }

    /// Hides temporarily shown items again after the delay set by the user.
    private func scheduleRehide() {
        guard !temporarilyShown.isEmpty, let appState else {
            return
        }
        let delay = max(1, appState.settings.advanced.tempShowInterval)
        rehideTask?.cancel()
        rehideTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            // Hiding an item closes its menu, so wait until it's been closed.
            while !Task.isCancelled, hasOpenMenu(temporarilyShown) {
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled else {
                return
            }
            temporarilyShown.removeAll()
            updateVisibility()
        }
    }

    /// Returns a Boolean value that indicates whether any of the given units
    /// has a menu or popover open.
    private func hasOpenMenu(_ units: Set<HideUnit>) -> Bool {
        let bundleIDs = units.compactMap { unit in
            if case .app(let bundleID) = unit { bundleID } else { nil }
        }
        let pids = Set(bundleIDs.flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0).map(\.processIdentifier)
        })
        return WindowInfo.createWindows(option: .onScreen).contains { window in
            pids.contains(window.ownerPID) && window.layer >= kCGStatusWindowLevel && window.bounds.height > 40
        }
    }
}
