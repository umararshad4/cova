import AppKit

/// Clipboard history, searchable, with text pulled out of images on device.
@MainActor
final class ClipboardDroplet: Droplet {
    let id = "clipboard"
    let title = L("Clipboard")
    let symbol = "clock.arrow.circlepath"
    let summary = L("Keeps what you copy, searchable — including text recognised inside images.")

    let enabled = Pref(key: "clipboard.enabled", path: \Settings.clipboardEnabled)
    let slots = ["clipboard"]

    var state = DropletState()

    private let store = ClipboardStore.shared

    func attach(to context: DropletContext) {
        state.context = context
        store.onCapture = { [weak self] entry in
            guard let self, self.ctx.settings.clipboardHUDOnCopy else { return }
            self.ctx.islands.push(.clipboard(entry.kind))
        }
    }

    func apply(_ settings: Settings) {
        store.maxItems = settings.clipboardMaxItems
        store.maxBytes = settings.clipboardMaxMegabytes * 1_024 * 1_024
        store.retentionDays = settings.clipboardRetentionDays
        store.excludedApps = settings.clipboardExcludedApps
        store.ocrEnabled = settings.ocrEnabled
    }

    func start() { store.start() }

    func stop() { store.stop() }

    /// The 4 Hz poll has no business running behind a hidden island. Same gate the camera poll uses.
    func presentationDidChange() {
        guard isRunning else { return }
        store.setWatching(ctx.effectsActive)
    }
}
