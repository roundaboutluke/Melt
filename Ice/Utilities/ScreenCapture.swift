//
//  ScreenCapture.swift
//  Ice
//

import CoreGraphics
import OSLog
import ScreenCaptureKit

/// A namespace for screen capture operations.
enum ScreenCapture {

    // MARK: Permissions

    /// Returns a Boolean value that indicates whether the app has screen
    /// capture permissions.
    static func checkPermissions() -> Bool {
        // Other processes' window titles are only available with permissions.
        // The system's own windows are the exception.
        let hasTitle = WindowInfo.createWindows(option: .onScreen).contains { window in
            window.layer == kCGNormalWindowLevel &&
            window.owningApplication != .current &&
            window.owningApplication?.activationPolicy == .regular &&
            window.title?.isEmpty == false
        }
        if hasTitle {
            return true
        }
        // CGPreflightScreenCaptureAccess() only returns an initial value,
        // but we can use it as a fallback.
        return CGPreflightScreenCaptureAccess()
    }

    /// Returns a Boolean value that indicates whether the app has screen
    /// capture permissions.
    ///
    /// This function caches its initial result and returns it on subsequent
    /// calls. Pass `true` to the `reset` parameter to replace the cached
    /// result with a newly computed value.
    static func cachedCheckPermissions(reset: Bool = false) -> Bool {
        enum Context {
            static var cachedResult: Bool?
        }
        if !reset, let result = Context.cachedResult {
            return result
        }
        let result = checkPermissions()
        Context.cachedResult = result
        return result
    }

    /// Requests screen capture permissions.
    static func requestPermissions() {
        // CGRequestScreenCaptureAccess() adds the app to the list in System
        // Settings, but doesn't always show a prompt. Accessing
        // SCShareableContent does.
        CGRequestScreenCaptureAccess()
        SCShareableContent.getWithCompletionHandler { _, _ in }
    }

    // MARK: Capture Window(s)

    /// Captures an image of windows.
    ///
    /// - Parameters:
    ///   - windowIDs: The identifiers of the windows to capture.
    ///   - bounds: The bounds to capture, specified in screen coordinates.
    ///     They must be inside a single display.
    ///   - scale: The number of pixels per point.
    static func capture(_ windowIDs: [CGWindowID], in bounds: CGRect, scale: CGFloat) async -> CGImage? {
        guard cachedCheckPermissions() else {
            return nil // Trying anyway would prompt the user.
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let windows = content.windows.filter { windowIDs.contains($0.windowID) }
            guard
                !windows.isEmpty,
                let display = content.displays.first(where: { $0.frame.contains(bounds) })
            else {
                return nil
            }
            let configuration = SCStreamConfiguration()
            configuration.sourceRect = bounds.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
            configuration.width = Int(bounds.width * scale)
            configuration.height = Int(bounds.height * scale)
            configuration.showsCursor = false
            configuration.backgroundColor = .clear
            return try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(display: display, including: windows),
                configuration: configuration
            )
        } catch {
            Logger.default.error("Screen capture failed: \(error, privacy: .public)")
            return nil
        }
    }

    /// Captures the topmost row of a display, as it appears behind the items
    /// in the menu bar.
    static func captureMenuBarBackground(of display: CGDirectDisplayID) async -> CGImage? {
        let windows = WindowInfo.createWindows(option: .onScreen)
        guard
            let menuBarWindow = WindowInfo.menuBarWindow(from: windows, for: display),
            let wallpaperWindow = WindowInfo.wallpaperWindow(from: windows, for: display)
        else {
            return nil
        }
        let bounds = withMutableCopy(of: wallpaperWindow.bounds) { $0.size.height = 1 }
        return await capture([menuBarWindow.windowID, wallpaperWindow.windowID], in: bounds, scale: 1)
    }
}
