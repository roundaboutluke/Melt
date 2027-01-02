//
//  ProtectedFile.swift
//  Ice
//

import Cocoa
import OSLog

/// A file in which macOS keeps its settings for the menu bar.
///
/// Other apps can't access these, unless the user chooses them in an Open
/// panel. That only grants access to the chosen file, and nothing else.
@MainActor
enum ProtectedFile: String, CaseIterable {
    /// The switches of "Allow in the Menu Bar" in System Settings.
    case allowList
    /// The order of the items.
    case positions

    /// The logger for file access.
    private static let logger = Logger(category: "ProtectedFile")

    /// The domain to use with `CFPreferences`.
    ///
    /// Given a path, it uses that file, and macOS is still told about changes.
    nonisolated var preferencesDomain: String {
        let (container, name) = switch self {
        case .allowList: ("group.com.apple.controlcenter", "group.com.apple.controlcenter")
        case .positions: ("com.apple.MenuBar", "com.apple.MenuBar")
        }
        return NSHomeDirectory() + "/Library/Group Containers/\(container)/Library/Preferences/\(name)"
    }

    /// The URL of the file.
    nonisolated var url: URL {
        URL(filePath: preferencesDomain + ".plist")
    }

    /// A Boolean value that indicates whether the file can be accessed.
    nonisolated var isAccessible: Bool {
        let descriptor = open(url.path(percentEncoded: false), O_RDONLY)
        guard descriptor >= 0 else {
            return false
        }
        close(descriptor)
        return true
    }

    /// The key that the access to the file is stored with.
    private var bookmarkKey: String {
        "Bookmark \(rawValue)"
    }

    /// Restores the access that was granted before.
    ///
    /// macOS usually remembers it by itself.
    func restoreAccess() {
        guard !isAccessible, let data = UserDefaults.standard.data(forKey: bookmarkKey) else {
            return
        }
        do {
            var isStale = false
            let url = try URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
            _ = url.startAccessingSecurityScopedResource()
            Self.logger.debug("Restored access to \(rawValue, privacy: .public): \(isAccessible)")
        } catch {
            Self.logger.error("Error restoring access to \(rawValue, privacy: .public): \(error, privacy: .public)")
        }
    }

    /// Asks the user to choose the file.
    func requestAccess() {
        let panel = NSOpenPanel()
        let delegate = PanelDelegate(url: url)
        panel.delegate = delegate
        panel.directoryURL = url.deletingLastPathComponent()
        panel.message = "Select “\(url.lastPathComponent)”, then click Allow. Melt can't access any other file in this folder."
        panel.prompt = "Allow"
        NSApp.activate()
        panel.begin { response in
            withExtendedLifetime(delegate) { }
            guard response == .OK, let url = panel.url else {
                return
            }
            do {
                let data = try url.bookmarkData(options: .withSecurityScope)
                UserDefaults.standard.set(data, forKey: bookmarkKey)
            } catch {
                Self.logger.error("Error saving access to \(rawValue, privacy: .public): \(error, privacy: .public)")
            }
            Self.logger.debug("The user chose \(rawValue, privacy: .public): \(isAccessible)")
        }
    }

    /// Makes sure that only the right file can be chosen.
    private final class PanelDelegate: NSObject, NSOpenSavePanelDelegate {
        private let path: String

        init(url: URL) {
            self.path = url.standardizedFileURL.path(percentEncoded: false)
        }

        func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
            let path = url.standardizedFileURL.path(percentEncoded: false)
            return path == self.path || self.path.hasPrefix(path.hasSuffix("/") ? path : path + "/")
        }
    }
}
