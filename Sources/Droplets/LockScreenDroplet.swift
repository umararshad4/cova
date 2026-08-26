import Foundation

/// Artwork, title and progress on the login window, drawn into a private CGS Space.
///
/// Off by default and marked experimental, because getting the Space level wrong can leave a window
/// over the login field. It carries a kill switch for the same reason: it is the feature most
/// likely to need switching off remotely after a macOS update.
@MainActor
final class LockScreenDroplet: Droplet {
    let id = "lockScreen"
    let title = L("Lock screen")
    let symbol = "lock.display"
    let summary = L("Shows what is playing on the login window. Experimental — uses private APIs.")

    let enabled = Pref(key: "lockScreenEnabled", path: \Settings.lockScreenEnabled)
    let isPro = true
    let killSwitch: FeatureFlags.Feature? = .lockScreen

    var state = DropletState()

    /// Raised while the lock screen owns the display, so the main island stands down.
    var onSuppressionChange: ((Bool) -> Void)?

    private var controller: LockScreenController?

    /// The controller renders one coordinator's state, so it is rebuilt whenever the primary island
    /// changes — a display being plugged in, or the display preference changing.
    func rebuild(for coordinator: IslandCoordinator) {
        if let controller, controller.coordinator === coordinator { return }
        controller?.stop()
        // The replacement has not been armed, so the bookkeeping has to agree. Without this the
        // next reconcile sees "already running", does nothing, and the lock screen silently never
        // comes back after a monitor is plugged in.
        state.isRunning = false
        let fresh = LockScreenController(coordinator: coordinator)
        fresh.onSuppressionChange = { [weak self] suppressed in
            self?.onSuppressionChange?(suppressed)
        }
        controller = fresh
    }

    func start() { controller?.start() }
    func stop() { controller?.stop() }
}
