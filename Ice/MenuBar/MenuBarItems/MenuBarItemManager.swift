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

    /// The manager's logger.
    private let logger = Logger(category: "MenuBarItemManager")

    /// Turns items off and on.
    private let switches = MenuBarSwitches()

    /// Hides items whose app has others that stay visible.
    private let divider = ItemDivider()

    /// The units that are hidden by the divider.
    private var separatedUnits = Set<HideUnit>()

    /// What macOS calls the items of apps that have several. It can only be
    /// found out while all of them are visible.
    private var knownPositionKeys = [MenuBarItemTag: String]()

    /// The units that were moved to the left of the divider. That isn't tried
    /// again, as it's visible to the user.
    private var separationAttempts = Set<HideUnit>()

    /// Hides the clock and Control Center, which can't be turned off.
    private let restriction = MenuBarRestriction()

    /// The items that macOS reports as drawn. It takes almost a second to
    /// notice that an item was hidden.
    private var drawnTags = Set<MenuBarItemTag>()

    /// The items that don't fit in the menu bar.
    private var overflowingTags = Set<MenuBarItemTag>()

    /// The arrow that shows the items that don't fit.
    private var arrowFrame: CGRect?

    /// Where macOS draws anything.
    private var drawnFrames = [CGRect]()

    /// The elements used to interact with the items.
    private var elements = [MenuBarItemTag: AXElement]()

    /// Units that are turned off for a moment, as items only move to another
    /// position when they appear.
    private var relocatedUnits = Set<HideUnit>()

    /// Units that are shown for a short while, regardless of their section.
    private var temporarilyShown = Set<HideUnit>()

    /// Hides the temporarily shown units again.
    private var rehideTask: Task<Void, Never>?

    /// The item that the user is dragging in the menu bar, and whether it was
    /// to the left of the app's icon before.
    private var draggedItem: (item: MenuBarItem, wasLeftOfIcon: Bool)?

    /// A Boolean value that indicates whether the arrow was opened by the app.
    private var hasOpenedArrow = false

    /// A Boolean value that indicates whether everything is shown for a short
    /// while, because macOS wouldn't open Notification Center otherwise.
    private var isSuspended = false

    /// The current read. Later requests wait for it, then start another one.
    private var cacheTask: Task<Void, Never>?

    /// The result of the last read for each set of hidden items.
    ///
    /// While an app reads the menu bar, and for a while after, macOS shows an
    /// indicator. So avoid that if there can't be anything new.
    private var knownStates = [Set<HideUnit>: KnownState]()

    /// The units that are currently supposed to be hidden.
    private var concealedUnits = Set<HideUnit>()

    /// The environment at the time of the last read.
    private var environment: Environment?

    /// The time when the environment last changed.
    private var environmentChange = ContinuousClock.now

    /// The number of reads in which an app didn't respond.
    private var incompleteReads = 0

    /// Waits until macOS has added the divider.
    private var dividerTask: Task<Void, Never>?

    /// The time when items were last hidden or shown.
    private var lastVisibilityChange: ContinuousClock.Instant?

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    /// The shared app state.
    private(set) weak var appState: AppState?

    /// The result of a read.
    private struct KnownState {
        var snapshot: MenuBarSnapshot
        var displayID: CGDirectDisplayID?
    }

    /// What determines which items there are, as far as it can be told without
    /// reading the menu bar.
    private struct Environment: Hashable {
        var displayID: CGDirectDisplayID?
        var displayFrames: [CGDirectDisplayID: CGRect]
        /// The apps that macOS has ever shown an item of.
        var knownApps: Set<String>
        /// The running ones. Those that are only running while their item is
        /// visible aren't included.
        var runningApps: Set<pid_t>
    }

    /// Reasons why hiding can't work.
    enum Issue: Hashable {
        /// This version of macOS can't hide the clock and Control Center.
        case unsupported
        /// macOS refused to hide the clock or Control Center.
        case rejected
        /// macOS only keeps showing the app's own icon while hiding the clock
        /// or Control Center if the app is in the Applications folder.
        case notInApplications
        /// The app can't access the switches or positions of the items.
        case noAccess
        /// macOS doesn't have a switch for these items.
        case notListed([String])
    }

    // MARK: Setup

    /// Performs the initial setup of the manager.
    func performSetup(with appState: AppState) async {
        self.appState = appState
        if effectiveLayout != SectionLayout() {
            // Last chance to take pictures of the items that are about to be hidden.
            await cacheItems()
            if (itemCache[.hidden] + itemCache[.alwaysHidden]).contains(where: { $0.isOnScreen && appState.imageCache.images[$0.tag] == nil }) {
                await appState.imageCache.updateCache()
            }
        }
        configureCancellables(with: appState)
        updateVisibility()
        await cacheItems()
    }

    /// Configures the internal observers for the manager.
    private func configureCancellables(with appState: AppState) {
        var c = Set<AnyCancellable>()

        // The user may have moved the items since.
        appState.layoutStore.objectWillChange
            .sink { [weak self] in
                self?.separationAttempts.removeAll()
            }
            .store(in: &c)

        // Anything that affects what should be hidden.
        Publishers.MergeMany(appState.menuBarManager.sections.map { $0.controlItem.$state.replace(with: ()) })
            .merge(
                with: appState.layoutStore.objectWillChange.replace(with: ()),
                appState.settings.advanced.$enableAlwaysHiddenSection.replace(with: ())
            )
            .merge(
                with: appState.permissions.allowList.$hasPermission.replace(with: ()),
                appState.permissions.positions.$hasPermission.replace(with: ())
            )
            // These publish before the value changes, so wait for the change.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.updateVisibility()
                self?.rebuildCache()
            }
            .store(in: &c)

        // Don't debounce this. A new app's items should be hidden right away, and
        // have to be allowed explicitly while the clock is hidden.
        NSWorkspace.shared.publisher(for: \.runningApplications)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateVisibility()
            }
            .store(in: &c)

        NSWorkspace.shared.publisher(for: \.runningApplications)
            .replace(with: ())
            .merge(
                with: Timer.publish(every: 5, tolerance: 1, on: .main, in: .default).autoconnect().replace(with: ()),
                NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                    .replace(with: ())
            )
            .debounce(for: 1, scheduler: DispatchQueue.main)
            .sink { [weak self] in
                Task {
                    await self?.refreshItems()
                    // There may be new items, or ones that macOS only just
                    // added a switch for.
                    self?.updateVisibility()
                }
            }
            .store(in: &c)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateVisibility()
            }
            .store(in: &c)

        cancellables = c
    }

    /// A Boolean value that indicates whether items may still be on their way
    /// to their new position.
    var isRearranging: Bool {
        // macOS animates items after others have been hidden or shown.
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

    /// Returns a Boolean value that indicates whether an item is currently
    /// being hidden.
    private func isConcealed(_ item: MenuBarItem) -> Bool {
        guard let unit = item.unit else {
            return false
        }
        if case .system(let item) = unit, restriction.hiddenItems.contains(item) {
            return true
        }
        return switches.isHidden(unit) || separatedUnits.contains(unit)
    }

    /// The units to hide, going by the sections that are open.
    private func unitsToConceal(for appState: AppState) -> Set<HideUnit> {
        var revealed = Set<HiddenSection>()
        for section in appState.menuBarManager.sections where section.controlItem.state == .showSection {
            switch section.name {
            case .visible: break // Its state only determines the icon's image.
            case .hidden: revealed.insert(.hidden)
            case .alwaysHidden: revealed.insert(.alwaysHidden)
            }
        }
        return effectiveLayout
            .concealedUnits(
                revealing: revealed,
                showing: temporarilyShown.union(appState.layoutStore.outcome.shownUnits)
            )
            .union(relocatedUnits)
    }

    /// Returns the apps whose items all have to be hidden.
    private func appsToHide(for units: Set<HideUnit>) -> Set<AllowList.App> {
        let layout = effectiveLayout
        let items = Dictionary(grouping: itemCache.managedItems.compactMap(\.unit)) { $0.appUnit }
        let apps = Set(units.compactMap(\.appUnit)).filter { app in
            guard let items = items[app] else {
                // Also turn off the items of apps that aren't running, so they
                // don't show up when the app is launched.
                return units.contains(app)
            }
            return relocatedUnits.contains(app) || items.allSatisfy { item in
                units.contains(item) || (layout.section(of: item) == nil && units.contains(app))
            }
        }
        return Set(apps.compactMap { unit in
            guard
                case .app(let bundleID) = unit, PreferenceSwitch(unit: unit) == nil,
                bundleID != Constants.bundleIdentifier || relocatedUnits.contains(unit),
                !SystemItem.hostBundleIDs.contains(bundleID)
            else {
                return nil
            }
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
            return AllowList.App(bundleID: bundleID, path: app?.bundleURL?.path)
        })
    }

    /// Hides and shows items to match the current state.
    private func updateVisibility(hasAddedDivider: Bool = false) {
        guard let appState else {
            return
        }
        let units = unitsToConceal(for: appState)
        concealedUnits = units
        guard dividerTask == nil else {
            return // It's going to call this again.
        }
        if divider.position == nil, updateDivider(for: units) {
            // Let macOS add the divider first. The items it hides would otherwise
            // move into the space of the others before they disappear.
            lastVisibilityChange = .now
            dividerTask = Task {
                try? await Task.sleep(for: .milliseconds(50))
                dividerTask = nil
                updateVisibility(hasAddedDivider: true)
            }
            return
        }
        var isChanged = switches.hide(
            apps: appsToHide(for: units),
            preferences: Set(units.compactMap(PreferenceSwitch.init))
        ) || hasAddedDivider
        if updateDivider(for: units) {
            isChanged = true
        }

        // While these are hidden, macOS also hides some of its indicators, and
        // ignores clicks on the clock.
        if restriction.hide(isSuspended ? [] : Set(units.compactMap(\.pinnedItem))) {
            isChanged = true
        }

        if isChanged {
            lastVisibilityChange = .now
            Task {
                // Give macOS a moment to lay out the menu bar.
                try? await Task.sleep(for: .milliseconds(150))
                await refreshItems()
                // By now, macOS knows which items are hidden.
                try? await Task.sleep(for: .seconds(1))
                await refreshItems()
                // Items that have just appeared may have to be hidden too.
                updateVisibility()
            }
        }
        updateIssue()
    }

    /// Hides the items that aren't hidden along with the rest of their app.
    ///
    /// Only use the divider if there is no other way. macOS leaves a gap next to
    /// it, and doesn't let the user drop items there.
    private func updateDivider(for units: Set<HideUnit>) -> Bool {
        let items = itemCache.managedItems.filter { item in
            guard let unit = item.unit, unit != unit.appUnit, PreferenceSwitch(unit: unit) == nil else {
                return false
            }
            return units.contains(unit) && !unit.isPinned && !switches.isHidden(unit)
        }
        separatedUnits = []
        guard !items.isEmpty, ProtectedFile.positions.isAccessible else {
            return divider.setPosition(nil)
        }

        let positions = PositionStore.load()
        let keys = items.map { positionKeys(of: $0, in: positions) }
        if !keys.contains([]), let position = positions.ofRunningApps.position(separating: Set(keys.joined())) {
            separatedUnits = Set(items.compactMap(\.unit))
            // If another item ends up to the left of them, try again.
            separationAttempts.removeAll()
            return divider.setPosition(position)
        }
        separateItems()
        return divider.setPosition(nil)
    }

    /// Moves the items that have to be hidden by the divider to the left end
    /// of the menu bar.
    private func separateItems() {
        let layout = effectiveLayout
        let positions = PositionStore.load()
        // Each section can be hidden by itself, so this has to be in order.
        let items = HiddenSection.allCases.flatMap { section in
            itemCache.managedItems.filter { item in
                guard let unit = item.unit, let app = unit.appUnit, unit != app else {
                    return false
                }
                let siblings = itemCache.managedItems.filter { $0.unit?.appUnit == app }
                return layout.section(ofItem: unit) == section &&
                    siblings.contains { $0.unit.flatMap(layout.section(ofItem:)) != section }
            }
        }
        let units = Set(items.compactMap(\.unit))
        let keys = items.flatMap { positionKeys(of: $0, in: positions) }
        guard relocatedUnits.isEmpty, !units.isSubset(of: separationAttempts), !keys.isEmpty else {
            return
        }
        separationAttempts = units
        logger.debug("Separating \(units.map(\.description).sorted(), privacy: .public)")
        Task {
            await relocate(Set(units.compactMap(\.appUnit))) {
                PositionStore.set(positions.positions(leftOfOthers: keys))
            }
        }
    }

    /// Checks whether anything prevents items from being hidden.
    private func updateIssue() {
        let layout = effectiveLayout
        let hidesPinnedItems = layout.filter(\.isPinned) != SectionLayout()
        let unlisted = itemCache.managedItems.filter { item in
            guard case .app(let bundleID) = item.unit?.appUnit else {
                return false
            }
            return item.isOnScreen && switches.unlistedApps.contains(bundleID)
        }
        let new: Issue? = if !ProtectedFile.allCases.allSatisfy(\.isAccessible) {
            .noAccess
        } else if hidesPinnedItems, !MenuBarRestriction.isSupported {
            .unsupported
        } else if hidesPinnedItems, restriction.wasRejected {
            .rejected
        } else if hidesPinnedItems, !Bundle.main.bundlePath.hasPrefix("/Applications/") {
            .notInApplications
        } else if !unlisted.isEmpty {
            .notListed(unlisted.map(\.displayName))
        } else {
            nil
        }
        if issue != new {
            issue = new
        }
    }

    /// Shows everything. Call this before the app quits.
    func showAllItems() {
        switches.hide(apps: [], preferences: [])
        divider.setPosition(nil)
        restriction.hide([])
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

    /// Updates the cache, but only reads the menu bar if it may have changed.
    func refreshItems() async {
        guard !Self.isScreenLocked else {
            return
        }
        let environment = currentEnvironment()
        if environment != self.environment {
            self.environment = environment
            environmentChange = .now
            incompleteReads = 0
            knownStates.removeAll()
        }
        if
            appState?.navigationState.isShowingItems != true,
            // Apps may take a moment to add their items.
            environmentChange.duration(to: .now) > .seconds(10),
            !isSuspended, relocatedUnits.isEmpty, cacheTask == nil,
            let state = knownStates[concealedUnits]
        {
            apply(state)
        } else {
            await cacheItems()
        }
    }

    /// A Boolean value that indicates whether the lock screen is shown. There
    /// is no point in reading the menu bar then.
    private static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// Returns the current environment.
    private func currentEnvironment() -> Environment {
        // macOS adds a new app to its switches as soon as it has an item, but
        // doesn't store the position until the item is moved.
        let knownApps = switches.listedApps.union(PositionStore.load().bundleIDs)
        let agents = Set(PreferenceSwitch.all.compactMap(\.agent?.bundleID))
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            let bundleID = app.bundleIdentifier ?? ""
            return !agents.contains(bundleID) &&
                (knownApps.contains(bundleID) || app.executableURL.map { knownApps.contains($0.absoluteString) } == true)
        }
        return Environment(
            displayID: Bridging.getActiveMenuBarDisplayID(),
            displayFrames: Dictionary(NSScreen.screens.map { ($0.displayID, $0.frame) }) { $1 },
            knownApps: knownApps.subtracting(agents),
            runningApps: Set(apps.map(\.processIdentifier))
        )
    }

    /// Updates the cache with the result of a read.
    private func apply(_ state: KnownState) {
        let snapshot = state.snapshot
        elements = snapshot.elements
        drawnTags = Set(snapshot.items.lazy.filter(\.isOnScreen).map(\.tag))
        overflowingTags = snapshot.overflowingTags
        arrowFrame = snapshot.arrowFrame
        drawnFrames = snapshot.drawnFrames
        rebuildCache(items: snapshot.items, displayID: state.displayID)
        updatePositionKeys()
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
            let units = concealedUnits
            let state = KnownState(snapshot: await MenuBarReader.read(apps: apps, display: displayID), displayID: displayID)
            apply(state)
            assignNewItems()
            guard units == concealedUnits, !isRearranging, !isSuspended, relocatedUnits.isEmpty else {
                return
            }
            // Try again if an app was busy, but not forever.
            if state.snapshot.isComplete || incompleteReads >= 5 {
                knownStates[units] = state
            } else {
                incompleteReads += 1
            }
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

    /// Sorts the given items into sections.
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
                if matches.isEmpty, let item = MenuBarReader.hiddenItem(for: unit) {
                    return [item]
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
        drawnFrames.contains { $0.contains(point) } ||
        itemCache.managedItems.contains { $0.isOnScreen && $0.bounds.contains(point) }
    }

    /// Returns a Boolean value that indicates whether there may be something at
    /// a point that isn't in the cache.
    ///
    /// Don't read the menu bar to find out. That makes macOS show an indicator,
    /// so a click on one would bring up the next.
    func mayBeIndicator(at point: CGPoint) -> Bool {
        let maximumWidth: CGFloat = 100
        return itemCache.leadingEdge.map { (($0 - maximumWidth)..<$0).contains(point.x) } ?? false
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

    /// An error that can occur when moving an item.
    enum MoveError: LocalizedError {
        case noAccess
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .noAccess: "Melt isn't allowed to change the order of items yet."
            case .failed(let name): "“\(name)” could not be moved."
            }
        }

        var recoverySuggestion: String? {
            switch self {
            case .noAccess: "You can allow it under “Permissions” in the Advanced settings."
            case .failed: "Try holding ⌘ Command and dragging it in the menu bar."
            }
        }
    }

    /// Assigns an item to a section, optionally at a position in it.
    func assign(_ item: MenuBarItem, to section: MenuBarSection.Name, at destination: MoveDestination? = nil) async throws {
        guard let appState else {
            return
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
                layout.move(unit, to: section.hiddenSection, before: successor)
            }
        }

        if let destination {
            try await place(item, at: destination)
        }
    }

    /// Assigns the items of apps that weren't in the menu bar before to the
    /// section chosen by the user.
    private func assignNewItems() {
        guard let appState else {
            return
        }

        let apps = Set(itemCache.managedItems.compactMap { item -> String? in
            guard
                case .app(let bundleID) = item.unit?.appUnit,
                PreferenceSwitch(unit: .app(bundleID)) == nil,
                bundleID != HideUnit.overrideIndicatorBundleID
            else {
                return nil
            }
            return bundleID
        })

        guard let knownApps = Defaults.stringArray(forKey: .knownApps) else {
            // Nothing is new the first time the app runs.
            let allApps = apps.union(switches.listedApps).union(PositionStore.load().bundleIDs)
            Defaults.set(allApps.sorted(), forKey: .knownApps)
            return
        }

        let newApps = apps.subtracting(knownApps).sorted()
        guard !newApps.isEmpty else {
            return
        }
        Defaults.set(knownApps + newApps, forKey: .knownApps)

        let section = appState.settings.advanced.newItemsSection
        guard let hiddenSection = section.hiddenSection else {
            return
        }
        logger.debug("Moving new items of \(newApps, privacy: .public) to \(section.logString, privacy: .public)")
        appState.layoutStore.updateAllLayouts { layout in
            for app in newApps where layout.section(of: .app(app)) == nil {
                layout.move(.app(app), to: hiddenSection)
            }
        }
    }

    /// Changes the position of an item in the menu bar.
    private func place(_ item: MenuBarItem, at destination: MoveDestination) async throws {
        guard ProtectedFile.positions.isAccessible else {
            throw MoveError.noAccess
        }

        let positions = PositionStore.load()
        let keys = positionKeys(of: item, in: positions)
        let (target, side): (MenuBarItem, ItemPositions.Side) = switch destination {
        case .leftOfItem(let target): (target, .left)
        case .rightOfItem(let target): (target, .right)
        }
        let drawn = itemCache.managedItems.filter(\.isOnScreen).sorted { $0.bounds.minX < $1.bounds.minX }
        let changes = positionKey(of: target, in: positions).flatMap { target in
            positions.moving(keys, to: side, of: target, drawn: drawn.compactMap { positionKey(of: $0, in: positions) })
        }
        guard let changes else {
            logger.error("Unknown position of \(item.description, privacy: .public) or its destination")
            // The order of hidden items is part of the layout.
            if item.isOnScreen, item.unit.flatMap(effectiveLayout.section(ofItem:)) == nil {
                throw MoveError.failed(item.displayName)
            }
            return
        }
        await relocate([item.unit?.appUnit ?? item.unit ?? .app(Constants.bundleIdentifier)]) {
            PositionStore.set(changes)
        }
    }

    /// Changes the positions of items while they're turned off, as macOS only
    /// looks at the position of an item when it appears.
    private func relocate(_ units: Set<HideUnit>, body: () -> Void) async {
        relocatedUnits.formUnion(units)
        knownStates.removeAll()
        updateVisibility()
        try? await Task.sleep(for: .milliseconds(300))
        while !switches.stoppingAgents.isEmpty {
            try? await Task.sleep(for: .milliseconds(50))
        }
        body()
        try? await Task.sleep(for: .milliseconds(100))
        relocatedUnits.subtract(units)
        updateVisibility()
    }

    /// Returns the key that macOS most likely uses for the position of an item.
    private func positionKey(of item: MenuBarItem, in positions: ItemPositions) -> String? {
        // Positions are close to the distance from the right end.
        let displayBounds = itemCache.displayID.map(CGDisplayBounds) ?? .zero
        let distance = displayBounds.maxX - item.bounds.maxX
        return positionKeys(of: item, in: positions).min { first, second in
            abs((positions.values[first] ?? 0) - distance) < abs((positions.values[second] ?? 0) - distance)
        }
    }

    /// Returns the keys that macOS may use for the position of an item.
    ///
    /// If an app has several items, macOS and the app don't agree on what to
    /// call them. But they do on their order.
    private func positionKeys(of item: MenuBarItem, in positions: ItemPositions) -> [String] {
        guard let unit = item.unit else {
            return positions.keys(for: .app(Constants.bundleIdentifier)).filter { $0.hasSuffix("::\(item.tag.title)") }
        }
        let keys = positions.keys(for: unit)
        guard case .item = unit else {
            return keys
        }
        return knownPositionKeys[item.tag].map { keys.contains($0) ? [$0] : [] } ?? []
    }

    /// Matches the items of apps that have several to the keys of their positions.
    private func updatePositionKeys() {
        let apps = Dictionary(grouping: itemCache.managedItems.filter { $0.unit != $0.unit?.appUnit }) { $0.unit?.appUnit }
        guard !isRearranging, apps.values.joined().contains(where: { knownPositionKeys[$0.tag] == nil }) else {
            return
        }
        let positions = PositionStore.load()
        for (app, items) in apps {
            guard let app, items.allSatisfy(\.isOnScreen) else {
                continue
            }
            let keys = positions.keys(for: app)
            if keys.count == items.count {
                for (item, key) in zip(items.sorted { $0.bounds.minX < $1.bounds.minX }, keys) {
                    knownPositionKeys[item.tag] = key
                }
            }
        }
    }
}

// MARK: - Dragging Items in the Menu Bar

extension MenuBarItemManager {
    /// Remembers the item that the user has started to drag.
    func handleDragStart(at point: CGPoint) {
        draggedItem = itemCache.managedItems
            .first { $0.isOnScreen && $0.unit?.isPinned == false && $0.bounds.contains(point) }
            .flatMap { item in
                iconItem.map { (item, item.bounds.midX < $0.bounds.midX) }
            }
    }

    /// Hides or shows the item that was dragged, if it was moved to the other
    /// side of the app's icon.
    func handleDragStop() {
        guard let (item, wasLeftOfIcon) = draggedItem else {
            return
        }
        draggedItem = nil
        let dropLocation = MouseHelpers.locationCoreGraphics
        Task {
            // macOS animates the item to its new position.
            try? await Task.sleep(for: .milliseconds(400))
            knownStates.removeAll()
            await cacheItems()
            guard let item = current(item), item.isOnScreen, let unit = item.unit, let icon = iconItem else {
                return
            }
            // macOS doesn't let go of an item next to the divider, so it ends up
            // where it was.
            let isBlocked = divider.position != nil && !wasLeftOfIcon && dropLocation.map { location in
                location.x < icon.bounds.minX && location.y < icon.bounds.maxY
            } == true
            let isLeftOfIcon = isBlocked || item.bounds.midX < icon.bounds.midX
            guard isLeftOfIcon != wasLeftOfIcon, (effectiveLayout.section(ofItem: unit) != nil) != isLeftOfIcon else {
                return
            }
            logger.debug("\(item.description, privacy: .public) was dragged across the icon")
            do {
                try await assign(item, to: isLeftOfIcon ? .hidden : .visible, at: isBlocked ? .leftOfItem(icon) : nil)
            } catch {
                logger.error("Error assigning item: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// The app's icon, or `nil` if it isn't visible.
    private var iconItem: MenuBarItem? {
        itemCache.managedItems.first { item in
            item.isOnScreen && item.tag.namespace == .ice && item.tag.title == ControlItem.Identifier.visible.rawValue
        }
    }
}

// MARK: - Activating Items

extension MenuBarItemManager {
    /// Clicks an item. If it's hidden, it is shown first, and hidden again later.
    func activate(_ item: MenuBarItem, with button: CGMouseButton = .left) async {
        // A menu can be opened without showing its item.
        if
            button == .left,
            let current = current(item), !current.isOnScreen, current.unit?.isPinned != true,
            let element = elements[item.tag],
            await Task.detached(operation: { !element.children.isEmpty && element.perform(kAXPressAction) }).value
        {
            logger.debug("Pressed \(item.description, privacy: .public) while it's hidden")
            return
        }
        rehideTask?.cancel() // It would hide this item as well.
        if let unit = item.unit, current(item)?.isOnScreen != true {
            logger.debug("Showing \(item.description, privacy: .public)")
            temporarilyShown.insert(unit)
            updateVisibility()
        }
        if await !waitUntilDrawn(item), overflowingTags.contains(item.tag) {
            await openArrow()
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
            !restriction.hiddenItems.isEmpty,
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

    /// A Boolean value that indicates whether Notification Center is open.
    private var isNotificationCenterOpen: Bool {
        WindowInfo.createWindows(option: .onScreen).contains { window in
            window.layer > kCGNormalWindowLevel &&
            window.owningApplication?.bundleIdentifier == "com.apple.notificationcenterui"
        }
    }

    /// Waits until an item is drawn and in its place, and the cache reflects that.
    private func waitUntilDrawn(_ item: MenuBarItem) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        var bounds: CGRect?
        while ContinuousClock.now < deadline {
            await cacheItems()
            if let current = current(item), current.isOnScreen {
                // It can't be clicked while it's still moving.
                if current.bounds == bounds {
                    return true
                }
                bounds = current.bounds
            }
            if overflowingTags.contains(item.tag) {
                return false
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// Clicks an item that is visible.
    private func press(_ item: MenuBarItem, with button: CGMouseButton) async {
        guard let item = current(item), let element = elements[item.tag] else {
            return
        }
        let isSystemItem = item.unit?.appUnit == nil
        let isHandled = await Task.detached {
            if button == .right {
                return element.actions.contains(kAXShowMenuAction) && element.perform(kAXShowMenuAction)
            }
            // Items without a menu often claim to have been pressed, but only
            // do something when they're clicked.
            return (isSystemItem || !element.children.isEmpty) && element.perform(kAXPressAction)
        }.value
        logger.debug("\(isHandled ? "Pressed" : "Clicking", privacy: .public) \(item.description, privacy: .public)")
        if isHandled {
            return
        }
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
            await closeArrow()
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

    // MARK: Overflow

    /// Opens the arrow that macOS adds if there isn't enough space, so that
    /// every item is visible.
    private func openArrow() async {
        for _ in 0..<2 {
            guard let arrowFrame else {
                return
            }
            hasOpenedArrow = true
            await click(at: arrowFrame.center)
            let deadline = ContinuousClock.now + .seconds(1.5)
            while ContinuousClock.now < deadline {
                await cacheItems()
                if overflowingTags.isEmpty {
                    try? await Task.sleep(for: .milliseconds(300)) // For the animation.
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        logger.error("Couldn't show the items that don't fit")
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
        await MenuBarItemClick.perform(at: point, button: button)
        appState?.hidEventManager.startAll()
    }
}
