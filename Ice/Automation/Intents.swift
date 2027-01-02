//
//  Intents.swift
//  Ice
//

import AppIntents
import MeltCore

/// An error to display in the Shortcuts app.
private enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case notReady

    var localizedStringResource: LocalizedStringResource {
        "Melt isn't ready yet. Open it and make sure that it has the permissions it needs."
    }
}

/// Returns the shared app state, or throws an error if the app isn't set up.
@MainActor
private func readyAppState() throws -> AppState {
    guard let appState = AppDelegate.shared?.appState, appState.isReady else {
        throw IntentError.notReady
    }
    return appState
}

// MARK: - Sections

/// A section that can be chosen in the Shortcuts app.
enum SectionEntity: String, AppEnum {
    case hidden
    case alwaysHidden

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Section"
    static let caseDisplayRepresentations: [SectionEntity: DisplayRepresentation] = [
        .hidden: "Hidden",
        .alwaysHidden: "Always-Hidden",
    ]

    /// The name of the section.
    var name: MenuBarSection.Name {
        switch self {
        case .hidden: .hidden
        case .alwaysHidden: .alwaysHidden
        }
    }
}

/// Something that can be done to a section.
enum SectionOperation: String, AppEnum {
    case toggle
    case show
    case hide

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Operation"
    static let caseDisplayRepresentations: [SectionOperation: DisplayRepresentation] = [
        .toggle: "Toggle",
        .show: "Show",
        .hide: "Hide",
    ]
}

/// An action that shows or hides a section.
struct ChangeSectionIntent: AppIntent {
    static let title: LocalizedStringResource = "Show or Hide Section"
    static let description = IntentDescription("Shows or hides a section of the menu bar.")

    @Parameter(title: "Operation", default: .toggle)
    var operation: SectionOperation

    @Parameter(title: "Section", default: .hidden)
    var section: SectionEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$operation) the \(\.$section) section")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let appState = try readyAppState()
        let command: URLCommand = switch operation {
        case .toggle: .toggle(section.name)
        case .show: .show(section.name)
        case .hide: .hide(section.name)
        }
        command.perform(appState: appState)
        return .result()
    }
}

// MARK: - Profiles

/// A profile that can be chosen in the Shortcuts app.
struct ProfileEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Profile"
    static let defaultQuery = ProfileQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

/// A query that finds profiles.
struct ProfileQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ProfileEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ProfileEntity] {
        try readyAppState().layoutStore.library.profiles.map { ProfileEntity(id: $0.id, name: $0.name) }
    }
}

/// An action that switches to another profile.
struct SelectProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Profile"
    static let description = IntentDescription("Switches to another menu bar layout.")

    @Parameter(title: "Profile")
    var profile: ProfileEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Switch to \(\.$profile)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try readyAppState().layoutStore.selectProfile(profile.id)
        return .result()
    }
}

// MARK: - Items

/// A menu bar item that can be chosen in the Shortcuts app.
struct ItemEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Menu Bar Item"
    static let defaultQuery = ItemQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

/// A query that finds menu bar items.
struct ItemQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [ItemEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ItemEntity] {
        try readyAppState().itemManager.itemCache.managedItems
            .filter { $0.tag.namespace != .ice }
            .map { ItemEntity(id: $0.tag.description, name: $0.displayName) }
    }
}

/// An action that clicks a menu bar item.
struct ActivateItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Click Menu Bar Item"
    static let description = IntentDescription("Clicks an item in the menu bar, showing it first if it's hidden.")

    @Parameter(title: "Item")
    var item: ItemEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Click \(\.$item)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let manager = try readyAppState().itemManager
        if let tag = MenuBarItemTag(item.id), let item = manager.itemCache.managedItems.first(matching: tag) {
            await manager.activate(item)
        }
        return .result()
    }
}
