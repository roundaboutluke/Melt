//
//  AXElement.swift
//  Melt
//

import ApplicationServices

/// A thin wrapper around an accessibility element.
///
/// Every call is a round trip to another process and may block until the
/// timeout, so elements should be read off the main thread. `AXUIElement` is
/// immutable and documented as thread safe.
struct AXElement: @unchecked Sendable {
    let element: AXUIElement

    init(_ element: AXUIElement) {
        self.element = element
    }

    /// Creates an element for an app. Elements obtained from it share the timeout.
    init(pid: pid_t, timeout: Float) {
        self.element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, timeout)
    }

    private func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private func string(_ attribute: String) -> String? {
        guard let string = value(attribute) as? String, !string.isEmpty else {
            return nil
        }
        return string
    }

    var identifier: String? { string(kAXIdentifierAttribute) }
    var role: String? { string(kAXRoleAttribute) }

    /// The best available human-readable text.
    var label: String? {
        string(kAXDescriptionAttribute) ?? string(kAXTitleAttribute) ?? string(kAXHelpAttribute)
    }

    var pid: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    var frame: CGRect? {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard
            let originValue = value(kAXPositionAttribute), CFGetTypeID(originValue) == AXValueGetTypeID(),
            let sizeValue = value(kAXSizeAttribute), CFGetTypeID(sizeValue) == AXValueGetTypeID(),
            // swiftlint:disable force_cast
            AXValueGetValue(originValue as! AXValue, .cgPoint, &origin),
            AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
            // swiftlint:enable force_cast
        else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    var children: [AXElement] { elements(kAXChildrenAttribute) }

    var windows: [AXElement] { elements(kAXWindowsAttribute) }

    /// The element that contains an app's menu bar items.
    var extrasMenuBar: AXElement? {
        guard let value = value(kAXExtrasMenuBarAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        // swiftlint:disable:next force_cast
        return AXElement(value as! AXUIElement)
    }

    var actions: [String] {
        var names: CFArray?
        AXUIElementCopyActionNames(element, &names)
        return names as? [String] ?? []
    }

    /// Performs an action.
    ///
    /// Opening a menu keeps the other app busy until the menu closes, so it
    /// can't answer and the call times out. That counts as success.
    func perform(_ action: String) -> Bool {
        AXUIElementSetMessagingTimeout(element, 0.5)
        let error = AXUIElementPerformAction(element, action as CFString)
        return error == .success || error == .cannotComplete
    }

    private func elements(_ attribute: String) -> [AXElement] {
        (value(attribute) as? [AXUIElement] ?? []).map(AXElement.init)
    }
}
