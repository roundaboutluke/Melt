//
//  ItemPositions.swift
//  MeltCore
//

/// The positions that macOS remembers for menu bar items.
///
/// A position is roughly the distance from the right end of the menu bar, so
/// larger ones are further to the left. macOS only looks at it when an item
/// appears, which is why an item has to be turned off to move it this way.
public struct ItemPositions: Hashable, Sendable {
    /// The positions, by the names that macOS uses for the items.
    public private(set) var values: [String: Double]

    /// The prefix of the names of the divider's own items, whose positions are
    /// based on those of the others.
    public static let dividerPrefix = "Melt.Divider."

    /// Creates an instance with the given positions.
    public init(_ values: [String: Double]) {
        self.values = values
    }

    /// The keys that may belong to a unit, from left to right.
    ///
    /// The items of an app are told apart by a name that only the app knows,
    /// so this may include items that don't exist anymore.
    public func keys(for unit: HideUnit) -> [String] {
        let keys = switch unit {
        case .system(let item):
            values.keys.filter { $0 == "module:\(item.moduleName)" }
        case .app(let bundleID), .item(let bundleID, _):
            values.keys.filter { $0.hasPrefix("status:\(bundleID)::") }
        }
        return keys.sorted { (values[$0] ?? 0, $0) > (values[$1] ?? 0, $1) }
    }

    /// A side of an item.
    public enum Side: Sendable {
        case left
        case right
    }

    /// Returns the positions to change to move an item next to another one.
    ///
    /// - Parameters:
    ///   - keys: The keys that may belong to the item to move.
    ///   - side: The side of the other item to move it to.
    ///   - target: The key of the other item.
    ///   - drawn: The keys of the items in the menu bar, from left to right.
    ///     Several items can have the same position, so this is needed to tell
    ///     their order.
    public func moving(_ keys: [String], to side: Side, of target: String, drawn: [String]) -> [String: Double]? {
        var order = values.keys
            .filter { !keys.contains($0) && !$0.contains(Self.dividerPrefix) }
            .sorted { first, second in
                let (firstValue, secondValue) = (values[first] ?? 0, values[second] ?? 0)
                if firstValue != secondValue {
                    return firstValue > secondValue
                }
                if let firstIndex = drawn.firstIndex(of: first), let secondIndex = drawn.firstIndex(of: second) {
                    return firstIndex < secondIndex
                }
                return first < second
            }
        guard !keys.isEmpty, let targetIndex = order.firstIndex(of: target) else {
            return nil
        }
        let index = side == .left ? targetIndex : targetIndex + 1
        let right = order.indices.contains(index) ? values[order[index]] ?? 0 : 0

        // Make room if there is none.
        let minimumGap = 1.0
        var result = [String: Double]()
        order.removeSubrange(index...)
        let gap = order.last.flatMap { values[$0] }.map { $0 - right } ?? 20
        if gap < minimumGap {
            for key in order {
                result[key] = (values[key] ?? 0) + 20
            }
        }
        for key in keys {
            result[key] = right + (gap < minimumGap ? gap + 20 : gap) / 2
        }
        return result
    }

    /// Returns a position that has the given items to the left of it, and all
    /// others to the right, or `nil` if they aren't in order.
    public func position(separating keys: Set<String>) -> Double? {
        let others = others(keys).max() ?? 0
        guard let first = keys.compactMap({ values[$0] }).min(), first > others else {
            return nil
        }
        return (first + others) / 2
    }

    /// Returns positions to the left of all other items.
    ///
    /// - Parameter keys: The keys of the items to move, from right to left.
    public func positions(leftOfOthers keys: [String]) -> [String: Double] {
        let others = others(Set(keys)).max() ?? 0
        return Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, others + 10 * Double($0 + 1)) })
    }

    /// Returns the positions of all items except for the given ones.
    private func others(_ keys: Set<String>) -> Dictionary<String, Double>.Values {
        values.filter { !keys.contains($0.key) && !$0.key.contains(Self.dividerPrefix) }.values
    }
}
