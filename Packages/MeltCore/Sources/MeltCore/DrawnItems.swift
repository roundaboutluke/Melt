//
//  DrawnItems.swift
//  MeltCore
//

import CoreGraphics

/// Matches the items an app says it has against the items that macOS draws.
///
/// While an item is hidden, its app keeps reporting the last frame it had, so
/// the app's own answer can't be used to tell whether the item is visible.
public enum DrawnItems {
    /// Returns, for each of an app's reported frames, the frame macOS draws it
    /// at, or `nil` if it isn't drawn.
    ///
    /// - Parameters:
    ///   - reported: The frames the app reports for its items.
    ///   - drawn: The frames that macOS draws for that same app.
    public static func match(reported: [CGRect], drawn: [CGRect]) -> [CGRect?] {
        // The common case. All of an app's items are hidden and shown together,
        // so equal counts means they correspond in order, even if the reported
        // frames are out of date.
        if reported.count == drawn.count {
            let reportedOrder = reported.indices.sorted { reported[$0].minX < reported[$1].minX }
            let drawnSorted = drawn.sorted { $0.minX < $1.minX }
            var result = [CGRect?](repeating: nil, count: reported.count)
            for (index, frame) in zip(reportedOrder, drawnSorted) {
                result[index] = frame
            }
            return result
        }
        // Otherwise some items didn't fit. Pair up the ones that overlap, each
        // drawn frame being used at most once.
        var remaining = drawn
        return reported.map { frame in
            let best = remaining.indices
                .map { (index: $0, overlap: overlap(frame, remaining[$0])) }
                .max { $0.overlap < $1.overlap }
            guard let best, best.overlap > min(frame.width, remaining[best.index].width) / 2 else {
                return nil
            }
            return remaining.remove(at: best.index)
        }
    }

    private static func overlap(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        max(0, min(lhs.maxX, rhs.maxX) - max(lhs.minX, rhs.minX))
    }
}
