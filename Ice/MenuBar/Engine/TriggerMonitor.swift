//
//  TriggerMonitor.swift
//  Ice
//

import Cocoa
import Combine
import IOKit.ps
import MeltCore

/// Keeps track of the state that triggers depend on.
@MainActor
final class TriggerMonitor {
    /// The current state.
    @Published private(set) var environment = TriggerEnvironment()

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    /// The source of notifications about the battery.
    private var powerSource: CFRunLoopSource?

    /// Starts to update the state.
    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        Publishers.MergeMany(
            workspace.publisher(for: NSWorkspace.didActivateApplicationNotification),
            workspace.publisher(for: NSWorkspace.didWakeNotification),
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
        )
        .replace(with: ())
        // When a notification about a quit app arrives, the app is still listed
        // as running, so observe the list instead.
        .merge(with: NSWorkspace.shared.publisher(for: \.runningApplications).replace(with: ()))
        // Only needed for the time of day.
        .merge(with: Timer.publish(every: 20, tolerance: 5, on: .main, in: .common).autoconnect().replace(with: ()))
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            self?.update()
        }
        .store(in: &cancellables)

        let context = Unmanaged.passUnretained(self).toOpaque()
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else {
                return
            }
            let monitor = Unmanaged<TriggerMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                monitor.update()
            }
        }, context)?.takeRetainedValue()
        if let powerSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes)
        }

        update()
    }

    /// Updates the state.
    private func update() {
        let time = Calendar.current.dateComponents([.hour, .minute], from: .now)
        let battery = Self.batteryState()
        let new = TriggerEnvironment(
            runningBundleIDs: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)),
            frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            batteryPercent: battery?.percent,
            isOnBattery: battery?.isDischarging ?? false,
            hasExternalDisplay: NSScreen.screens.contains { CGDisplayIsBuiltin($0.displayID) == 0 },
            minuteOfDay: (time.hour ?? 0) * 60 + (time.minute ?? 0)
        )
        if environment != new {
            environment = new
        }
    }

    /// Returns the state of the built-in battery, if there is one.
    private static func batteryState() -> (percent: Int, isDischarging: Bool)? {
        guard
            let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return nil
        }
        for source in sources {
            guard
                let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let current = description[kIOPSCurrentCapacityKey] as? Int,
                let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else {
                continue
            }
            let state = description[kIOPSPowerSourceStateKey] as? String
            return (current * 100 / maximum, state == kIOPSBatteryPowerValue)
        }
        return nil
    }
}
