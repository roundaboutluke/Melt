//
//  MenuBarRestriction.swift
//  Ice
//

import Cocoa
import MeltCore
import OSLog

// MARK: - MenuBarRestriction

/// A type that hides the clock and Control Center.
///
/// macOS has no switch for these items, so they can only be hidden by using the
/// private interface that restricts the menu bar during exams. macOS lifts the
/// restriction when the app quits.
@MainActor
final class MenuBarRestriction {
    /// The items that are currently hidden.
    var hiddenItems: Set<SystemItem> {
        assertion == nil ? [] : requestedItems
    }

    /// A Boolean value that indicates whether macOS refused the last request.
    private(set) var wasRejected = false

    /// The items that macOS was last asked to hide.
    private var requestedItems = Set<SystemItem>()

    /// The bundle identifiers of the apps that can show items.
    private var allowedApps = Set<String>()

    /// The object that keeps the restriction in place.
    private var assertion: (any AssessmentModeAssertion)?

    /// The restriction's logger.
    private let logger = Logger(category: "MenuBarRestriction")

    /// The private classes, or `nil` if macOS doesn't let the app use them.
    private static let classes: (configuration: any AssessmentModeConfiguration.Type, assertion: NSObject.Type)? = {
        if #available(macOS 27.4, *) {
            // Reserved for Apple's own apps.
            return nil
        }
        dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_LAZY)
        guard
            let configuration = NSClassFromString("MBAssessmentModeConfiguration"),
            let assertion = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type,
            configuration.instancesRespond(to: Selector(("initWithAllowedSystemItems:allowedBundleIdentifiers:"))),
            assertion.instancesRespond(to: #selector(AssessmentModeAssertion.activate(configuration:completion:))),
            assertion.instancesRespond(to: #selector(AssessmentModeAssertion.invalidate))
        else {
            return nil
        }
        return (unsafeBitCast(configuration, to: (any AssessmentModeConfiguration.Type).self), assertion)
    }()

    /// A Boolean value that indicates whether macOS lets the app hide these items.
    static var isSupported: Bool {
        classes != nil
    }

    /// Hides the given items, and shows the others.
    ///
    /// - Returns: A Boolean value that indicates whether anything was changed.
    @discardableResult
    func hide(_ items: Set<SystemItem>) -> Bool {
        // While the menu bar is restricted, only these apps can show items.
        let apps = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            .union(SystemItem.hostBundleIDs)
            .union([Constants.bundleIdentifier])

        guard items != requestedItems || (!hiddenItems.isEmpty && !apps.isSubset(of: allowedApps)) else {
            return false
        }

        let previous = assertion
        requestedItems = items
        allowedApps = apps
        assertion = nil
        wasRejected = false

        if !items.isEmpty {
            logger.debug("Hiding \(items.map(\.displayName).sorted(), privacy: .public)")
            activate()
        }

        if let previous {
            Task {
                // Every item would appear for a moment if there was a gap.
                try? await Task.sleep(for: .milliseconds(100))
                previous.invalidate()
            }
        }

        return true
    }

    /// Asks macOS to apply the restriction.
    private func activate() {
        guard let classes = Self.classes else {
            return
        }

        let allowedItems = SystemItem.restrictableItems.subtracting(requestedItems)
        let configuration = classes.configuration.init(
            items: allowedItems.map { NSNumber(value: $0.rawValue) },
            apps: Array(allowedApps)
        )
        let assertion = unsafeBitCast(classes.assertion.init(), to: (any AssessmentModeAssertion).self)
        self.assertion = assertion

        assertion.activate(configuration: configuration) { [weak self] error in
            guard let error else {
                return
            }
            let description = error.localizedDescription
            Task { @MainActor in
                guard let self, self.assertion === assertion else {
                    return
                }
                self.logger.error("Error hiding items: \(description, privacy: .public)")
                self.assertion = nil
                self.wasRejected = true
            }
        }
    }
}

// MARK: - Private Interfaces

/// The interface of the private class `MBAssessmentModeConfiguration`.
@objc private protocol AssessmentModeConfiguration {
    /// Creates a configuration with the items and apps to allow.
    @objc(initWithAllowedSystemItems:allowedBundleIdentifiers:)
    init(items: [NSNumber], apps: [String])
}

/// The interface of the private class `MBAssessmentModeAssertion`.
@objc private protocol AssessmentModeAssertion {
    /// Applies a configuration.
    @objc(activateWithConfiguration:completionHandler:)
    func activate(configuration: Any, completion: @escaping @Sendable (NSError?) -> Void)

    /// Lifts the restriction.
    @objc func invalidate()
}
