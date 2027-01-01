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

    /// Hide the items of their section, and everything to the left.
    private let dividers: [HiddenSection: SectionDivider] = [
        .hidden: SectionDivider(name: "Hidden"),
        .alwaysHidden: SectionDivider(name: "AlwaysHidden"),
    ]

    /// Hides items that can't be moved to the left of a divider.
    private let visibility = VisibilityController()

    /// The items that macOS reports as drawn. It takes almost a second to
    /// notice that an item was hidden.
    private var drawnTags = Set<MenuBarItemTag>()

    /// The items that don't fit in the menu bar.
    private var overflowingTags = Set<MenuBarItemTag>()

    /// The arrow that shows the items that don't fit.
    private var arrowFrame: CGRect?

    /// Where the items are in relation to the dividers, as far as is known.
    /// Differs from the layout until the items have been arranged.
    private var arrangedSections = [MenuBarItemTag: HiddenSection?]()

    /// The arrangements that were already tried. They aren't repeated, as not
    /// every app allows its items to be moved.
    private var attempts = Set<ArrangementAttempt>()

    /// The items that were there when a divider couldn't be placed. It isn't
    /// worth trying again until there are others.
    private var unplaceableItems: Set<ArrangementAttempt>?

    private var arrangementTask: Task<Void, Never>?

    /// A Boolean value that indicates whether everything is shown because the
    /// items are being arranged.
    private var isArranging = false

    /// The elements used to interact with the items.
    private var elements = [MenuBarItemTag: AXElement]()

    /// Units that are shown for a short while, regardless of their section.
    private var temporarilyShown = Set<HideUnit>()
    private var rehideTask: Task<Void, Never>?

    /// A Boolean value that indicates whether the arrow was opened by the app.
    private var hasOpenedArrow = false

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
        /// This version of macOS can't hide the clock and Control Center.
        case unsupported
        /// macOS refused to hide the clock or Control Center.
        case rejected
        /// macOS only keeps showing the app's own icon while hiding the clock
        /// or Control Center if the app is in the Applications folder.
        case notInApplications
        /// The items couldn't be sorted into their sections.
        case notArranged
    }

    private struct ArrangementAttempt: Hashable {
        let tag: MenuBarItemTag
        let pid: pid_t
        let section: HiddenSection?
    }

    // MARK: Setup

    func performSetup(with appState: AppState) async {
        self.appState = appState
        if effectiveLayout != SectionLayout() {
            // Last chance to take pictures of the items that are about to be hidden.
            await cacheItems()
            if itemCache.managedItems.contains(where: { intendedSection(of: $0) != nil && appState.imageCache.images[$0.tag] == nil }) {
                await appState.imageCache.updateCache()
            }
        }
        configureCancellables(with: appState)
        updateVisibility()
        await cacheItems()
    }

    private func configureCancellables(with appState: AppState) {
        // A different layout gives every item another chance.
        appState.layoutStore.objectWillChange
            .sink { [weak self] in
                self?.allowAnotherAttempt()
            }
            .store(in: &cancellables)

        // Anything that affects what should be hidden.
        Publishers.MergeMany(appState.menuBarManager.sections.map { $0.controlItem.$state.replace(with: ()) })
            .merge(
                with: appState.layoutStore.objectWillChange.replace(with: ()),
                appState.settings.advanced.$enableAlwaysHiddenSection.replace(with: ())
            )
            .merge(
                // The dividers depend on the sizes of the displays.
                with: NotificationCenter.default
                    .publisher(for: NSApplication.didChangeScreenParametersNotification)
                    .replace(with: ())
            )
            // These publish before the value changes, so wait for the change.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.updateVisibility()
                self?.rebuildCache()
                self?.arrangeIfNeeded()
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
                    self?.arrangeIfNeeded()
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
        isArranging ||
        lastMoveOperationOccurred(within: .seconds(1)) ||
        lastVisibilityChange.map { $0.duration(to: .now) <= .seconds(1) } ?? false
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

    /// Returns the section that an item should be in.
    private func intendedSection(of item: MenuBarItem) -> HiddenSection? {
        guard let appState, let unit = item.unit, !unit.isPinned else {
            return nil
        }
        let shownUnits = appState.layoutStore.outcome.shownUnits
        if shownUnits.contains(unit) || unit.appUnit.map(shownUnits.contains) == true {
            return nil
        }
        return effectiveLayout.section(ofItem: unit)
    }

    /// Returns the section that an item is actually in.
    private func arrangedSection(of item: MenuBarItem) -> HiddenSection? {
        arrangedSections[item.tag] ?? intendedSection(of: item)
    }

    /// Returns a Boolean value that indicates whether an item is currently
    /// being hidden.
    private func isConcealed(_ item: MenuBarItem) -> Bool {
        if let unit = item.unit, visibility.currentPlan?.concealed.contains(unit) == true {
            return true
        }
        let isHidden = dividers[.hidden]?.state == .active
        return switch arrangedSection(of: item) {
        case .hidden: isHidden
        case .alwaysHidden: isHidden || dividers[.alwaysHidden]?.state == .active
        case nil: false
        }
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

        let items = itemCache.managedItems
        for item in items where item.unit.map(temporarilyShown.contains) == true {
            switch arrangedSection(of: item) {
            case .hidden: revealed.insert(.hidden)
            case .alwaysHidden: revealed.formUnion([.hidden, .alwaysHidden])
            case nil: break
            }
        }

        var isChanged = false
        for (section, divider) in dividers {
            let isNeeded = !isArranging && !isSuspended && !revealed.contains(section) &&
                items.contains { arrangedSection(of: $0) == section }
            if divider.setState(isNeeded ? .active : .inactive) {
                isChanged = true
            }
        }

        // The only items that can't be moved are the clock and Control Center.
        // Hiding those takes a method that has side effects, so avoid it for
        // everything else.
        let plan = isSuspended || isArranging ? nil : VisibilityPlan(.init(
            layout: effectiveLayout.filter(\.isPinned),
            revealedSections: revealed,
            exemptUnits: temporarilyShown.union(appState.layoutStore.outcome.shownUnits),
            runningBundleIDs: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)),
            ownBundleID: Constants.bundleIdentifier
        ))
        if visibility.apply(plan) {
            isChanged = true
        }

        if isChanged {
            lastVisibilityChange = .now
            Task {
                // Give macOS a moment to lay out the menu bar.
                try? await Task.sleep(for: .milliseconds(150))
                await cacheItems()
                // By now, macOS knows which items are hidden.
                try? await Task.sleep(for: .seconds(1))
                await cacheItems()
                arrangeIfNeeded()
            }
        }
        updateIssue()
    }

    private func updateIssue() {
        let hidesPinnedItems = effectiveLayout.filter(\.isPinned) != SectionLayout()
        let new: Issue? = if hidesPinnedItems, !MenuBarRestriction.isSupported {
            .unsupported
        } else if hidesPinnedItems, visibility.wasRejected {
            .rejected
        } else if hidesPinnedItems, !Bundle.main.bundlePath.hasPrefix("/Applications/") {
            .notInApplications
        } else if itemCache.managedItems.contains(where: { $0.isOnScreen && isMisplaced($0) && wasAttempted($0) }) {
            .notArranged
        } else {
            nil
        }
        if issue != new {
            issue = new
        }
    }

    /// Shows everything. Call this before the app quits.
    func showAllItems() {
        arrangementTask?.cancel()
        dividers.values.forEach { $0.setState(.inactive) }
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
            drawnTags = Set(snapshot.items.lazy.filter(\.isOnScreen).map(\.tag))
            overflowingTags = snapshot.overflowingTags
            arrowFrame = snapshot.arrowFrame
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
        let items = allItems.removingDuplicates().map { item in
            var item = item
            item.isOnScreen = drawnTags.contains(item.tag) && !isConcealed(item)
            return item
        }

        func hiddenItems(in section: HiddenSection) -> [MenuBarItem] {
            layout.units(in: section).flatMap { unit in
                let matches = items.filter { item in
                    guard let itemUnit = item.unit else {
                        return false
                    }
                    // An entry for the item itself takes precedence over the one
                    // for its app.
                    return itemUnit == unit || (itemUnit.appUnit == unit && layout.section(of: itemUnit) == nil)
                }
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
                return layout.section(ofItem: unit) == nil
            }
            .sorted { $0.bounds.minX < $1.bounds.minX }
        cache[.hidden] = hiddenItems(in: .hidden)
        cache[.alwaysHidden] = hiddenItems(in: .alwaysHidden)

        if itemCache != cache {
            itemCache = cache
        }
    }

    /// Returns a Boolean value that indicates whether a point, in Core Graphics
    /// coordinates, is inside an item that is currently drawn, or the arrow
    /// that shows the others.
    func isItem(at point: CGPoint) -> Bool {
        arrowFrame?.contains(point) == true ||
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
            let successor: HideUnit? = switch destination {
            case .leftOfItem(let target):
                target.unit
            case .rightOfItem(let target):
                itemCache[section].drop { $0.tag != target.tag }.first { $0.unit != target.unit && $0.unit != unit }?.unit
            case nil:
                nil
            }
            let siblings = itemCache.managedItems.compactMap(\.unit).filter { $0 != $0.appUnit && $0.appUnit == unit.appUnit }
            appState.layoutStore.updateLayout { layout in
                if case .item(let bundleID, _) = unit {
                    layout.split(app: bundleID, into: siblings)
                }
                layout.move(unit, to: hiddenSection, before: successor)
            }
        }

        allowAnotherAttempt()
        if item.unit?.isPinned == true {
            updateVisibility()
            rebuildCache()
            return
        }
        arrangementTask?.cancel()
        arrangementTask = nil
        try await arrange(placing: item, at: destination)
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
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(70))
                await cacheItems()
                if let item = current(item), isPositioned(item, at: destination) {
                    return
                }
            }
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

// MARK: - Arranging Items

extension MenuBarItemManager {
    /// Returns a Boolean value that indicates whether an item isn't where it
    /// should be, in relation to the dividers.
    private func isMisplaced(_ item: MenuBarItem) -> Bool {
        guard item.ownerPID != 0 else {
            return false // A stand-in. There's no way to tell where the item is.
        }
        if let section = arrangedSections[item.tag], section != intendedSection(of: item) {
            return true
        }
        if overflowingTags.contains(item.tag) {
            return false
        }
        let isDividerActive = dividers.values.contains { $0.state == .active }
        let isDrawn = drawnTags.contains(item.tag)
        return isDividerActive && !isRearranging && item.unit?.isPinned != true && isDrawn == isConcealed(item)
    }

    private func attempt(for item: MenuBarItem) -> ArrangementAttempt {
        ArrangementAttempt(tag: item.tag, pid: item.ownerPID, section: intendedSection(of: item))
    }

    private func wasAttempted(_ item: MenuBarItem) -> Bool {
        attempts.contains(attempt(for: item))
    }

    private var needsArrangement: Bool {
        let items = itemCache.managedItems
        if unplaceableItems != Set(items.map(attempt)) {
            let sections = Set(items.compactMap(intendedSection))
            if sections.contains(where: { dividers[$0]?.position == nil }) {
                return true
            }
        }
        return items.contains { isMisplaced($0) && !wasAttempted($0) }
    }

    /// Gives everything another chance, as the user asked for a change.
    private func allowAnotherAttempt() {
        attempts.removeAll()
        unplaceableItems = nil
    }

    /// Arranges the items once the user isn't doing anything, if necessary.
    private func arrangeIfNeeded() {
        guard arrangementTask == nil, !isArranging, !isSuspended, temporarilyShown.isEmpty, needsArrangement else {
            return
        }
        arrangementTask = Task {
            await waitUntilUserIsIdle()
            await cacheItems()
            if !Task.isCancelled, needsArrangement {
                do {
                    try await arrange()
                } catch {
                    logger.error("Error arranging items: \(error.localizedDescription, privacy: .public)")
                }
            }
            if !Task.isCancelled {
                arrangementTask = nil
            }
        }
    }

    /// Moves the items to their sections, then puts the dividers between them.
    ///
    /// All items are shown while this happens, as hidden ones can't be moved.
    ///
    /// - Parameters:
    ///   - item: An item to move to a specific position first.
    ///   - destination: The position to move the item to.
    private func arrange(placing item: MenuBarItem? = nil, at destination: MoveDestination? = nil) async throws {
        while isArranging {
            try await Task.sleep(for: .milliseconds(50))
        }
        logger.debug("Arranging items")
        isArranging = true
        updateVisibility()
        defer {
            logger.debug("Finished arranging items")
            isArranging = false
            lastVisibilityChange = .now
            updateVisibility()
            rebuildCache()
            updateIssue()
        }

        let start = ContinuousClock.now
        await waitUntilSettled()
        if !overflowingTags.isEmpty, await openArrow() {
            // There is hardly another opportunity to take their picture.
            await appState?.imageCache.updateCache(whileRearranging: true)
        }
        var items = drawnItems

        // The position within a section is a bonus, so sort the items even if
        // this fails.
        var placementError: (any Error)?
        if let item, let destination {
            do {
                try await move(item, to: reachable(destination, among: items))
                items = drawnItems
            } catch {
                placementError = error
                logger.error("Error placing item: \(error.localizedDescription, privacy: .public)")
            }
        }

        // The user may have interrupted a drag, so check the result.
        var sortingError: (any Error)?
        for _ in 0..<3 {
            let moves = Arrangement.moves(
                sorting: items.map { ($0.tag, rank(of: $0)) },
                pinned: Set(items.filter { !$0.isMovable }.map(\.tag))
            )
            sortingError = nil
            if moves.isEmpty {
                break
            }
            for move in moves {
                logger.debug("Moving \(move.id.description, privacy: .public) \(String(describing: move.destination), privacy: .public)")
                do {
                    try await perform(move)
                } catch {
                    sortingError = error
                }
            }
            await cacheItems()
            items = drawnItems
        }

        let previousSection = item.flatMap { arrangedSections[$0.tag] }
        // Includes items that are nowhere to be found, such as those that the
        // user turned off in System Settings.
        attempts.formUnion((items + itemCache.managedItems).map(attempt))
        await placeDividers(among: items, wereItemsMoved: (lastMove ?? start) > start)
        await closeArrow()

        if let sortingError {
            throw sortingError
        }
        if let item, let placementError, previousSection == arrangedSections[item.tag] {
            throw placementError // The user only wanted to change the order.
        }
    }

    /// Nothing can be moved to the right of the clock and Control Center, so
    /// this returns the closest position that is possible.
    private func reachable(_ destination: MoveDestination, among items: [MenuBarItem]) -> MoveDestination {
        guard
            let limit = items.firstIndex(where: { !$0.isMovable }),
            let target = items.firstIndex(matching: destination.targetItem.tag),
            target >= limit
        else {
            return destination
        }
        return .leftOfItem(items[limit])
    }

    /// The items that are currently drawn, from left to right.
    private var drawnItems: [MenuBarItem] {
        itemCache.managedItems
            .filter { $0.isOnScreen && $0.ownerPID != 0 }
            .sorted { $0.bounds.minX < $1.bounds.minX }
    }

    /// Opens the arrow that macOS adds if there isn't enough space, so that
    /// every item is visible.
    private func openArrow() async -> Bool {
        for _ in 0..<2 {
            guard let arrowFrame else {
                return false
            }
            logger.debug("Showing the items that don't fit")
            hasOpenedArrow = true
            await click(at: arrowFrame.center)
            await waitUntil { self.overflowingTags.isEmpty }
            if overflowingTags.isEmpty {
                await waitUntilSettled()
                return true
            }
        }
        logger.error("Couldn't show the items that don't fit")
        return false
    }

    /// Closes the arrow if the app opened it.
    private func closeArrow() async {
        guard hasOpenedArrow else {
            return
        }
        hasOpenedArrow = false
        await cacheItems()
        if overflowingTags.isEmpty, let arrowFrame {
            await click(at: arrowFrame.center)
        }
    }

    /// Clicks without mistaking it for a click of the user.
    private func click(at point: CGPoint, button: CGMouseButton = .left) async {
        appState?.hidEventManager.stopAll()
        await MenuBarItemDrag.click(at: point, button: button)
        appState?.hidEventManager.startAll()
    }

    /// Waits until the cache fulfills a condition, for a limited time.
    private func waitUntil(_ condition: @escaping () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(1.5)
        while ContinuousClock.now < deadline {
            await cacheItems()
            if condition() {
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Items with a higher rank have to be further to the right.
    private func rank(of item: MenuBarItem) -> Int {
        switch intendedSection(of: item) {
        case .alwaysHidden: 0
        case .hidden: 1
        case nil: 2
        }
    }

    private func perform(_ move: Arrangement.Move<MenuBarItemTag>) async throws {
        let items = itemCache.managedItems
        let (targetTag, isBefore) = switch move.destination {
        case .before(let tag): (tag, true)
        case .after(let tag): (tag, false)
        }
        guard let item = items.first(matching: move.id), let target = items.first(matching: targetTag) else {
            return
        }
        try await self.move(item, to: isBefore ? .leftOfItem(target) : .rightOfItem(target))
    }

    private func placeDividers(among items: [MenuBarItem], wereItemsMoved: Bool) async {
        var sections = [MenuBarItemTag: HiddenSection?]()
        var start = 0
        unplaceableItems = nil
        for section in [HiddenSection.alwaysHidden, .hidden] {
            guard let divider = dividers[section] else {
                continue
            }
            let highestRank = section == .alwaysHidden ? 0 : 1
            // Anything that couldn't be moved is on the wrong side.
            let end = items.prefix { rank(of: $0) <= highestRank }.count
            guard end > start else {
                continue
            }
            if await place(divider, after: end, of: items, wereItemsMoved: wereItemsMoved) {
                for item in items[start..<end] {
                    sections[item.tag] = section
                }
            } else {
                logger.error("Couldn't place the divider of the \(section.rawValue, privacy: .public) section")
                divider.invalidatePosition()
                unplaceableItems = Set(itemCache.managedItems.map(attempt))
            }
            start = end
        }
        for item in items where sections[item.tag] == nil {
            sections[item.tag] = .some(nil)
        }
        // Keep what is known about items that are missing for now.
        arrangedSections.merge(sections) { $1 }
    }

    /// Finds the position for a divider that has the given number of items to
    /// the left of it.
    private func place(
        _ divider: SectionDivider,
        after count: Int,
        of items: [MenuBarItem],
        wereItemsMoved: Bool
    ) async -> Bool {
        // Whenever an item is dropped, macOS sorts the items by their distance
        // to the clock. Other than that, they keep their positions, so the
        // divider is usually close to where it was.
        let expected = zip(items[count...], items[count...].dropFirst()).reduce(items[count - 1].bounds.width / 2) { distance, pair in
            // Leave out the notch if there are items on both sides of it.
            distance + min(pair.1.bounds.minX - pair.0.bounds.minX, pair.0.bounds.width + 20)
        }
        var position = wereItemsMoved ? expected : divider.position ?? expected
        var lowerBound: CGFloat?
        var upperBound: CGFloat?
        var step: CGFloat = 20 // About half the width of an item.

        defer {
            divider.setState(.inactive)
        }
        for _ in 0..<20 {
            divider.showMarker(at: position)
            var current = await itemCount(leftOf: divider, among: items.count)
            if current == nil {
                // Perhaps there isn't enough space for the marker.
                await cacheItems()
                if await openArrow() {
                    current = await itemCount(leftOf: divider, among: items.count)
                }
            }
            guard let current else {
                logger.debug("The marker of the \(divider.name, privacy: .public) divider isn't visible at \(position)")
                return false
            }
            logger.debug("\(divider.name, privacy: .public) divider at \(position): \(current) items, should be \(count)")
            if current == count {
                return true
            }
            if current > count {
                lowerBound = position // Too far to the right.
            } else {
                upperBound = position
            }
            if let lowerBound, let upperBound {
                position = (lowerBound + upperBound) / 2
            } else {
                // It's usually close to where it was.
                position = max(0, position + (current > count ? step : -step))
                step *= 2
            }
        }
        return false
    }

    /// Returns the number of items to the left of a divider's marker once the
    /// menu bar has settled, or `nil` if the marker isn't visible.
    private func itemCount(leftOf divider: SectionDivider, among expectedCount: Int) async -> Int? {
        var previous: CGFloat?
        var overflowCount = 0
        for _ in 0..<25 {
            try? await Task.sleep(for: .milliseconds(40))
            let (marker, items, isOverflowing) = await MenuBarReader.readMarker(divider.markerIdentifier, on: itemCache.displayID)
            if let marker, marker == previous, items.count == expectedCount {
                return items.count { $0 < marker }
            }
            previous = marker
            overflowCount = isOverflowing ? overflowCount + 1 : 0
            if overflowCount == 5 {
                return nil // There's no point in waiting any longer.
            }
        }
        return nil
    }

    /// Waits until the items have stopped moving, then updates the cache.
    private func waitUntilSettled() async {
        try? await Task.sleep(for: .milliseconds(150))
        var previous = await MenuBarReader.drawnPositions(on: itemCache.displayID)
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(100))
            let current = await MenuBarReader.drawnPositions(on: itemCache.displayID)
            if current == previous {
                break
            }
            previous = current
        }
        await cacheItems()
    }

    /// Waits until it's unlikely that moving the mouse interrupts the user.
    private func waitUntilUserIsIdle() async {
        guard let anyInput = CGEventType(rawValue: ~0) else {
            return
        }
        while !Task.isCancelled {
            let idleTime = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
            let isMenuOpen = WindowInfo.createWindows(option: .onScreen).contains { $0.layer == kCGPopUpMenuWindowLevel }
            if idleTime > 0.8, !isMenuOpen, !MouseHelpers.isButtonPressed() {
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }
}

// MARK: - Activating Items

extension MenuBarItemManager {
    /// Clicks an item. If it's hidden, it is shown first, and hidden again later.
    func activate(_ item: MenuBarItem, with button: CGMouseButton = .left) async {
        // macOS shows a hidden item by itself for as long as its menu is open.
        if
            button == .left,
            let current = current(item), !current.isOnScreen, current.unit?.isPinned != true,
            let element = elements[item.tag],
            await Task.detached(operation: { element.actions.contains(kAXPressAction) && element.perform(kAXPressAction) }).value
        {
            return
        }
        if let unit = item.unit, current(item)?.isOnScreen != true {
            temporarilyShown.insert(unit)
            updateVisibility()
        }
        if await !waitUntilDrawn(item), overflowingTags.contains(item.tag) {
            _ = await openArrow()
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
            !isSuspended, !isArranging,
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
            if overflowingTags.contains(item.tag) {
                return false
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
        await click(at: item.bounds.center, button: button)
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
            if !isArranging {
                await closeArrow()
            }
            updateVisibility()
        }
    }

    /// Returns a Boolean value that indicates whether any of the given units
    /// has a menu or popover open.
    private func hasOpenMenu(_ units: Set<HideUnit>) -> Bool {
        let bundleIDs = units.compactMap { unit in
            if case .app(let bundleID) = unit.appUnit { bundleID } else { nil }
        }
        let pids = Set(bundleIDs.flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0).map(\.processIdentifier)
        })
        return WindowInfo.createWindows(option: .onScreen).contains { window in
            pids.contains(window.ownerPID) && window.layer >= kCGStatusWindowLevel && window.bounds.height > 40
        }
    }
}
