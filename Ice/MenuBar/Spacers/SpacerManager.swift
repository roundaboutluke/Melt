//
//  SpacerManager.swift
//  Melt
//

import Cocoa
import Combine
import OSLog

/// An item that separates or labels groups of other items.
struct MenuBarSpacer: Hashable, Codable, Identifiable {
    static let widthRange: ClosedRange<Double> = 4...100

    var id = UUID()

    /// The text or emoji to display. If it's empty, the spacer is blank.
    var text = ""

    /// The width of the spacer. Only applies if it's blank.
    var width = 20.0
}

/// Manager for the spacers in the menu bar.
///
/// Like any other item, spacers can be moved by ⌘ Command + dragging them.
@MainActor
final class SpacerManager: ObservableObject {
    @Published var spacers = [MenuBarSpacer]()

    private var statusItems = [UUID: NSStatusItem]()
    private var cancellables = Set<AnyCancellable>()

    func performSetup() {
        if let data = Defaults.data(forKey: .spacers) {
            do {
                spacers = try JSONDecoder().decode([MenuBarSpacer].self, from: data)
            } catch {
                Logger.serialization.error("Error decoding spacers: \(error, privacy: .public)")
            }
        }
        $spacers
            .removeDuplicates()
            .sink { [weak self] spacers in
                self?.updateStatusItems(for: spacers)
            }
            .store(in: &cancellables)
        $spacers
            .dropFirst()
            .removeDuplicates()
            .encode(encoder: JSONEncoder())
            .sink { _ in } receiveValue: { data in
                Defaults.set(data, forKey: .spacers)
            }
            .store(in: &cancellables)
    }

    private func updateStatusItems(for spacers: [MenuBarSpacer]) {
        for id in statusItems.keys where !spacers.contains(where: { $0.id == id }) {
            if let item = statusItems.removeValue(forKey: id) {
                NSStatusBar.system.removeStatusItem(item)
            }
        }
        for spacer in spacers {
            let item = statusItems[spacer.id] ?? makeStatusItem(for: spacer)
            item.button?.title = spacer.text
            item.length = spacer.text.isEmpty ? spacer.width : NSStatusItem.variableLength
        }
    }

    private func makeStatusItem(for spacer: MenuBarSpacer) -> NSStatusItem {
        // macOS uses the name to remember the position.
        let name = "Melt.Spacer.\(spacer.id)"
        if ControlItemDefaults[.preferredPosition, name] == nil {
            // By default, new items are added next to the hidden ones.
            ControlItemDefaults[.preferredPosition, name] = SectionDivider.position(after: "Hidden")
        }
        let item = NSStatusBar.system.statusItem(withLength: 0)
        item.autosaveName = name
        item.button?.setAccessibilityIdentifier(name)
        item.button?.setAccessibilityLabel("Spacer")
        statusItems[spacer.id] = item
        return item
    }
}
