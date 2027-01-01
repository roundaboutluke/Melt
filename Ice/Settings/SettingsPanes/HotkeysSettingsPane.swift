//
//  HotkeysSettingsPane.swift
//  Ice
//

import SwiftUI

struct HotkeysSettingsPane: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var settings: HotkeysSettings
    @ObservedObject var itemManager: MenuBarItemManager
    @ObservedObject var layoutStore: LayoutStore

    private var availableItems: [MenuBarItem] {
        itemManager.itemCache.managedItems.filter { item in
            item.tag.namespace != .ice && !settings.itemTags.contains(item.tag)
        }
    }

    var body: some View {
        IceForm {
            IceSection("Menu Bar Sections") {
                hotkeyRecorder("Toggle the hidden section", for: .toggleHiddenSection)
                if appState.settings.advanced.enableAlwaysHiddenSection {
                    hotkeyRecorder("Toggle the always-hidden section", for: .toggleAlwaysHiddenSection)
                }
            }
            IceSection("Menu Bar Items") {
                hotkeyRecorder("Search menu bar items", for: .searchMenuBarItems)
                ForEach(settings.itemTags, id: \.self) { tag in
                    itemHotkeyRecorder(for: tag)
                }
                HStack {
                    Spacer()
                    Menu("Add Hotkey for Item") {
                        ForEach(availableItems, id: \.tag) { item in
                            Button(item.displayName) {
                                settings.addItem(item.tag)
                            }
                        }
                    }
                    .fixedSize()
                }
            }
            if layoutStore.library.profiles.count > 1 {
                IceSection("Profiles") {
                    ForEach(layoutStore.library.profiles) { profile in
                        HotkeyRecorder(hotkey: settings.hotkey(withAction: .profile(profile.id))) {
                            Text("Switch to “\(profile.name)”")
                        }
                    }
                }
            }
            IceSection("Other") {
                hotkeyRecorder("Enable the Melt Bar", for: .enableIceBar)
                hotkeyRecorder("Toggle application menus", for: .toggleApplicationMenus)
            }
        }
    }

    private func hotkeyRecorder(_ title: LocalizedStringKey, for action: BuiltinHotkeyAction) -> some View {
        HotkeyRecorder(hotkey: settings.hotkey(withAction: action)) {
            Text(title)
        }
    }

    private func itemHotkeyRecorder(for tag: MenuBarItemTag) -> some View {
        HotkeyRecorder(hotkey: settings.hotkey(withAction: .item(tag))) {
            HStack {
                Text("Click \(itemManager.itemCache.managedItems.first(matching: tag)?.displayName ?? tag.description)")
                Button("Remove", systemImage: "minus.circle") {
                    settings.removeItem(tag)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
    }
}
