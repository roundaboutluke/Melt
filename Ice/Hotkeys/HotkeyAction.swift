//
//  HotkeyAction.swift
//  Ice
//

import Foundation
import MeltCore

/// An action that can be performed using a hotkey.
enum HotkeyAction: Hashable {
    case builtin(BuiltinHotkeyAction)

    /// Clicks a menu bar item.
    case item(MenuBarItemTag)

    /// Switches to a profile.
    case profile(UUID)

    /// The key that the action's hotkey is stored under.
    var storageKey: String {
        switch self {
        case .builtin(let action): action.rawValue
        case .item(let tag): "Item/\(tag)"
        case .profile(let id): "Profile/\(id)"
        }
    }

    init?(storageKey: String) {
        if let action = BuiltinHotkeyAction(rawValue: storageKey) {
            self = .builtin(action)
        } else if storageKey.hasPrefix("Item/"), let tag = MenuBarItemTag(String(storageKey.dropFirst(5))) {
            self = .item(tag)
        } else if let id = UUID(uuidString: String(storageKey.trimmingPrefix("Profile/"))) {
            self = .profile(id)
        } else {
            return nil
        }
    }

    @MainActor
    func perform(appState: AppState) {
        switch self {
        case .builtin(let action):
            action.perform(appState: appState)
        case .item(let tag):
            if let item = appState.itemManager.itemCache.managedItems.first(matching: tag) {
                Task {
                    await appState.itemManager.activate(item)
                }
            }
        case .profile(let id):
            appState.layoutStore.selectProfile(id)
        }
    }
}

/// An action that always exists.
enum BuiltinHotkeyAction: String, CaseIterable {
    // Menu Bar Sections
    case toggleHiddenSection = "ToggleHiddenSection"
    case toggleAlwaysHiddenSection = "ToggleAlwaysHiddenSection"

    // Menu Bar Items
    case searchMenuBarItems = "SearchMenuBarItems"

    // Other
    case enableIceBar = "EnableIceBar"
    case toggleApplicationMenus = "ToggleApplicationMenus"

    @MainActor
    func perform(appState: AppState) {
        switch self {
        case .toggleHiddenSection:
            guard let section = appState.menuBarManager.section(withName: .hidden) else {
                return
            }
            section.toggle()
            // Prevent the section from automatically rehiding after mouse movement.
            if !section.isHidden {
                appState.menuBarManager.showOnHoverAllowed = false
            }
        case .toggleAlwaysHiddenSection:
            guard let section = appState.menuBarManager.section(withName: .alwaysHidden) else {
                return
            }
            section.toggle()
            // Prevent the section from automatically rehiding after mouse movement.
            if !section.isHidden {
                appState.menuBarManager.showOnHoverAllowed = false
            }
        case .searchMenuBarItems:
            appState.menuBarManager.searchPanel.toggle()
        case .enableIceBar:
            appState.settings.general.useIceBar.toggle()
        case .toggleApplicationMenus:
            appState.menuBarManager.toggleApplicationMenus()
        }
    }
}
