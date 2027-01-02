//
//  MenuBarItemImageCache.swift
//  Ice
//

import Cocoa
import Combine

/// Cache for menu bar item images.
///
/// Pictures of items require screen recording permissions, and can only be
/// taken while an item is visible. Pictures of hidden items are kept between
/// launches. Items without a picture are represented by the icon of their app.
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

    /// The items whose pictures were taken since the app was launched.
    private var capturedTags = Set<MenuBarItemTag>()

    /// How often it was tried to take a picture of an item, as some are blank.
    private var attempts = [MenuBarItemTag: Int]()

    /// The pictures that were last saved.
    private var savedImages = [MenuBarItemTag: CapturedImage]()

    /// The shared app state.
    private weak var appState: AppState?

    /// Storage for internal observers.
    private var cancellables = Set<AnyCancellable>()

    /// Sets up the cache.
    func performSetup(with appState: AppState) {
        self.appState = appState

        if ScreenCapture.cachedCheckPermissions() {
            images = PictureStore.load()
            savedImages = images
        }

        configureCancellables(with: appState)
    }

    /// Configures the internal observers for the cache.
    private func configureCancellables(with appState: AppState) {
        var c = Set<AnyCancellable>()

        $images.replace(with: ())
            .merge(with: appState.itemManager.$itemCache.replace(with: ()))
            .debounce(for: 2, scheduler: DispatchQueue.main)
            .sink { [weak self] in
                self?.savePictures()
            }
            .store(in: &c)

        appState.itemManager.$itemCache
            .removeDuplicates()
            .replace(with: ())
            .merge(
                with: Timer.publish(every: 3, tolerance: 1, on: .main, in: .default).autoconnect()
                    .filter { [weak appState] _ in appState?.navigationState.isShowingItems == true }
                    .replace(with: ())
            )
            .throttle(for: 0.5, scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] in
                Task {
                    if self?.appState?.itemManager.isRearranging == true {
                        try? await Task.sleep(for: .milliseconds(700))
                    }
                    await self?.updateCache()
                }
            }
            .store(in: &c)

        cancellables = c
    }

    /// Returns the image that represents an item.
    func image(for item: MenuBarItem) -> NSImage {
        images[item.tag]?.nsImage ?? item.fallbackImage
    }

    /// Saves the pictures of hidden items.
    private func savePictures() {
        guard let cache = appState?.itemManager.itemCache else {
            return
        }
        let tags = (cache[.hidden] + cache[.alwaysHidden]).map(\.tag)
        let pictures = images.filter { tags.contains($0.key) && savedImages[$0.key] != $0.value }
        guard !pictures.isEmpty else {
            return
        }
        savedImages.merge(pictures) { $1 }
        Task {
            await PictureStore.save(pictures)
        }
    }

    /// Takes pictures of the items that need one.
    func updateCache() async {
        guard
            let appState,
            ScreenCapture.cachedCheckPermissions(),
            !appState.itemManager.isRearranging,
            let displayID = appState.itemManager.itemCache.displayID,
            let screen = NSScreen.screens.first(where: { $0.displayID == displayID })
        else {
            return
        }

        let isInterfaceVisible = appState.navigationState.isShowingItems
        let visibleItems = appState.itemManager.itemCache.managedItems.filter(\.isOnScreen)
        // Once an item is hidden it's too late to take its picture, so make
        // sure that there is one, even if it's not needed right now.
        let items = visibleItems.filter { item in
            (isInterfaceVisible || (!capturedTags.contains(item.tag) && attempts[item.tag, default: 0] < 3)) &&
            // These have an open menu, so they're highlighted.
            !appState.itemManager.isTemporarilyShown(item)
        }
        guard !items.isEmpty else {
            return
        }

        for item in items {
            attempts[item.tag, default: 0] += 1
        }

        // The items may have moved since they were cached, or may do so while
        // the picture is being taken. It would show a different item then.
        let positions = await MenuBarReader.drawnPositions(on: displayID)
        guard
            let window = WindowInfo.menuBarAgentWindow(for: displayID),
            let capture = await ScreenCapture.capture(
                [window.windowID],
                in: window.bounds,
                scale: screen.backingScaleFactor
            )
        else {
            return
        }

        let unchangedPositions = await MenuBarReader.drawnPositions(on: displayID).intersection(positions)
        guard !appState.itemManager.isRearranging else {
            return
        }

        let scale = screen.backingScaleFactor
        var newImages = images
        for item in items where unchangedPositions.contains(.init(pid: item.ownerPID, frame: item.bounds)) {
            let limits = Self.limits(of: item, among: visibleItems)
            let transform = CGAffineTransform(scaleX: scale, y: scale)
                .translatedBy(x: -window.bounds.minX, y: -window.bounds.minY)
            let cropRect = Self.drawnRect(
                in: capture,
                around: item.bounds.applying(transform),
                limits: limits.applying(transform)
            )
            if let image = capture.cropping(to: cropRect), !image.isTransparent() {
                newImages[item.tag] = CapturedImage(cgImage: image, scale: scale)
                capturedTags.insert(item.tag)
            }
        }
        if images != newImages {
            images = newImages
        }
    }

    /// Returns the area that an item can use without touching its neighbors.
    private static func limits(of item: MenuBarItem, among items: [MenuBarItem]) -> CGRect {
        let maximumOverflow: CGFloat = 8
        let leadingGap = items.map { item.bounds.minX - $0.bounds.maxX }.filter { $0 >= 0 }.min() ?? .infinity
        let trailingGap = items.map { $0.bounds.minX - item.bounds.maxX }.filter { $0 >= 0 }.min() ?? .infinity
        let leading = min(leadingGap / 2, maximumOverflow)
        let trailing = min(trailingGap / 2, maximumOverflow)
        return CGRect(
            x: item.bounds.minX - leading,
            y: item.bounds.minY,
            width: leading + item.bounds.width + trailing,
            height: item.bounds.height
        )
    }

    /// Extends an item's frame to contain everything that is drawn for it.
    ///
    /// Some items, such as the clock, are slightly wider than macOS says.
    private static func drawnRect(in capture: CGImage, around frame: CGRect, limits: CGRect) -> CGRect {
        func drawnWidth(from minX: CGFloat, to maxX: CGFloat, trimming edge: CGRectEdge) -> CGFloat {
            let rect = CGRect(x: minX, y: frame.minY, width: maxX - minX, height: frame.height).integral
            guard
                rect.width > 0,
                let image = capture.cropping(to: rect),
                !image.isTransparent()
            else {
                return 0
            }
            return CGFloat(image.trimmingTransparency(around: [edge])?.width ?? 0)
        }

        let leading = drawnWidth(from: limits.minX, to: frame.minX, trimming: .minXEdge)
        let trailing = drawnWidth(from: frame.maxX, to: limits.maxX, trimming: .maxXEdge)
        return CGRect(
            x: frame.minX - leading,
            y: frame.minY,
            width: leading + frame.width + trailing,
            height: frame.height
        )
    }
}
