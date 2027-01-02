//
//  DividerMetrics.swift
//  MeltCore
//

import CoreGraphics

/// The size of the blank items that push other items out of the menu bar.
///
/// If an item doesn't fit in the menu bar, macOS hides it, along with everything
/// to the left of it. But since macOS 27, it ignores items that are wider than
/// half of the display, so it takes several of them to fill the menu bar.
public struct DividerMetrics: Hashable, Sendable {
    /// The space that macOS adds to the length of an item.
    private static let padding: CGFloat = 16

    /// The space to leave below the maximum width of an item.
    private static let tolerance: CGFloat = 4

    /// The length of each item.
    public let length: CGFloat

    /// The number of items.
    public let count: Int

    /// Creates the metrics for the connected displays.
    ///
    /// - Parameter displayWidths: The widths of all displays. An item has the
    ///   same length on each of them.
    public init(displayWidths: [CGFloat]) {
        let narrowest = displayWidths.min() ?? 1512
        let widest = displayWidths.max() ?? 1512
        self.length = max(100, (narrowest / 2).rounded(.down) - Self.padding - Self.tolerance)
        self.count = Int((widest / (length + Self.padding)).rounded(.up))
    }
}
