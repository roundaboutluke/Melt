//
//  MenuBarItemImageCache.swift
//  Ice
//

import Cocoa
import Combine

/// Cache for menu bar item images.
///
/// Pictures of items require screen recording permissions, and can only be
/// taken while an item is visible. Items without a picture are represented by
/// the icon of their app instead.
@MainActor
final class MenuBarItemImageCache: ObservableObject {
    /// A picture of a menu bar item.
    struct CapturedImage: Hashable {
        /// The base image.
        let cgImage: CGImage

        /// The scale factor of the image at the time of capture.
        let scale: CGFloat

        /// The base image, converted to an `NSImage` and applying ``scale``.
        var nsImage: NSImage {
            NSImage(cgImage: cgImage, size: CGSize(
                width: CGFloat(cgImage.width) / scale,
                height: CGFloat(cgImage.height) / scale
            ))
        }
    }

    /// The pictures, keyed by the tags of their items.
    @Published private(set) var images = [MenuBarItemTag: CapturedImage]()

    /// The shared app state.
    private weak var appState: AppState?

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    /// Sets up the cache.
    func performSetup(with appState: AppState) {
        self.appState = appState

        appState.itemManager.$itemCache
            .removeDuplicates()
            .replace(with: ())
            .merge(with: Timer.publish(every: 3, tolerance: 1, on: .main, in: .default).autoconnect().replace(with: ()))
            .throttle(for: 0.5, scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] in
                Task {
                    await self?.updateCache()
                }
            }
            .store(in: &cancellables)
    }

    /// Returns the image that represents an item.
    func image(for item: MenuBarItem) -> NSImage {
        images[item.tag]?.nsImage ?? item.fallbackImage
    }

    /// Takes pictures of the items that need one.
    func updateCache() async {
        guard
            let appState,
            ScreenCapture.cachedCheckPermissions(),
            // Items may overlap while they're being moved.
            !appState.itemManager.lastMoveOperationOccurred(within: .seconds(1)),
            let displayID = appState.itemManager.itemCache.displayID,
            let screen = NSScreen.screens.first(where: { $0.displayID == displayID })
        else {
            return
        }

        let state = appState.navigationState
        let isInterfaceVisible = state.isIceBarPresented || state.isSearchPresented || state.isSettingsPresented
        let items = appState.itemManager.itemCache.managedItems.filter { item in
            // Once an item is hidden it's too late to take its picture, so
            // make sure that there is one, even if it's not needed right now.
            item.isOnScreen && (isInterfaceVisible || images[item.tag] == nil)
        }
        guard
            !items.isEmpty,
            let window = WindowInfo.menuBarAgentWindow(for: displayID),
            let capture = await ScreenCapture.capture(
                [window.windowID],
                in: window.bounds,
                scale: screen.backingScaleFactor
            )
        else {
            return
        }

        let scale = screen.backingScaleFactor
        var newImages = images
        for item in items {
            let bounds = item.bounds.offsetBy(dx: -window.bounds.minX, dy: -window.bounds.minY)
            let cropRect = bounds.applying(CGAffineTransform(scaleX: scale, y: scale))
            if let image = capture.cropping(to: cropRect), !image.isTransparent() {
                newImages[item.tag] = CapturedImage(cgImage: image, scale: scale)
            }
        }
        if images != newImages {
            images = newImages
        }
    }
}
