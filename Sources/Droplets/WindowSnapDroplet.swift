import AppKit

/// Snap the frontmost window to a half, a quarter or the whole screen.
@MainActor
final class WindowSnapDroplet: Droplet, ObservableObject {
    let id = "windows"
    let title = L("Window snapping")
    let symbol = "macwindow"
    let summary = L("Put the frontmost window in a half, a quarter or the whole screen.")

    let enabled = Pref(key: "windows.enabled", path: \Settings.windowSnapEnabled)
    /// The only feature in Tyland that needs Accessibility, and the reason that grant is asked for
    /// here rather than at launch.
    let requiredPermissions: [Permission] = [.accessibility]

    var state = DropletState()

    @Published private(set) var available = false
    var gap: CGFloat = 8

    private var token: Heartbeat.Token?

    func attach(to context: DropletContext) { state.context = context }

    func apply(_ settings: Settings) {
        gap = CGFloat(settings.windowSnapGap)
    }

    func start() {
        refresh()
        // The grant can be given or revoked in System Settings while we are running, and there is
        // no notification for it. A slow poll is the cheapest honest answer.
        token = Heartbeat.shared.subscribe(.slow) { [weak self] in self?.refresh() }
    }

    func stop() {
        if let token { Heartbeat.shared.cancel(token) }
        token = nil
        available = false
    }

    private func refresh() {
        let now = WindowManager.isAvailable
        guard now != available else { return }
        available = now
        Debug.log("windows: accessibility \(now ? "granted" : "not granted")")
    }

    func snap(_ position: WindowManager.Position) {
        guard WindowManager.snap(position, gap: gap) else {
            Debug.log("windows: snap refused — no focused window, or no Accessibility")
            return
        }
    }

    func requestAccess() { WindowManager.requestAccess() }
}
