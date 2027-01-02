//
//  AutomationSettingsPane.swift
//  Ice
//

import MeltCore
import SwiftUI

struct AutomationSettingsPane: View {
    @ObservedObject var itemManager: MenuBarItemManager
    @ObservedObject var layoutStore: LayoutStore

    var body: some View {
        IceForm {
            IceSection("Triggers") {
                if layoutStore.triggers.isEmpty {
                    Text("Triggers show items or switch profiles for as long as a condition is met.")
                        .foregroundStyle(.secondary)
                }
                ForEach($layoutStore.triggers) { $trigger in
                    TriggerRow(
                        trigger: $trigger,
                        items: itemManager.itemCache.managedItems,
                        profiles: layoutStore.library.profiles
                    ) {
                        layoutStore.triggers.removeAll { $0.id == trigger.id }
                    }
                }
                HStack {
                    Spacer()
                    Button("Add Trigger") {
                        layoutStore.triggers.append(Trigger(condition: .onBattery, action: .showItems([])))
                    }
                }
            }
            IceSection("Shortcuts and Scripts") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Melt adds actions to the Shortcuts app. You can also open these URLs from a script or another app:")
                    ForEach([
                        "melt://toggle",
                        "melt://show?section=always-hidden",
                        "melt://hide",
                        "melt://search",
                        "melt://profile?name=Default",
                    ], id: \.self) { url in
                        Text(verbatim: url)
                            .monospaced()
                            .textSelection(.enabled)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - TriggerRow

private struct TriggerRow: View {
    @Binding var trigger: Trigger

    let items: [MenuBarItem]
    let profiles: [Profile]
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Toggle("Enabled", isOn: $trigger.isEnabled)
                .labelsHidden()
            VStack(alignment: .leading) {
                HStack {
                    Text("When")
                        .frame(width: 40, alignment: .leading)
                    conditionPicker
                    conditionDetails
                }
                HStack {
                    Text("then")
                        .frame(width: 40, alignment: .leading)
                    actionPicker
                    actionDetails
                }
            }
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 0)
            Button("Remove", systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }

    // MARK: Condition

    private enum ConditionKind: String, CaseIterable {
        case appRunning = "an app is running"
        case appFrontmost = "an app is in front"
        case onBattery = "on battery power"
        case batteryBelow = "the battery is below"
        case externalDisplay = "an external display is connected"
        case timeOfDay = "the time is between"

        var defaultCondition: Trigger.Condition {
            switch self {
            case .appRunning: .appRunning(bundleID: "")
            case .appFrontmost: .appFrontmost(bundleID: "")
            case .onBattery: .onBattery
            case .batteryBelow: .batteryBelow(percent: 20)
            case .externalDisplay: .externalDisplayConnected
            case .timeOfDay: .timeOfDay(start: 9 * 60, end: 17 * 60)
            }
        }

        init(_ condition: Trigger.Condition) {
            self = switch condition {
            case .appRunning: .appRunning
            case .appFrontmost: .appFrontmost
            case .onBattery: .onBattery
            case .batteryBelow: .batteryBelow
            case .externalDisplayConnected: .externalDisplay
            case .timeOfDay: .timeOfDay
            }
        }
    }

    private var conditionPicker: some View {
        Picker("Condition", selection: Binding {
            ConditionKind(trigger.condition)
        } set: { kind in
            if kind != ConditionKind(trigger.condition) {
                trigger.condition = kind.defaultCondition
            }
        }) {
            ForEach(ConditionKind.allCases, id: \.self) { kind in
                Text(LocalizedStringKey(kind.rawValue)).tag(kind)
            }
        }
    }

    @ViewBuilder
    private var conditionDetails: some View {
        switch trigger.condition {
        case .appRunning(let bundleID):
            appPicker(bundleID) { .appRunning(bundleID: $0) }
        case .appFrontmost(let bundleID):
            appPicker(bundleID) { .appFrontmost(bundleID: $0) }
        case .batteryBelow(let percent):
            let value = Binding {
                percent
            } set: {
                trigger.condition = .batteryBelow(percent: $0)
            }
            Stepper("\(percent)%", value: value, in: 5...95, step: 5)
                .labelsHidden()
            Text("\(percent)%")
                .monospacedDigit()
        case .timeOfDay(let start, let end):
            timePicker("Start", minutes: start) { .timeOfDay(start: $0, end: end) }
            Text("and")
            timePicker("End", minutes: end) { .timeOfDay(start: start, end: $0) }
        case .onBattery, .externalDisplayConnected:
            EmptyView()
        }
    }

    private func appPicker(_ bundleID: String, condition: @escaping (String) -> Trigger.Condition) -> some View {
        Button(bundleID.isEmpty ? "Choose App…" : appName(for: bundleID)) {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(filePath: "/Applications")
            if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier {
                trigger.condition = condition(id)
            }
        }
    }

    private func appName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return bundleID
        }
        return FileManager.default.displayName(atPath: url.path(percentEncoded: false))
    }

    private func timePicker(
        _ title: LocalizedStringKey,
        minutes: Int,
        condition: @escaping (Int) -> Trigger.Condition
    ) -> some View {
        // The date doesn't matter, only the time of day is used.
        let selection = Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let time = Calendar.current.dateComponents([.hour, .minute], from: date)
            trigger.condition = condition((time.hour ?? 0) * 60 + (time.minute ?? 0))
        }
        return DatePicker(title, selection: selection, displayedComponents: .hourAndMinute)
    }

    // MARK: Action

    private var usesProfile: Binding<Bool> {
        Binding {
            if case .useProfile = trigger.action { true } else { false }
        } set: { usesProfile in
            if usesProfile, let profile = profiles.last {
                trigger.action = .useProfile(profile.id)
            } else {
                trigger.action = .showItems([])
            }
        }
    }

    private var actionPicker: some View {
        Picker("Action", selection: usesProfile) {
            Text("show items").tag(false)
            Text("use the profile").tag(true)
        }
    }

    @ViewBuilder
    private var actionDetails: some View {
        switch trigger.action {
        case .showItems(let units):
            Menu(units.isEmpty ? "Choose Items…" : units.map(name).formatted(.list(type: .and))) {
                ForEach(availableUnits(including: units), id: \.self) { unit in
                    Toggle(name(of: unit), isOn: Binding {
                        units.contains(unit)
                    } set: { isOn in
                        trigger.action = .showItems(isOn ? units + [unit] : units.filter { $0 != unit })
                    })
                }
            }
        case .useProfile(let id):
            Picker("Profile", selection: Binding {
                id
            } set: {
                trigger.action = .useProfile($0)
            }) {
                ForEach(profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }
        }
    }

    private func availableUnits(including units: [HideUnit]) -> [HideUnit] {
        let all = Set(items.compactMap(\.unit)).union(units)
        return all.sorted { name(of: $0).localizedStandardCompare(name(of: $1)) == .orderedAscending }
    }

    private func name(of unit: HideUnit) -> String {
        switch unit {
        case .system(let item): item.displayName
        case .app(let bundleID): appName(for: bundleID)
        case .item(let bundleID, _):
            items.first { $0.unit == unit }?.displayName ?? appName(for: bundleID)
        }
    }
}
