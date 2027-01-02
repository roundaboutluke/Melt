//
//  SwitchJournal.swift
//  MeltCore
//

/// Keeps track of the items that were turned off by this app.
///
/// This is stored before anything changes, so that the items can be turned on
/// again after a crash. Items that the user turned off in System Settings aren't
/// included, as they have to stay off.
public struct SwitchJournal: Hashable, Codable, Sendable {
    /// What has to be done to get from one state to another.
    public struct Changes: Hashable, Sendable {
        public var entriesToHide = Set<String>()
        public var entriesToShow = Set<String>()
        /// The preferences to set to their hidden value.
        public var preferencesToHide = Set<PreferenceSwitch>()
        /// The values to restore. See ``PreferenceSwitch/missing``.
        public var preferencesToRestore = [PreferenceSwitch: Int]()

        public var isEmpty: Bool { self == Changes() }
    }

    /// The identifiers of the entries of the ``AllowList`` that were turned off.
    public private(set) var entries = Set<String>()

    /// The values that preferences had before, by the switch's identifier.
    public private(set) var preferences = [String: Int]()

    /// Creates an empty journal.
    public init() { }

    /// Returns a journal that contains the changes of both.
    ///
    /// Save this while going from one to the other, as there is no telling
    /// how far it got if the app crashes.
    public func union(_ other: SwitchJournal) -> SwitchJournal {
        var result = self
        result.entries.formUnion(other.entries)
        result.preferences.merge(other.preferences) { old, _ in old }
        return result
    }

    /// Forgets the items that have been turned on by something else, so that
    /// the next update turns them off again.
    public mutating func forgetVisibleItems(isAllowed: (String) -> Bool?, value: (PreferenceSwitch) -> Int?) {
        entries = entries.filter { isAllowed($0) != true }
        for preference in PreferenceSwitch.all where value(preference) != preference.hiddenValue {
            preferences[preference.id] = nil
        }
    }

    /// Updates the journal for a new set of hidden items, and returns what to
    /// change to get there.
    ///
    /// - Parameters:
    ///   - entries: The entries of the allow list that should be off.
    ///   - preferences: The preferences that should hide their item.
    ///   - isAllowed: Returns the current state of an entry, or `nil` if it
    ///     doesn't exist or can't be read.
    ///   - value: Returns the current value of a preference, if it's set.
    public mutating func update(
        hiding entries: Set<String>,
        preferences: Set<PreferenceSwitch>,
        isAllowed: (String) -> Bool?,
        value: (PreferenceSwitch) -> Int?
    ) -> Changes {
        var changes = Changes()
        for entry in entries.subtracting(self.entries) where isAllowed(entry) == true {
            self.entries.insert(entry)
            changes.entriesToHide.insert(entry)
        }
        for entry in self.entries.subtracting(entries) {
            self.entries.remove(entry)
            // The user may have turned it on in the meantime.
            if isAllowed(entry) == false {
                changes.entriesToShow.insert(entry)
            }
        }
        for preference in PreferenceSwitch.all {
            let current = value(preference)
            let isHidden = current == preference.hiddenValue
            if preferences.contains(preference) {
                if self.preferences[preference.id] == nil, !isHidden {
                    self.preferences[preference.id] = current ?? PreferenceSwitch.missing
                    changes.preferencesToHide.insert(preference)
                }
            } else if let previous = self.preferences.removeValue(forKey: preference.id), isHidden {
                changes.preferencesToRestore[preference] = previous
            }
        }
        return changes
    }
}
