//
//  Profiles.swift
//  MeltCore
//

import Foundation

/// A named menu bar layout.
public struct Profile: Hashable, Codable, Identifiable, Sendable {
    /// The profile's identifier.
    public var id: UUID

    /// The name of the profile.
    public var name: String

    /// The sections that items belong to.
    public var layout: SectionLayout

    /// Creates a profile.
    public init(id: UUID = UUID(), name: String, layout: SectionLayout = SectionLayout()) {
        self.id = id
        self.name = name
        self.layout = layout
    }
}

/// The user's profiles. There is always at least one.
public struct ProfileLibrary: Hashable, Codable, Sendable {
    /// All profiles.
    public private(set) var profiles: [Profile]

    /// The profile the user chose. A trigger may temporarily override it.
    public private(set) var selectedID: UUID

    /// Creates a library that contains a single profile.
    public init(layout: SectionLayout = SectionLayout()) {
        let profile = Profile(name: "Default", layout: layout)
        self.profiles = [profile]
        self.selectedID = profile.id
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var profiles = try container.decode([Profile].self, forKey: .profiles)
        let selectedID = try container.decode(UUID.self, forKey: .selectedID)
        if profiles.isEmpty {
            profiles = ProfileLibrary().profiles
        }
        self.profiles = profiles
        self.selectedID = profiles.contains { $0.id == selectedID } ? selectedID : profiles[0].id
    }

    /// Returns the profile with the given identifier.
    public subscript(id: UUID) -> Profile? {
        profiles.first { $0.id == id }
    }

    /// Finds a profile by name, ignoring case.
    public func profile(named name: String) -> Profile? {
        profiles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The profile in effect, taking a trigger's override into account.
    public func effectiveProfile(override: UUID?) -> Profile {
        override.flatMap { self[$0] } ?? self[selectedID] ?? profiles[0]
    }

    /// Selects a profile.
    public mutating func select(_ id: UUID) {
        if self[id] != nil {
            selectedID = id
        }
    }

    /// Adds a copy of an existing profile's layout under a new name.
    @discardableResult
    public mutating func add(name: String, copying id: UUID? = nil) -> Profile {
        let layout = (id.flatMap { self[$0] } ?? effectiveProfile(override: nil)).layout
        let profile = Profile(name: uniqueName(for: name), layout: layout)
        profiles.append(profile)
        return profile
    }

    /// Renames a profile, unless the new name is empty.
    public mutating func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = profiles.firstIndex(where: { $0.id == id }) else {
            return
        }
        profiles[index].name = trimmed
    }

    /// Removes a profile. The last remaining profile can't be removed.
    public mutating func remove(_ id: UUID) {
        guard profiles.count > 1 else {
            return
        }
        profiles.removeAll { $0.id == id }
        if self[selectedID] == nil {
            selectedID = profiles[0].id
        }
    }

    /// Changes the layout of a profile.
    public mutating func updateLayout(of id: UUID, _ body: (inout SectionLayout) -> Void) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else {
            return
        }
        body(&profiles[index].layout)
    }

    /// Returns the given name with a number added to it if it's taken.
    private func uniqueName(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Profile" : trimmed
        guard profile(named: base) != nil else {
            return base
        }
        var number = 2
        while profile(named: "\(base) \(number)") != nil {
            number += 1
        }
        return "\(base) \(number)"
    }
}
