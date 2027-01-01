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
        #expect(SystemItem(accessibilityIdentifier: "com.apple.menuextra.focus") == nil)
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
        #expect(plan.allowedSystemItems == Set(SystemItem.allCases).subtracting([.battery]))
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

@Suite struct ArrangementTests {
    private func apply(_ moves: [Arrangement.Move<String>], to order: [String]) -> [String] {
        moves.reduce(into: order) { order, move in
            order.removeAll { $0 == move.id }
            switch move.destination {
            case .before(let other): order.insert(move.id, at: order.firstIndex(of: other)!)
            case .after(let other): order.insert(move.id, at: order.firstIndex(of: other)! + 1)
            }
        }
    }

    private func items(_ text: String) -> [(id: String, rank: Int)] {
        // "a2 b0": item "a" has rank 2, item "b" has rank 0.
        text.split(separator: " ").map { (String($0.dropLast()), Int(String($0.last!))!) }
    }

    @Test func sortedItemsStay() {
        #expect(Arrangement.moves(sorting: items("a0 b0 c1 d2 e2")).isEmpty)
        #expect(Arrangement.moves(sorting: items("")).isEmpty)
    }

    @Test func movesAsLittleAsPossible() {
        // Hiding one item in the middle only takes moving that item.
        let moves = Arrangement.moves(sorting: items("a1 b2 c2 d1 e2 f2"))
        #expect(moves == [.init(id: "d", destination: .before("b"))])
    }

    @Test func showsItemNextToVisibleItems() {
        let moves = Arrangement.moves(sorting: items("a2 b1 c1 d2 e2"))
        #expect(apply(moves, to: ["a", "b", "c", "d", "e"]) == ["b", "c", "a", "d", "e"])
    }

    @Test func neverMovesPinnedItems() {
        let moves = Arrangement.moves(sorting: items("a2 b2 c2 p1 q2"), pinned: ["p", "q"])
        #expect(!moves.contains { ["p", "q"].contains($0.id) })
    }

    @Test func keepsOrderOfItemsThatMoveTogether() {
        let order = items("v2 w2 x2 a1 b1")
        #expect(apply(Arrangement.moves(sorting: order), to: order.map(\.id)) == ["a", "b", "v", "w", "x"])
    }

    /// Every possible arrangement of five items ends up sorted.
    @Test func sortsEverything() {
        for code in 0..<243 {
            let ranks = (0..<5).map { code / Int(pow(3, Double($0))) % 3 }
            let order = zip(["a", "b", "c", "d", "e"], ranks).map { (id: $0, rank: $1) }
            let rank = Dictionary(uniqueKeysWithValues: order.map { ($0.id, $0.rank) })
            let result = apply(Arrangement.moves(sorting: order), to: order.map(\.id)).map { rank[$0]! }
            #expect(result == result.sorted(), "\(ranks)")
        }
    }
}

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
