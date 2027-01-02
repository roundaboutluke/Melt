//
//  MenuBarItemClick.swift
//  Ice
//

import CoreGraphics

/// Simulates clicks on menu bar items.
@MainActor
enum MenuBarItemClick {
    /// Clicks at a point, then puts the cursor back.
    static func perform(at point: CGPoint, button: CGMouseButton) async {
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

    /// Waits until the user isn't clicking or dragging anything.
    private static func waitUntilMouseIsFree() async {
        for _ in 0..<100 where MouseHelpers.isButtonPressed() {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Posts a mouse event.
    private static func post(_ type: CGEventType, at point: CGPoint, button: CGMouseButton) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.flags = []
        event?.post(tap: .cghidEventTap)
    }
}
