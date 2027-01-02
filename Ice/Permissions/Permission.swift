//
//  Permission.swift
//  Ice
//

import Combine
import Cocoa
import SwiftUI

// MARK: - Permission

/// An object that encapsulates the behavior of checking for and requesting
/// a specific permission for the app.
@MainActor
class Permission: ObservableObject, Identifiable {
    /// A Boolean value that indicates whether the app has this permission.
    @Published private(set) var hasPermission = false

    /// The title of the permission.
    let title: String

    /// Descriptive details for the permission.
    let details: [String]

    /// A Boolean value that indicates if the app can work without this permission.
    let isRequired: Bool

    /// The title of the button that requests the permission.
    var requestTitle: LocalizedStringKey { "Grant Permission" }

    /// The URL of the settings pane to open.
    private let settingsURL: URL?

    /// The function that checks permissions.
    private let check: () -> Bool

    /// The function that requests permissions.
    private let request: () -> Void

    /// Observer that runs on a timer to check permissions.
    private var timerCancellable: AnyCancellable?

    /// Observer that observes the ``hasPermission`` property.
    private var hasPermissionCancellable: AnyCancellable?

    /// Creates a permission.
    ///
    /// - Parameters:
    ///   - title: The title of the permission.
    ///   - details: Descriptive details for the permission.
    ///   - isRequired: A Boolean value that indicates if the app can work without this permission.
    ///   - settingsURL: The URL of the settings pane to open.
    ///   - check: A function that checks permissions.
    ///   - request: A function that requests permissions.
    init(
        title: String,
        details: [String],
        isRequired: Bool,
        settingsURL: URL?,
        check: @escaping () -> Bool,
        request: @escaping () -> Void
    ) {
        self.title = title
        self.details = details
        self.isRequired = isRequired
        self.settingsURL = settingsURL
        self.check = check
        self.request = request
        self.hasPermission = check()
        configureCancellables()
    }

    /// Sets up the internal observers for the permission.
    private func configureCancellables() {
        timerCancellable = Timer.publish(every: 1, on: .main, in: .default)
            .autoconnect()
            .merge(with: Just(.now))
            .sink { [weak self] _ in
                guard let self else {
                    return
                }
                let newValue = check()
                if hasPermission != newValue {
                    hasPermission = newValue
                }
            }
    }

    /// Performs the request and opens the System Settings app to the appropriate pane.
    func performRequest() {
        // The checks are stopped once the app is set up.
        configureCancellables()
        request()
        if let settingsURL {
            NSWorkspace.shared.open(settingsURL)
        }
    }

    /// Asynchronously waits for the app to be granted this permission.
    func waitForPermission() async {
        configureCancellables()
        guard !hasPermission else {
            return
        }
        return await withCheckedContinuation { continuation in
            hasPermissionCancellable = $hasPermission.sink { [weak self] hasPermission in
                guard let self else {
                    continuation.resume()
                    return
                }
                if hasPermission {
                    hasPermissionCancellable?.cancel()
                    continuation.resume()
                }
            }
        }
    }

    /// Stops running the permission check.
    func stopCheck() {
        timerCancellable?.cancel()
        timerCancellable = nil
        hasPermissionCancellable?.cancel()
        hasPermissionCancellable = nil
    }
}

// MARK: - AccessibilityPermission

final class AccessibilityPermission: Permission {
    override var requestTitle: LocalizedStringKey {
        Self.isOverride ? "Open System Settings" : super.requestTitle
    }

    /// A Boolean value that indicates whether macOS has moved this permission
    /// to "System & App Protection Override". It doesn't ask for that one, so
    /// the user has to add the app.
    private static let isOverride = if #available(macOS 27.3, *) { true } else { false }

    init() {
        super.init(
            title: Self.isOverride ? "System & App Protection Override" : "Accessibility",
            details: [
                "Get real-time information about the menu bar.",
                "Open menu bar items.",
            ] + (Self.isOverride ? [
                "For this, click +, choose Melt, then “Override System Protections”.",
            ] : []),
            isRequired: true,
            settingsURL: Self.isOverride
                ? URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                : nil,
            check: {
                AXHelpers.isProcessTrusted()
            },
            request: {
                AXHelpers.isProcessTrusted(prompt: true)
            }
        )
    }
}

// MARK: - ScreenRecordingPermission

final class ScreenRecordingPermission: Permission {
    init() {
        super.init(
            title: "Screen Recording",
            details: [
                "Show pictures of menu bar items instead of app icons.",
                "Match the color of the menu bar and wallpaper.",
            ],
            isRequired: false,
            settingsURL: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"),
            check: {
                ScreenCapture.cachedCheckPermissions(reset: true)
            },
            request: {
                ScreenCapture.requestPermissions()
            }
        )
    }
}

// MARK: - FilePermission

/// The permission to access one of the files in which macOS keeps its
/// settings for the menu bar.
final class FilePermission: Permission {
    override var requestTitle: LocalizedStringKey { "Choose File…" }

    init(_ file: ProtectedFile) {
        file.restoreAccess()
        super.init(
            title: file.title,
            details: file.details,
            isRequired: true,
            settingsURL: nil,
            check: {
                file.isAccessible
            },
            request: {
                file.requestAccess()
            }
        )
    }
}

private extension ProtectedFile {
    var title: String {
        switch self {
        case .allowList: "Menu Bar Switches"
        case .positions: "Menu Bar Order"
        }
    }

    var details: [String] {
        switch self {
        case .allowList:
            [
                "Hide items the way System Settings does.",
                "For this, choose the file that stores its switches.",
            ]
        case .positions:
            [
                "Change the order of items, without dragging them.",
                "For this, choose the file that stores their positions.",
            ]
        }
    }
}
