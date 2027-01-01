//
//  MenuBarItemTag.swift
//  Ice
//

import CoreGraphics
import Foundation

// MARK: - MenuBarItemTag

/// An identifier for a menu bar item.
struct MenuBarItemTag: Hashable, CustomStringConvertible {
    /// The namespace of the item identified by this tag.
    let namespace: Namespace

    /// The title of the item identified by this tag.
    let title: String

    /// A textual representation of the tag.
    var description: String {
        var result = String(describing: namespace)
        if !title.isEmpty {
            result.append(":\(title)")
        }
        return result
    }

    /// Creates a tag from its textual representation.
    init?(_ description: String) {
        let parts = description.split(separator: ":", maxSplits: 1).map(String.init)
        guard let namespace = parts.first else {
            return nil
        }
        self.init(namespace: .string(namespace), title: parts.count > 1 ? parts[1] : "")
    }

    /// Creates a tag with the given namespace and title.
    init(namespace: Namespace, title: String) {
        self.namespace = namespace
        self.title = title
    }
}

// MARK: MenuBarItemTag Constants

extension MenuBarItemTag {
    /// The tag for the app's own icon.
    static let visibleControlItem = MenuBarItemTag(namespace: .ice, title: ControlItem.Identifier.visible.rawValue)
}

// MARK: - MenuBarItemTag.Namespace

extension MenuBarItemTag {
    /// A type that represents a menu bar item namespace.
    enum Namespace: Hashable, CustomStringConvertible {
        /// The `null` namespace.
        case null
        /// A namespace represented by a string.
        case string(String)

        /// A textual representation of the namespace.
        var description: String {
            switch self {
            case .null: "null"
            case .string(let string): string
            }
        }

        /// Creates a namespace with the given optional value.
        ///
        /// - Parameter value: An optional value for the namespace.
        ///
        /// - Returns: A namespace represented by a string when `value`
        ///   is not `nil`. Otherwise, the `null` namespace.
        static func optional(_ value: String?) -> Namespace {
            value.map { .string($0) } ?? .null
        }
    }
}

// MARK: MenuBarItemTag.Namespace Constants
extension MenuBarItemTag.Namespace {
    /// The namespace for this app.
    static let ice = string(Constants.bundleIdentifier)

    /// The namespace for Apple's own items, which MenuBarAgent hosts.
    static let menuBarAgent = string(MenuBarReader.agentBundleID)
}
