import AppKit

/// The file shelf: drop onto the notch, drag back out, or shake mid-drag for a floating basket.
@MainActor
final class ShelfDroplet: Droplet {
    let id = "shelf"
    let title = L("Shelf")
    let symbol = "tray.full"
    let summary = L("Park files on the notch and drag them out anywhere. Shake mid-drag for a basket.")

    let enabled = Pref(key: "shelf.enabled", path: \Settings.shelfEnabled)
    let killSwitch: FeatureFlags.Feature? = .shelf
    let slots = ["shelf"]
    /// Bookmark resolution can hit TCC and an offline volume, and nothing should wait behind it.
    let startDelay: Duration? = .milliseconds(400)

    var state = DropletState()

    private let store = ShelfStore.shared
    private let watcher = DragWatcher()
    private lazy var basket = BasketPanel()

    /// Surfaced in Settings › Privacy. Global *mouse* monitors need no permission, unlike keyboard
    /// ones — but that is an Apple behaviour, not a guarantee, so make it visible if it ever stops.
    var receivingMouseEvents: Bool { watcher.eventsSeen > 0 }

    func attach(to context: DropletContext) {
        state.context = context

        watcher.onBegin = { [weak self] payload in
            self?.ctx.islands.armDropZones(payload)
        }
        watcher.onShake = { [weak self] point in
            guard let self else { return }
            self.basket.present(
                at: point,
                suppressedIn: self.ctx.islands.armedDropZoneFrames.first { $0.contains(point) }
            )
        }
        watcher.onEnd = { [weak self] in
            self?.ctx.islands.disarmDropZones()
            self?.basket.dismiss()
        }
        basket.onDrop = { [weak self] pasteboard in self?.accept(pasteboard) ?? false }
    }

    func apply(_ settings: Settings) {
        store.maxItems = settings.shelfMaxItems
        store.removeOnDragOut = settings.shelfRemoveOnDragOut
        watcher.sensitivity = settings.basketShakeSensitivity
        ctx.islands.setShelfBadge(settings.shelfBadgeEnabled)
    }

    /// Called by `AppDelegate` when it builds a drop zone, and by the basket. One store, two doors.
    @discardableResult
    func accept(_ pasteboard: NSPasteboard) -> Bool {
        let added = store.add(pasteboard: pasteboard)
        guard added > 0 else { return false }
        ctx.sound.play(.downloadComplete)
        ctx.islands.push(.shelf(count: added))
        ctx.islands.disarmDropZones()
        return true
    }

    func start() {
        store.load()
        watcher.start()
    }

    func stop() {
        watcher.stop()
        basket.dismiss(after: 0)
        ctx.islands.disarmDropZones()
        store.save()
    }
}
