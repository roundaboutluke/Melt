//
//  AllowList.swift
//  MeltCore
//

import Foundation

/// The list behind "Allow in the Menu Bar" in System Settings.
///
/// It's an array that alternates between keys and entries:
///
///     {bundle: {_0: "com.example.app"}}
///     {isAllowed: true, location: {…}, menuItemLocations: [{bundle: {_0: "com.example.helper"}}]}
///
/// Apps without a proper signature are identified by the path of their
/// executable, as `{adhocBinary: {_0: {relative: "file:///…"}}}`.
///
/// macOS creates the entries itself, and ignores any that it didn't. So this
/// only ever changes `isAllowed`, and leaves everything else untouched.
public struct AllowList {
    /// An app to look for in the list.
    public struct App: Hashable, Sendable {
        public let bundleID: String
        /// The path of the app's bundle.
        public let path: String?

        public init(bundleID: String, path: String? = nil) {
            self.bundleID = bundleID
            self.path = path
        }

        fileprivate func matches(_ identifier: String) -> Bool {
            if identifier == bundleID {
                return true
            }
            guard let path, let url = URL(string: identifier), url.isFileURL else {
                return false
            }
            return url.path(percentEncoded: false).hasPrefix(path + "/")
        }
    }

    private var list: [Any]

    public init?(data: Data) {
        guard let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any] else {
            return nil
        }
        self.list = list
    }

    public func encoded() throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
    }

    /// The indices of the entries. The key of each is right in front of it.
    private var entryIndices: StrideTo<Int> {
        stride(from: 1, to: list.count, by: 2)
    }

    /// The identifiers of the entries that control an app's items.
    ///
    /// macOS goes by the locations of an entry. They can include helpers that
    /// belong to the app, but not the app itself if it has been moved since.
    /// An app that has an entry of its own is only controlled by that one.
    public func entries(for app: App) -> Set<String> {
        let identifiers = entryIndices.compactMap { index -> String? in
            let locations = (list[index] as? [String: Any])?["menuItemLocations"] as? [Any] ?? []
            return locations.compactMap(Self.identifier).contains(where: app.matches)
                ? Self.identifier(of: list[index - 1])
                : nil
        }
        let own = identifiers.filter(app.matches)
        return Set(own.isEmpty ? identifiers : own)
    }

    /// The identifiers of all entries.
    public var identifiers: Set<String> {
        Set(entryIndices.compactMap { Self.identifier(of: list[$0 - 1]) })
    }

    /// Returns whether macOS shows the items of an entry, or `nil` if there
    /// is no such entry.
    public func isAllowed(_ identifier: String) -> Bool? {
        entryIndices
            .first { Self.identifier(of: list[$0 - 1]) == identifier }
            .flatMap { (list[$0] as? [String: Any])?["isAllowed"] as? Bool }
    }

    /// Changes whether macOS shows the items of an entry.
    public mutating func setAllowed(_ isAllowed: Bool, for identifier: String) {
        for index in entryIndices where Self.identifier(of: list[index - 1]) == identifier {
            guard var entry = list[index] as? [String: Any], entry["isAllowed"] != nil else {
                continue
            }
            entry["isAllowed"] = isAllowed
            list[index] = entry
        }
    }

    /// Returns the bundle identifier, or the URL of the executable.
    private static func identifier(of key: Any) -> String? {
        guard let key = key as? [String: Any] else {
            return nil
        }
        if let bundle = key["bundle"] as? [String: Any] {
            return bundle["_0"] as? String
        }
        let url = (key["adhocBinary"] as? [String: Any])?["_0"]
        return url as? String ?? (url as? [String: Any])?["relative"] as? String
    }
}
