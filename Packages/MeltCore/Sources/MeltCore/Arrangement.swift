//
//  Arrangement.swift
//  MeltCore
//

/// Works out how to sort the menu bar with as few moves as possible.
///
/// Items are hidden by a divider, which hides everything to its left. So the
/// always-hidden items have to come first, followed by the hidden items, and
/// then the visible ones. Every move is a simulated drag that interrupts the
/// user, which makes it worth finding the smallest number of them.
public enum Arrangement {
    public enum Destination<ID: Hashable & Sendable>: Hashable, Sendable {
        /// Directly to the left of another item.
        case before(ID)
        /// Directly to the right of another item.
        case after(ID)
    }

    public struct Move<ID: Hashable & Sendable>: Hashable, Sendable {
        /// The item to move.
        public let id: ID
        /// Where to move it.
        public let destination: Destination<ID>
    }

    /// Returns the moves that sort the items by rank, to be made in order.
    ///
    /// - Parameters:
    ///   - items: The items from left to right, with their ranks.
    ///   - pinned: Items that macOS doesn't allow to be moved.
    public static func moves<ID>(
        sorting items: [(id: ID, rank: Int)],
        pinned: Set<ID> = []
    ) -> [Move<ID>] {
        let kept = itemsToKeep(items, pinned: pinned)
        let highestRank = items.map(\.rank).max() ?? 0
        var current = items
        var placed = kept
        var moves = [Move<ID>]()

        // Items are added at the end of their section, or at the start of the
        // last one, which is where they're next to the others. This sequence
        // keeps the order of items that move together.
        let moving = items.filter { !kept.contains($0.id) }
        let sequence = moving.filter { $0.rank < highestRank } + moving.filter { $0.rank == highestRank }.reversed()
        for item in sequence {
            var others = current.filter { $0.id != item.id }
            // Only items that are in their final position can serve as a target.
            let successor = others.firstIndex { other in
                placed.contains(other.id) &&
                (other.rank > item.rank || (other.rank == item.rank && item.rank == highestRank))
            }
            let predecessor = others.lastIndex { placed.contains($0.id) && $0.rank <= item.rank }
            if let successor {
                moves.append(Move(id: item.id, destination: .before(others[successor].id)))
                others.insert(item, at: successor)
            } else if let predecessor {
                moves.append(Move(id: item.id, destination: .after(others[predecessor].id)))
                others.insert(item, at: predecessor + 1)
            } else {
                continue
            }
            current = others
            placed.insert(item.id)
        }
        return moves
    }

    /// Returns the largest group of items that are already in order.
    private static func itemsToKeep<ID: Hashable>(_ items: [(id: ID, rank: Int)], pinned: Set<ID>) -> Set<ID> {
        // The longest non-decreasing subsequence, in which pinned items count
        // for more than all others combined.
        let weights = items.map { pinned.contains($0.id) ? items.count + 1 : 1 }
        var best = weights
        var previous = [Int?](repeating: nil, count: items.count)
        for index in items.indices {
            for other in items.indices.prefix(index) where items[other].rank <= items[index].rank {
                // Prefer later items on a tie, so that the ones next to each other stay.
                if best[other] + weights[index] >= best[index], best[other] + weights[index] > weights[index] {
                    best[index] = best[other] + weights[index]
                    previous[index] = other
                }
            }
        }
        var kept = Set<ID>()
        var next = best.indices.max { best[$0] < best[$1] }
        while let index = next {
            kept.insert(items[index].id)
            next = previous[index]
        }
        return kept
    }
}
