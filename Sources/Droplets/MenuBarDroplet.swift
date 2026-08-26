import AppKit

/// Hides the menu bar items to the left of Tyland's own.
///
/// **How this actually works, because it is not obvious.** macOS gives an app no way to hide
/// another app's status item — there is no API, and there is no private one worth relying on. What
/// *is* possible is the trick every menu bar manager uses: create a second status item of your own
/// and let it grow. The menu bar lays items out right-to-left, so a wide item pushes everything to
/// its left off the edge of the screen. Collapsing it back brings them home.
///
/// The consequences are honest and worth stating in the UI rather than hiding:
///
/// - It hides items **to the left of Tyland's**, not arbitrary ones. Which items those are is
///   decided by dragging them in the menu bar with ⌘, exactly as macOS already works.
/// - It needs no Accessibility and no private API, which is why it does not break on macOS updates
///   the way scraping approaches do.
/// - It cannot hide anything to the *right* of ours, and it cannot hide the system items.
@MainActor
final class MenuBarDroplet: Droplet, ObservableObject {
    let id = "menuBar"
    let title = L("Menu bar")
    let symbol = "menubar.rectangle"
    let summary = L("Tuck away the menu bar items to the left of Tyland's, and bring them back.")

    let enabled = Pref(key: "menuBar.enabled", path: \Settings.menuBarEnabled)

    var state = DropletState()

    @Published private(set) var hidden = false

    /// The spacer. Wide enough to push a crowded menu bar off any display; the window server clips
    /// the rest, so overshooting costs nothing.
    private var spacer: NSStatusItem?
    private var autoHideToken: Heartbeat.Token?
    private var lastInteraction = Date()

    /// Collapse again after this long with the menu bar untouched. Zero means never.
    var autoHideAfter: TimeInterval = 0

    func attach(to context: DropletContext) { state.context = context }

    func apply(_ settings: Settings) {
        autoHideAfter = TimeInterval(settings.menuBarAutoHideSeconds)
        if settings.menuBarAutoHideSeconds == 0 { stopAutoHide() }
    }

    func start() {
        guard spacer == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: 0)
        item.button?.title = ""
        item.button?.image = nil
        // Not a click target: this item exists to occupy width, and a menu appearing when the user
        // clicks a blank stretch of menu bar reads as a glitch.
        item.button?.isEnabled = false
        item.isVisible = false
        spacer = item
        setHidden(false)
    }

    func stop() {
        stopAutoHide()
        if let spacer { NSStatusBar.system.removeStatusItem(spacer) }
        spacer = nil
        hidden = false
    }

    func toggle() { setHidden(!hidden) }

    func setHidden(_ value: Bool) {
        guard let spacer else { return }
        hidden = value
        spacer.isVisible = value
        // 10_000 pt is far wider than any menu bar; the window server clips it, and a value that
        // merely *usually* suffices would leave a couple of items peeking on an ultrawide.
        spacer.length = value ? 10_000 : 0
        lastInteraction = Date()
        // The clock runs while the bar is *revealed*, not while it is tucked: the thing worth
        // automating is going back to tidy after you clicked the item you went looking for.
        value ? stopAutoHide() : startAutoHide()
    }

    private func startAutoHide() {
        guard autoHideAfter > 0, autoHideToken == nil else { return }
        autoHideToken = Heartbeat.shared.subscribe(.slow) { [weak self] in self?.checkAutoHide() }
    }

    private func stopAutoHide() {
        if let autoHideToken { Heartbeat.shared.cancel(autoHideToken) }
        autoHideToken = nil
    }

    private func checkAutoHide() {
        guard !hidden, autoHideAfter > 0 else { return stopAutoHide() }
        // The pointer anywhere in the menu bar strip counts as still using it — re-tucking the bar
        // out from under someone's cursor is the fastest way to make a feature hated.
        if Self.pointerIsInMenuBar(NSEvent.mouseLocation, screens: NSScreen.screens) {
            lastInteraction = Date()
            return
        }
        guard Date().timeIntervalSince(lastInteraction) > autoHideAfter else { return }
        setHidden(true)
    }

    /// Pure so `--self-test` can drive it: getting this wrong either never re-tucks or re-tucks
    /// while the pointer is still on the bar.
    nonisolated static func pointerIsInMenuBar(_ point: CGPoint, screens: [NSScreen]) -> Bool {
        screens.contains { screen in
            point.x >= screen.frame.minX && point.x <= screen.frame.maxX
                && point.y <= screen.frame.maxY && point.y > screen.frame.maxY - menuBarHeight
        }
    }

    nonisolated static let menuBarHeight: CGFloat = 24

    /// Called when the user reveals the bar, so the auto-hide clock restarts.
    func reveal() {
        setHidden(false)
        lastInteraction = Date()
    }
}
