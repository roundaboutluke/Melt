//
//  PictureStore.swift
//  Melt
//

import AppKit
import OSLog

/// Keeps the pictures of hidden items between launches.
///
/// A picture can only be taken while an item is visible. Without this, items
/// whose app opens after Melt would be represented by the icon of their app.
/// The pictures never leave the Mac, and macOS may delete them at any time.
enum PictureStore {
    private static let directory = URL.cachesDirectory
        .appending(path: Constants.bundleIdentifier)
        .appending(path: "Pictures")

    /// Saves pictures, replacing the ones of the same items.
    @concurrent
    nonisolated static func save(_ pictures: [MenuBarItemTag: MenuBarItemImageCache.CapturedImage]) async {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for (tag, picture) in pictures {
                let representation = NSBitmapImageRep(cgImage: picture.cgImage)
                // The size in points determines the scale.
                representation.size = CGSize(
                    width: CGFloat(picture.cgImage.width) / picture.scale,
                    height: CGFloat(picture.cgImage.height) / picture.scale
                )
                try representation.representation(using: .png, properties: [:])?
                    .write(to: directory.appending(path: fileName(for: tag)), options: .atomic)
            }
        } catch {
            Logger.default.error("Error saving pictures: \(error, privacy: .public)")
        }
    }

    /// Returns all saved pictures.
    static func load() -> [MenuBarItemTag: MenuBarItemImageCache.CapturedImage] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var pictures = [MenuBarItemTag: MenuBarItemImageCache.CapturedImage]()
        for file in files where file.pathExtension == "png" {
            guard
                let name = file.deletingPathExtension().lastPathComponent.removingPercentEncoding,
                let tag = MenuBarItemTag(name),
                let data = try? Data(contentsOf: file),
                let representation = NSBitmapImageRep(data: data),
                let image = representation.cgImage,
                representation.size.width > 0
            else {
                continue
            }
            let scale = (CGFloat(image.width) / representation.size.width).rounded()
            pictures[tag] = .init(cgImage: image, scale: max(1, scale))
        }
        return pictures
    }

    private static func fileName(for tag: MenuBarItemTag) -> String {
        let name = tag.description.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return name + ".png"
    }
}
