import CoreGraphics
import Foundation
import Testing
@testable import MeltCore

private let melt = "dev.melt"
private let a = HideUnit.app("a"), b = HideUnit.app("b"), c = HideUnit.app("c")
private let battery = HideUnit.system(.battery)

@Suite struct HideUnitTests {
    @Test(arguments: [a, battery, .app("com.example:odd"), .item(bundleID: "a", title: "x:1")])
    func roundTrips(_ unit: HideUnit) throws {
        #expect(HideUnit(unit.description) == unit)
        let data = try JSONEncoder().encode([unit])
        #expect(try JSONDecoder().decode([HideUnit].self, from: data) == [unit])
    }

    @Test(arguments: ["", "app:", "system:nope", "other:x", "app", "item:a", "item:a:"])
    func rejectsInvalid(_ string: String) {
        #expect(HideUnit(string) == nil)
    }

    /// Identifiers and raw values observed on macOS 27.0.
    @Test func systemItemsMatchObservedIdentifiers() {
        #expect(SystemItem(accessibilityIdentifier: "com.apple.menuextra.battery")?.rawValue == 0)
        #expect(SystemItem(accessibilityIdentifier: "com.apple.menuextra.clock")?.rawValue == 2)
        #expect(SystemItem(accessibilityIdentifier: "com.apple.menuextra.wifi")?.rawValue == 6)
        #expect(SystemItem(accessibilityIdentifier: "com.apple.menuextra.controlcenter")?.rawValue == 8)
        #expect(SystemItem(accessibilityIdentifier: "com.apple.menuextra.other") == nil)
    }
}

@Suite struct SectionLayoutTests {
    @Test func unlistedUnitsAreVisible() {
        #expect(SectionLayout().section(of: a) == nil)
    }

    @Test func moveKeepsUnitInExactlyOneSection() {
        var layout = SectionLayout(hidden: [a, b])
        layout.move(a, to: .alwaysHidden)
        #expect(layout.hidden == [b])
        #expect(layout.alwaysHidden == [a])
        layout.move(a, to: nil)
        #expect(layout.section(of: a) == nil)
    }

    @Test func moveBeforeSuccessor() {
        var layout = SectionLayout(hidden: [a, b, c])
        layout.move(c, to: .hidden, before: a)
        #expect(layout.hidden == [c, a, b])
        layout.move(c, to: .hidden)
        #expect(layout.hidden == [a, b, c])
        layout.move(a, to: .hidden, before: a)
        #expect(layout.hidden == [a, b, c])
    }

    @Test func decodingRemovesDuplicates() throws {
        let json = #"{"hidden":["app:a","app:a"],"alwaysHidden":["app:a","app:b"]}"#
        let layout = try JSONDecoder().decode(SectionLayout.self, from: Data(json.utf8))
        #expect(layout == SectionLayout(hidden: [a], alwaysHidden: [b]))
    }
}

@Suite struct VisibilityPlanTests {
    private func plan(
        _ layout: SectionLayout,
        revealed: Set<HiddenSection> = [],
        exempt: Set<HideUnit> = [],
        running: Set<String> = ["a", "b", "c", melt]
    ) -> VisibilityPlan? {
        VisibilityPlan(.init(
            layout: layout,
            revealedSections: revealed,
            exemptUnits: exempt,
            runningBundleIDs: running,
            ownBundleID: melt
        ))
    }

    @Test func nothingToHideMeansNoRestriction() {
        #expect(plan(SectionLayout()) == nil)
        #expect(plan(SectionLayout(hidden: [a]), revealed: [.hidden]) == nil)
        #expect(plan(SectionLayout(hidden: [a]), exempt: [a]) == nil)
        #expect(plan(SectionLayout(hidden: [.app("notRunning")])) == nil)
    }

    @Test func allowsEverythingExceptHidden() throws {
        let plan = try #require(plan(SectionLayout(hidden: [a, battery])))
        #expect(!plan.allowedBundleIDs.contains("a"))
        #expect(plan.allowedBundleIDs.isSuperset(of: ["b", "c", melt]))
        #expect(plan.allowedSystemItems == Set(SystemItem.allCases.filter(\.isRestrictable)).subtracting([.battery]))
    }

    @Test func revealingHiddenKeepsAlwaysHiddenConcealed() throws {
        let layout = SectionLayout(hidden: [a], alwaysHidden: [b])
        #expect(try #require(plan(layout, revealed: [.hidden])).concealed == [b])
        #expect(plan(layout, revealed: [.hidden, .alwaysHidden]) == nil)
    }

    @Test func neverHidesItselfOrSystemHosts() {
        let hosts = SystemItem.hostBundleIDs.map { HideUnit.app($0) }
        let layout = SectionLayout(hidden: [.app(melt)] + hosts)
        #expect(plan(layout, running: SystemItem.hostBundleIDs.union([melt])) == nil)
    }

    @Test func updatesOnlyWhenTheBarWouldChange() throws {
        let layout = SectionLayout(hidden: [a])
        let current = try #require(plan(layout))
        #expect(current.requiresUpdate(from: nil))
        #expect(!current.requiresUpdate(from: current))
        // An allowed app quit: nothing to redraw.
        #expect(try !#require(plan(layout, running: ["a", "b", melt])).requiresUpdate(from: current))
        // A new app launched: it has to be allowed, or it'd be invisible.
        #expect(try #require(plan(layout, running: ["a", "b", "c", "new", melt])).requiresUpdate(from: current))
        #expect(try #require(plan(SectionLayout(hidden: [b]))).requiresUpdate(from: current))
    }
}

@Suite struct ProfileTests {
    @Test func lastProfileCannotBeRemoved() {
        var library = ProfileLibrary()
        library.remove(library.selectedID)
        #expect(library.profiles.count == 1)
    }

    @Test func removingSelectedSelectsAnother() {
        var library = ProfileLibrary()
        let first = library.selectedID
        let work = library.add(name: "Work")
        library.select(work.id)
        library.remove(work.id)
        #expect(library.selectedID == first)
    }

    @Test func overrideDoesNotChangeSelection() {
        var library = ProfileLibrary()
        let work = library.add(name: "Work")
        #expect(library.effectiveProfile(override: work.id).name == "Work")
        #expect(library.effectiveProfile(override: nil).name == "Default")
        #expect(library.effectiveProfile(override: UUID()).name == "Default")
    }

    @Test func namesStayUnique() {
        var library = ProfileLibrary()
        #expect(library.add(name: "default").name == "default 2")
        #expect(library.add(name: " ").name == "Profile")
    }

    @Test func decodingRepairsInvalidFiles() throws {
        let empty = #"{"profiles":[],"selectedID":"\#(UUID())"}"#
        #expect(try JSONDecoder().decode(ProfileLibrary.self, from: Data(empty.utf8)).profiles.count == 1)
        let library = ProfileLibrary(layout: SectionLayout(hidden: [a]))
        let data = try JSONEncoder().encode(library)
        #expect(try JSONDecoder().decode(ProfileLibrary.self, from: data) == library)
    }
}

@Suite struct TriggerTests {
    @Test func timeRangesCanSpanMidnight() {
        let night = Trigger.Condition.timeOfDay(start: 22 * 60, end: 6 * 60)
        #expect(TriggerEnvironment(minuteOfDay: 23 * 60).satisfies(night))
        #expect(TriggerEnvironment(minuteOfDay: 60).satisfies(night))
        #expect(!TriggerEnvironment(minuteOfDay: 12 * 60).satisfies(night))
        let day = Trigger.Condition.timeOfDay(start: 9 * 60, end: 17 * 60)
        #expect(TriggerEnvironment(minuteOfDay: 9 * 60).satisfies(day))
        #expect(!TriggerEnvironment(minuteOfDay: 17 * 60).satisfies(day))
    }

    @Test func desktopMacsNeverMatchBatteryLevel() {
        #expect(!TriggerEnvironment(batteryPercent: nil).satisfies(.batteryBelow(percent: 100)))
        #expect(TriggerEnvironment(batteryPercent: 19).satisfies(.batteryBelow(percent: 20)))
    }

    @Test func outcomeCombinesActiveTriggers() {
        let first = UUID(), second = UUID()
        let outcome = TriggerOutcome(
            triggers: [
                Trigger(condition: .onBattery, action: .showItems([battery])),
                Trigger(condition: .appRunning(bundleID: "a"), action: .showItems([a])),
                Trigger(isEnabled: false, condition: .onBattery, action: .showItems([b])),
                Trigger(condition: .appRunning(bundleID: "gone"), action: .showItems([c])),
                Trigger(condition: .onBattery, action: .useProfile(first)),
                Trigger(condition: .onBattery, action: .useProfile(second)),
            ],
            environment: TriggerEnvironment(runningBundleIDs: ["a"], isOnBattery: true)
        )
        #expect(outcome.shownUnits == [battery, a])
        #expect(outcome.profileID == first)
    }
}

@Suite struct DrawnItemsTests {
    private func rect(_ x: CGFloat, _ width: CGFloat = 30) -> CGRect {
        CGRect(x: x, y: 0, width: width, height: 24)
    }

    @Test func staleFrameOfHiddenItemIsNotDrawn() {
        #expect(DrawnItems.match(reported: [rect(982, 46)], drawn: []) == [nil])
    }

    @Test func equalCountsMatchInOrderDespiteStaleFrames() {
        let result = DrawnItems.match(reported: [rect(500), rect(400)], drawn: [rect(700), rect(800)])
        #expect(result == [rect(800), rect(700)])
    }

    @Test func partiallyDrawnItemsMatchByOverlap() {
        let result = DrawnItems.match(reported: [rect(400), rect(500)], drawn: [rect(501)])
        #expect(result == [nil, rect(501)])
    }
}

// MARK: - Dividers

@Suite struct DividerMetricsTests {
    /// macOS 27.0 ignores items wider than half of the display, including 16
    /// points of padding.
    @Test(arguments: [[1512], [1280], [1512, 3840], [5120, 1470], [6016], [800]] as [[CGFloat]])
    func fillsEveryDisplay(_ widths: [CGFloat]) {
        let metrics = DividerMetrics(displayWidths: widths)
        #expect(metrics.length + 16 < widths.min()! / 2)
        #expect(CGFloat(metrics.count) * (metrics.length + 16) >= widths.max()!)
    }
}

@Suite struct SingleItemTests {
    private let one = HideUnit.item(bundleID: "a", title: "1"), two = HideUnit.item(bundleID: "a", title: "2")

    @Test func itemFollowsItsApp() {
        let layout = SectionLayout(hidden: [a])
        #expect(layout.section(ofItem: one) == .hidden)
        #expect(layout.section(ofItem: b) == nil)
    }

    @Test func splitKeepsPosition() {
        var layout = SectionLayout(hidden: [b, a, c])
        layout.split(app: "a", into: [one, two])
        #expect(layout.hidden == [b, one, two, c])
        layout.move(one, to: nil)
        #expect(layout.section(ofItem: one) == nil)
        #expect(layout.section(ofItem: two) == .hidden)
    }

    @Test func splitOfUnknownAppDoesNothing() {
        var layout = SectionLayout(hidden: [b])
        layout.split(app: "a", into: [one])
        #expect(layout.hidden == [b])
    }
}

@Suite struct ConcealedUnitsTests {
    private let item = HideUnit.item(bundleID: "a", title: "1")

    @Test func sectionsAreRevealedSeparately() {
        let layout = SectionLayout(hidden: [a, battery], alwaysHidden: [b])
        #expect(layout.concealedUnits(revealing: []) == [a, battery, b])
        #expect(layout.concealedUnits(revealing: [.hidden]) == [b])
        #expect(layout.concealedUnits(revealing: [.hidden, .alwaysHidden]).isEmpty)
    }

    @Test func shownItemKeepsItsAppVisible() {
        #expect(SectionLayout(hidden: [a, b]).concealedUnits(revealing: [], showing: [item]) == [b])
        #expect(SectionLayout(hidden: [item, b]).concealedUnits(revealing: [], showing: [a]) == [b])
    }
}

@Suite struct AllowListTests {
    private func entry(_ isAllowed: Bool, locations: [[String: Any]] = []) -> [String: Any] {
        ["isAllowed": isAllowed, "location": ["somethingNew": 1], "menuItemLocations": locations]
    }

    private func bundle(_ id: String) -> [String: Any] { ["bundle": ["_0": id]] }

    private func list(_ contents: [Any]) throws -> AllowList {
        try #require(AllowList(data: PropertyListSerialization.data(fromPropertyList: contents, format: .binary, options: 0)))
    }

    @Test func onlyChangesWhetherItIsAllowed() throws {
        let other: [String: Any] = ["adhocBinary": ["_0": ["relative": "file:///tmp/X.app/Contents/MacOS/X"]]]
        var list = try list([bundle("a"), entry(true, locations: [bundle("a")]), other, entry(true)])
        list.setAllowed(false, for: "a")
        list.setAllowed(false, for: "missing")
        #expect(list.isAllowed("a") == false)
        #expect(list.isAllowed("missing") == nil)

        let result = try PropertyListSerialization.propertyList(from: list.encoded(), format: nil) as? NSArray
        #expect(result == [bundle("a"), entry(false, locations: [bundle("a")]), other, entry(true)] as NSArray)
    }

    @Test func findsHelpersUnlessTheyHaveTheirOwnEntry() throws {
        let helper = AllowList.App(bundleID: "a.helper")
        let shared = entry(true, locations: [bundle("a"), bundle("a.helper")])
        let own = entry(true, locations: [bundle("a.helper")])
        #expect(try list([bundle("a"), shared]).entries(for: helper) == ["a"])
        #expect(try list([bundle("a"), shared, bundle("a.helper"), own]).entries(for: helper) == ["a.helper"])
        #expect(try list([bundle("a"), shared]).entries(for: .init(bundleID: "b")).isEmpty)
    }

    @Test func findsUnsignedAppsByPath() throws {
        let url = "file:///tmp/My%20App.app/Contents/MacOS/X"
        let binary = ["adhocBinary": ["_0": ["relative": url]]]
        for key in [binary, bundle("x")] {
            let list = try list([key, entry(false, locations: [binary])])
            #expect(list.entries(for: .init(bundleID: "x", path: "/tmp/My App.app")).count == 1)
            // It doesn't control a copy of the app.
            #expect(list.entries(for: .init(bundleID: "x", path: "/tmp/My")).isEmpty)
        }
        #expect(try list([binary, entry(false)]).isAllowed(url) == false)
    }

    @Test func toleratesUnknownContents() throws {
        for contents in [[], ["odd"], [1, 2, 3], [["bundle": "x"], ["isAllowed": "maybe"]]] as [[Any]] {
            var list = try list(contents)
            list.setAllowed(false, for: "x")
            #expect(list.isAllowed("x") == nil)
            #expect(list.entries(for: .init(bundleID: "x")).isEmpty)
        }
    }
}

@Suite struct SwitchJournalTests {
    private let wifi = PreferenceSwitch(unit: .system(.wifi))!

    @Test func restoresWhatItChanged() {
        var journal = SwitchJournal()
        let hide = journal.update(hiding: ["a"], preferences: [wifi], isAllowed: { _ in true }, value: { _ in nil })
        #expect(hide.entriesToHide == ["a"] && hide.preferencesToHide == [wifi])

        let again = journal.update(hiding: ["a"], preferences: [wifi], isAllowed: { _ in false }, value: { _ in 8 })
        #expect(again.isEmpty)

        let show = journal.update(hiding: [], preferences: [], isAllowed: { _ in false }, value: { _ in 8 })
        #expect(show.entriesToShow == ["a"] && show.preferencesToRestore == [wifi: PreferenceSwitch.missing])
        #expect(journal == SwitchJournal())
    }

    @Test func leavesWhatTheUserTurnedOff() {
        var journal = SwitchJournal()
        #expect(journal.update(hiding: ["a"], preferences: [wifi], isAllowed: { _ in false }, value: { _ in 8 }).isEmpty)
        #expect(journal.update(hiding: [], preferences: [], isAllowed: { _ in false }, value: { _ in 8 }).isEmpty)
    }

    @Test func leavesWhatTheUserTurnedOn() {
        var journal = SwitchJournal()
        _ = journal.update(hiding: ["a"], preferences: [wifi], isAllowed: { _ in true }, value: { _ in 2 })
        #expect(journal.update(hiding: ["a"], preferences: [wifi], isAllowed: { _ in true }, value: { _ in 2 }).isEmpty)
        #expect(journal.update(hiding: [], preferences: [], isAllowed: { _ in true }, value: { _ in 18 }).isEmpty)
    }

    @Test func hidesVisibleItemsAgainAfterForgettingThem() {
        var journal = SwitchJournal()
        _ = journal.update(hiding: ["a", "b"], preferences: [wifi], isAllowed: { _ in true }, value: { _ in 2 })
        journal.forgetVisibleItems(isAllowed: { $0 == "a" }, value: { _ in 2 })
        #expect(journal.entries == ["b"] && journal.preferences.isEmpty)
    }

    @Test func identifiersAreUnique() {
        #expect(Set(PreferenceSwitch.all.map(\.id)).count == PreferenceSwitch.all.count)
        #expect(PreferenceSwitch(unit: .system(.clock)) == nil)
        #expect(PreferenceSwitch(unit: a) == nil)
    }
}

@Suite struct ItemPositionsTests {
    @Test func findsKeysFromLeftToRight() {
        let positions = ItemPositions(["status:a::Item-0": 10, "status:a::Item-1": 20, "status:ab::Item-0": 5, "module:Battery": 3])
        #expect(positions.keys(for: a) == ["status:a::Item-1", "status:a::Item-0"])
        #expect(positions.keys(for: battery) == ["module:Battery"])
        #expect(positions.keys(for: b).isEmpty)
    }

    @Test func placesItemsNextToOthers() {
        let positions = ItemPositions(["x": 50, "left": 30, "right": 10])
        let drawn = ["x", "left", "right"]
        #expect(positions.moving(["x"], to: .left, of: "right", drawn: drawn) == ["x": 20])
        #expect(positions.moving(["x"], to: .right, of: "left", drawn: drawn) == ["x": 20])
        #expect(positions.moving(["x"], to: .left, of: "left", drawn: drawn) == ["x": 40])
        #expect(positions.moving(["x"], to: .right, of: "right", drawn: drawn) == ["x": 5])
        #expect(positions.moving(["x"], to: .left, of: "missing", drawn: drawn) == nil)
    }

    @Test func makesRoomBetweenItemsAtTheSamePosition() {
        let positions = ItemPositions(["a": 40, "b": 30, "c": 30, "x": 5])
        let result = positions.moving(["x"], to: .left, of: "b", drawn: ["a", "c", "b", "x"])
        #expect(result == ["a": 60, "c": 50, "x": 40])
    }

    @Test func separatesItemsFromOthers() {
        let positions = ItemPositions(["a": 50, "b": 30, "c": 10, "Melt.Divider.0": 99])
        #expect(positions.position(separating: ["a"]) == 40)
        #expect(positions.position(separating: ["b"]) == nil)
        #expect(positions.positions(leftOfOthers: ["c", "b"]) == ["c": 60, "b": 70])
    }
}
