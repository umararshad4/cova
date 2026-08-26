import Foundation
import SystemConfiguration

/// Whether a VPN is up, and for how long.
///
/// `NEVPNManager` only sees VPNs *this app* configured, which is none of them — so it is the wrong
/// tool despite being the obvious one. What actually works for third-party clients (Tailscale,
/// WireGuard, Mullvad, corporate clients) is the network configuration: a live tunnel shows up as a
/// `utun` or `ppp` interface carrying a default route.
@MainActor
final class VPNDroplet: Droplet, ObservableObject {
    let id = "vpn"
    let title = L("VPN")
    let symbol = "lock.shield"
    let summary = L("Shows when a VPN is up, and how long the session has been running.")

    let enabled = Pref(key: "vpn.enabled", path: \Settings.vpnEnabled)
    let slots = ["vpn"]

    var state = DropletState()

    struct Status: Equatable {
        var connected: Bool
        var interface: String?
        var since: Date?
    }

    @Published private(set) var status = Status(connected: false, interface: nil, since: nil)

    private var token: Heartbeat.Token?

    func attach(to context: DropletContext) { state.context = context }

    func start() {
        refresh()
        token = Heartbeat.shared.subscribe(.slow) { [weak self] in self?.refresh() }
    }

    func stop() {
        if let token { Heartbeat.shared.cancel(token) }
        token = nil
        // Slot withdrawal is the protocol extension's job, now that the slot is declared.
        status = Status(connected: false, interface: nil, since: nil)
    }

    private func refresh() {
        let found = Self.activeTunnel()
        let wasConnected = status.connected

        if let found {
            // The clock starts when the tunnel appears, not when the app launched: reporting a
            // session as five seconds old every time Tyland restarts would be worse than useless.
            status = Status(
                connected: true,
                interface: found,
                since: wasConnected ? status.since ?? Date() : Date()
            )
            ctx.islands.push(.vpn(interface: found, since: status.since))
        } else {
            guard wasConnected || status.interface != nil else { return }
            status = Status(connected: false, interface: nil, since: nil)
            ctx.islands.withdraw(slot: "vpn")
        }
    }

    /// The interface carrying the default route, if it is a tunnel.
    ///
    /// Checking for the *existence* of a `utun` is not enough — macOS keeps several up at all times
    /// for its own services (Back to My Mac, AirDrop, Handoff), so that reads "VPN connected"
    /// permanently on a machine with no VPN at all. The default route is what makes it a VPN.
    static func activeTunnel() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "tyland.vpn" as CFString, nil, nil),
              let global = SCDynamicStoreCopyValue(
                  store, "State:/Network/Global/IPv4" as CFString
              ) as? [String: Any],
              let interface = global["PrimaryInterface"] as? String
        else { return nil }
        return isTunnel(interface) ? interface : nil
    }

    /// Pure, so `--self-test` can prove the classification without a VPN to hand.
    nonisolated static func isTunnel(_ interface: String) -> Bool {
        let tunnels = ["utun", "ppp", "ipsec", "tun", "tap", "wg"]
        return tunnels.contains { interface.hasPrefix($0) }
    }

    /// `1h 04m`, or `4m 12s` under an hour. Pure and tested: a session timer that reads `0m` for
    /// the first minute looks broken.
    nonisolated static func elapsed(_ since: Date?, now: Date) -> String {
        guard let since else { return "—" }
        let seconds = max(Int(now.timeIntervalSince(since)), 0)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        if hours > 0 { return String(format: "%dh %02dm", hours, minutes) }
        return String(format: "%dm %02ds", minutes, secs)
    }
}
