//
//  MenuBarItemDrag.swift
//  Melt
//

import CoreGraphics

/// Simulates mouse input on menu bar items.
@MainActor
enum MenuBarItemDrag {
    /// Drags the item at a point to another horizontal position.
    static func perform(from start: CGPoint, toX x: CGFloat) async {
        await waitUntilMouseIsFree()
        let original = MouseHelpers.locationCoreGraphics
        let originalFlags = CGEventSource.flagsState(.hidSystemState)
        let end = CGPoint(x: x, y: start.y)

        MouseHelpers.hideCursor()
        post(.leftMouseDown, at: start, flags: .maskCommand)
        try? await Task.sleep(for: .milliseconds(50))
        let steps = 10
        for step in 1...steps {
            let progress = CGFloat(step) / CGFloat(steps)
            post(.leftMouseDragged, at: CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y), flags: .maskCommand)
            try? await Task.sleep(for: .milliseconds(15))
        }
        // Always release the button, or the user would be left dragging.
        post(.leftMouseUp, at: end, flags: .maskCommand)
        restoreFlags(originalFlags)
        if let original {
            MouseHelpers.warpCursor(to: original)
        }
        MouseHelpers.showCursor()
    }

    /// Clicks at a point, then puts the cursor back.
    static func click(at point: CGPoint, button: CGMouseButton) async {
        await waitUntilMouseIsFree()
        let original = MouseHelpers.locationCoreGraphics
        MouseHelpers.hideCursor()
        post(button == .left ? .leftMouseDown : .rightMouseDown, at: point, button: button)
        try? await Task.sleep(for: .milliseconds(20))
        post(button == .left ? .leftMouseUp : .rightMouseUp, at: point, button: button)
        // The click ends up at the cursor's position if it's moved too early.
        try? await Task.sleep(for: .milliseconds(50))
        if let original {
            MouseHelpers.warpCursor(to: original)
        }
        MouseHelpers.showCursor()
    }

    /// Restores the state of the modifier keys.
    ///
    /// The system takes the flags of simulated events for the state of the
    /// keyboard. Without this, every later click would be a ⌘ Command + click,
    /// until the user presses the actual key.
    private static func restoreFlags(_ flags: CGEventFlags) {
        let event = CGEvent(source: nil)
        event?.type = .flagsChanged
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    /// Interfering with a click or drag of the user could do anything.
    private static func waitUntilMouseIsFree() async {
        for _ in 0..<100 where MouseHelpers.isButtonPressed() {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func post(
        _ type: CGEventType,
        at point: CGPoint,
        button: CGMouseButton = .left,
        flags: CGEventFlags = []
    ) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}
