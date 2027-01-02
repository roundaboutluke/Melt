//
//  HotkeysSettings.swift
//  Ice
//

import Combine
import Foundation
import OSLog

/// Model for the app's Hotkeys settings.
@MainActor
final class HotkeysSettings: ObservableObject {
    /// The app's hotkey registry.
    let registry = HotkeyRegistry()

    /// The app's hotkeys, keyed by their actions.
    private var hotkeys = [HotkeyAction: Hotkey]()

    /// The items that the user has added a hotkey for.
    @Published private(set) var itemTags = [MenuBarItemTag]()

    /// Storage for internal observers.
    private var cancellables = [HotkeyAction: AnyCancellable]()

    /// The shared app state.
    private(set) weak var appState: AppState?

    /// Performs the initial setup of the model.
    func performSetup(with appState: AppState) {
        self.appState = appState
        for action in BuiltinHotkeyAction.allCases {
            hotkey(withAction: .builtin(action))
        }
        for key in (Defaults.dictionary(forKey: .hotkeys) ?? [:]).keys.sorted() {
            guard let action = HotkeyAction(storageKey: key) else {
                continue
            }
            hotkey(withAction: action)
            if case .item(let tag) = action {
                itemTags.append(tag)
            }
        }
    }

    /// Returns the hotkey with the given action.
    @discardableResult
    func hotkey(withAction action: HotkeyAction) -> Hotkey {
        if let hotkey = hotkeys[action] {
            return hotkey
        }
        let hotkey = Hotkey(action: action, keyCombination: storedKeyCombination(for: action))
        hotkeys[action] = hotkey
        if let appState {
            hotkey.performSetup(with: appState)
        }
        cancellables[action] = hotkey.$keyCombination
            .dropFirst()
            .sink { [weak self] keyCombination in
                self?.store(keyCombination, for: action)
            }
        return hotkey
    }

    /// Returns the hotkey with the given action.
    func hotkey(withAction action: BuiltinHotkeyAction) -> Hotkey {
        hotkey(withAction: .builtin(action))
    }

    /// Adds a hotkey that clicks an item.
    func addItem(_ tag: MenuBarItemTag) {
        guard !itemTags.contains(tag) else {
            return
        }
        hotkey(withAction: .item(tag))
        store(nil, for: .item(tag))
        itemTags.append(tag)
    }

    /// Removes the hotkey that clicks an item.
    func removeItem(_ tag: MenuBarItemTag) {
        itemTags.removeAll { $0 == tag }
        remove(.item(tag))
    }

    /// Removes the hotkey with the given action.
    func remove(_ action: HotkeyAction) {
        cancellables[action] = nil
        hotkeys.removeValue(forKey: action)?.disable()
        var dictionary = Defaults.dictionary(forKey: .hotkeys) ?? [:]
        dictionary[action.storageKey] = nil
        Defaults.set(dictionary, forKey: .hotkeys)
    }

    /// Returns the stored key combination for an action.
    private func storedKeyCombination(for action: HotkeyAction) -> KeyCombination? {
        guard let data = Defaults.dictionary(forKey: .hotkeys)?[action.storageKey] as? Data else {
            return nil
        }
        do {
            return try JSONDecoder().decode(KeyCombination?.self, from: data)
        } catch {
            Logger.serialization.error("Error decoding hotkey: \(error, privacy: .public)")
            return nil
        }
    }

    /// Stores the key combination for an action.
    private func store(_ keyCombination: KeyCombination?, for action: HotkeyAction) {
        do {
            var dictionary = Defaults.dictionary(forKey: .hotkeys) ?? [:]
            dictionary[action.storageKey] = try JSONEncoder().encode(keyCombination)
            Defaults.set(dictionary, forKey: .hotkeys)
        } catch {
            Logger.serialization.error("Error encoding hotkey: \(error, privacy: .public)")
        }
    }
}
