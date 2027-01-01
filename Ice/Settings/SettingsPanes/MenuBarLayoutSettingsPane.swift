//
//  MenuBarLayoutSettingsPane.swift
//  Ice
//

import MeltCore
import SwiftUI

struct MenuBarLayoutSettingsPane: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var itemManager: MenuBarItemManager
    @ObservedObject var layoutStore: LayoutStore
    @State private var editedProfile: EditedProfile?
    @State private var editedName = ""

    private enum EditedProfile {
        case new
        case existing(UUID)
    }

    private var hasItems: Bool {
        !itemManager.itemCache.managedItems.isEmpty
    }

    private var isOverriddenByTrigger: Bool {
        layoutStore.activeProfile.id != layoutStore.library.selectedID
    }

    var body: some View {
        IceForm(spacing: 20) {
            if let issue = itemManager.issue {
                CalloutBox(systemImage: "exclamationmark.triangle") {
                    HStack {
                        Text(issue.message)
                        if let permission = missingPermission(for: issue) {
                            Button(permission.requestTitle) {
                                permission.performRequest()
                            }
                        }
                    }
                }
            }
            header
            layoutBars
            IceSection("Profiles") {
                profilePicker
            }
            SpacersSection(spacerManager: appState.spacerManager)
        }
        .alert(
            "Profile Name",
            isPresented: Binding { editedProfile != nil } set: { if !$0 { editedProfile = nil } },
            presenting: editedProfile
        ) { profile in
            TextField("Name", text: $editedName)
            Button("Cancel", role: .cancel) { }
            Button("Save") {
                switch profile {
                case .new: layoutStore.addProfile(named: editedName)
                case .existing(let id): layoutStore.renameProfile(id, to: editedName)
                }
            }
        }
    }

    private func missingPermission(for issue: MenuBarItemManager.Issue) -> Permission? {
        guard issue == .noAccess else {
            return nil
        }
        return [appState.permissions.allowList, appState.permissions.positions].first { !$0.hasPermission }
    }

    private var header: some View {
        IceSection {
            VStack(spacing: 3) {
                Text("Drag to arrange your menu bar items into different sections.")
                    .font(.title3.bold())
                Text("Or hold ⌘ Command and drag an item across Melt's icon in the menu bar: to the left to hide it, to the right to show it.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(15)
        }
    }

    private var layoutBars: some View {
        VStack(spacing: 20) {
            ForEach(MenuBarSection.Name.allCases, id: \.self) { section in
                layoutBar(for: section)
            }
        }
        .opacity(hasItems ? 1 : 0.75)
        .blur(radius: hasItems ? 0 : 5)
        .allowsHitTesting(hasItems)
        .overlay {
            if !hasItems {
                VStack {
                    Text("Loading menu bar items…")
                    ProgressView()
                }
                .font(.title)
            }
        }
    }

    @ViewBuilder
    private func layoutBar(for name: MenuBarSection.Name) -> some View {
        if
            let section = appState.menuBarManager.section(withName: name),
            section.isEnabled
        {
            VStack(alignment: .leading) {
                Text(name.localized)
                    .font(.headline)
                    .padding(.leading, 8)

                LayoutBar(section: name)
            }
        }
    }

    @ViewBuilder
    private var profilePicker: some View {
        let profiles = layoutStore.library.profiles

        IcePicker("Current profile", selection: Binding {
            layoutStore.library.selectedID
        } set: { id in
            layoutStore.selectProfile(id)
        }) {
            ForEach(profiles) { profile in
                Text(profile.name).tag(profile.id)
            }
        }
        .annotation("Each profile has its own hidden and always-hidden items.")

        if isOverriddenByTrigger {
            CalloutBox(systemImage: "wand.and.stars") {
                Text("A trigger is using “\(layoutStore.activeProfile.name)” at the moment. Changes apply to that profile.")
            }
        }

        HStack {
            Button("New Profile…") {
                editedName = ""
                editedProfile = .new
            }
            Spacer()
            Button("Rename…") {
                editedName = layoutStore.library[layoutStore.library.selectedID]?.name ?? ""
                editedProfile = .existing(layoutStore.library.selectedID)
            }
            Button("Delete", role: .destructive) {
                let id = layoutStore.library.selectedID
                appState.settings.hotkeys.remove(.profile(id))
                layoutStore.removeProfile(id)
            }
            .disabled(profiles.count == 1)
        }
    }
}

extension MenuBarItemManager.Issue {
    /// A description to show to the user.
    var message: LocalizedStringKey {
        switch self {
        case .unsupported:
            "This version of macOS doesn't support hiding the clock or Control Center."
        case .rejected:
            "macOS refused to hide the clock or Control Center. Try logging out and back in."
        case .notInApplications:
            "Move Melt to the Applications folder. Otherwise, its own icon disappears along with the clock or Control Center."
        case .noAccess:
            "Melt needs your permission to hide and arrange items."
        case .notListed(let names):
            "macOS can't hide \(names.formatted()) yet. Try logging out and back in."
        }
    }
}

// MARK: - SpacersSection

private struct SpacersSection: View {
    @ObservedObject var spacerManager: SpacerManager

    var body: some View {
        IceSection("Spacers") {
            ForEach($spacerManager.spacers) { $spacer in
                HStack {
                    TextField("Text or emoji", text: $spacer.text, prompt: Text("Blank"))
                        .labelsHidden()
                        .frame(width: 120)
                    if spacer.text.isEmpty {
                        IceSlider(
                            "\(Int(spacer.width)) pt",
                            value: $spacer.width,
                            in: MenuBarSpacer.widthRange,
                            step: 2
                        )
                    } else {
                        Spacer()
                    }
                    Button("Remove", systemImage: "minus.circle") {
                        spacerManager.spacers.removeAll { $0.id == spacer.id }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
            HStack {
                Text("Separate items with a blank space, a label, or an emoji.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add Spacer") {
                    spacerManager.spacers.append(MenuBarSpacer())
                }
            }
        }
    }
}
