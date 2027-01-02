//
//  SpacerManager.swift
//  Ice
//

import Cocoa
import Combine
import OSLog

/// An item that separates or labels groups of other items.
struct MenuBarSpacer: Hashable, Codable, Identifiable {
    /// The range of possible widths.
    static let widthRange: ClosedRange<Double> = 4...100

    /// The identifier of the spacer.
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
    /// The spacers in the menu bar.
    @Published var spacers = [MenuBarSpacer]()

    /// The status items of the spacers, keyed by their identifiers.
    private var statusItems = [UUID: NSStatusItem]()

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    /// Performs the initial setup of the manager.
    func performSetup() {
        if let data = Defaults.data(forKey: .spacers) {
            do {
                spacers = try JSONDecoder().decode([MenuBarSpacer].self, from: data)
            } catch {
                Logger.serialization.error("Error decoding spacers: \(error, privacy: .public)")
            }
        }
        configureCancellables()
    }

    /// Configures the internal observers for the manager.
    private func configureCancellables() {
        var c = Set<AnyCancellable>()

        $spacers
            .removeDuplicates()
            .sink { [weak self] spacers in
                self?.updateStatusItems(for: spacers)
            }
            .store(in: &c)

        $spacers
            .dropFirst()
            .removeDuplicates()
            .encode(encoder: JSONEncoder())
            .sink { _ in } receiveValue: { data in
                Defaults.set(data, forKey: .spacers)
            }
            .store(in: &c)

        cancellables = c
    }

    /// Makes the status items match the given spacers.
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

    /// Adds a status item to the menu bar.
    private func makeStatusItem(for spacer: MenuBarSpacer) -> NSStatusItem {
        // macOS uses the name to remember the position.
        let name = "Melt.Spacer.\(spacer.id)"
        let item = NSStatusBar.system.statusItem(withLength: 0)
        item.autosaveName = name
        item.button?.setAccessibilityIdentifier(name)
        item.button?.setAccessibilityLabel("Spacer")
        statusItems[spacer.id] = item
        return item
    }
}
