//
//  DividerMetrics.swift
//  MeltCore
//

import CoreGraphics

/// The size of the blank items that push other items out of the menu bar.
///
/// macOS fills the menu bar from right to left. Once an item doesn't fit, it
/// leaves out that item and everything to the left of it. So to hide items, put
/// blank ones next to them that are too wide to fit.
///
/// There is a catch, which is why doing this with a single, huge item no longer
/// works in macOS 27: an item that is wider than half of the display is ignored
/// altogether, and the ones to the left of it stay. Instead, there have to be
/// enough smaller ones to fill the whole menu bar.
public struct DividerMetrics: Hashable, Sendable {
    /// The space that macOS adds to the length of an item.
    private static let padding: CGFloat = 16
    private static let tolerance: CGFloat = 4

    /// The length of each item.
    public let length: CGFloat
    /// The number of items.
    public let count: Int

    /// - Parameter displayWidths: The widths of all displays. An item has the
    ///   same length on each of them.
    public init(displayWidths: [CGFloat]) {
        let narrowest = displayWidths.min() ?? 1512
        let widest = displayWidths.max() ?? 1512
        self.length = max(100, (narrowest / 2).rounded(.down) - Self.padding - Self.tolerance)
        self.count = Int((widest / (length + Self.padding)).rounded(.up))
    }
}
