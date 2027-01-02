//
//  URLCommand.swift
//  Ice
//

import Foundation

/// A command that other apps and scripts can send by opening a `melt://` URL.
///
/// Websites can open these URLs too, so commands must be harmless. That's why
/// there is no command to click an item.
enum URLCommand: Equatable {
    case show(MenuBarSection.Name)
    case hide(MenuBarSection.Name)
    case toggle(MenuBarSection.Name)
    case search
    case settings
    case profile(String)

    /// Creates a command from the given URL.
    init?(_ url: URL) {
        guard
            url.scheme?.lowercased() == "melt",
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return nil
        }
        func parameter(_ name: String) -> String? {
            components.queryItems?.first { $0.name == name }?.value
        }
        let section: MenuBarSection.Name? = switch parameter("section") {
        case nil, "hidden": .hidden
        case "always-hidden": .alwaysHidden
        default: nil
        }

        switch (components.host?.lowercased(), section) {
        case ("show", let section?): self = .show(section)
        case ("hide", let section?): self = .hide(section)
        case ("toggle", let section?): self = .toggle(section)
        case ("search", _): self = .search
        case ("settings", _): self = .settings
        case ("profile", _):
            guard let name = parameter("name") else {
                return nil
            }
            self = .profile(name)
        default: return nil
        }
    }

    /// Performs the command.
    @MainActor
    func perform(appState: AppState) {
        switch self {
        case .show(let name):
            appState.menuBarManager.section(withName: name)?.show()
        case .hide(let name):
            appState.menuBarManager.section(withName: name)?.hide()
        case .toggle(let name):
            appState.menuBarManager.section(withName: name)?.toggle()
        case .search:
            appState.menuBarManager.searchPanel.show()
        case .settings:
            appState.activate(withPolicy: .regular)
            appState.openWindow(.settings)
        case .profile(let name):
            if let profile = appState.layoutStore.library.profile(named: name) {
                appState.layoutStore.selectProfile(profile.id)
            }
        }
    }
}
