import Combine
import SwiftUI

/// Deliberately separate from `IslandCoordinator` — see `levelStore`.
@MainActor
final class LevelStore: ObservableObject {
    @Published var levels: [Float] = []
}

/// Owns what the island is showing and how big it is.
///
/// Two tiers: `live` activities persist until withdrawn (music, Focus, recording), `transient` ones
/// expire on a timer (volume, brightness, plug-in). The highest-priority of the two wins, so a
/// volume nudge preempts the music view and the music view comes back when the nudge expires —
/// without either service knowing about the other.
@MainActor
final class IslandCoordinator: ObservableObject {
    @Published private(set) var current: Activity?
    @Published private(set) var isExpanded = false
    @Published var geometry: NotchGeometry
    @Published var media: MediaState?
    @Published var battery: BatteryService.State?
    @Published var events: [CalendarEvent] = []
    @Published var device: DeviceEvent?
    @Published var download: DownloadProgress?
    @Published var effectsActive = true


    @Published var expandOnHover = true
    /// Seconds the pointer must rest on the notch before it opens. 0 opens immediately.
    var hoverDuration: TimeInterval = 0

    /// How long each class of transient activity lingers. These live here rather than on `Activity`
    /// so the activity stays a pure value type with no opinion about user preferences.
    var hudDuration: TimeInterval = 1.4
    var powerDuration: TimeInterval = 3.0
    var deviceDuration: TimeInterval = 4.0
    var shelfDuration: TimeInterval = 2.5

    /// Charging sparkle and device-connect burst. Off is a real preference, not just Reduce Motion.
    @Published var particlesEnabled = true
    /// Tint device and gesture feedback with the system accent colour.
    @Published var useAccentColor = true

    /// `Activity.duration` still decides live-vs-transient; only the timing is a preference.
    private func dwell(for activity: Activity) -> TimeInterval {
        switch activity {
        case .volume, .brightness, .keyboardBacklight: return hudDuration
        case .power: return powerDuration
        case .device: return deviceDuration
        case .shelf: return shelfDuration
        default: return hudDuration
        }
    }

    /// Audio levels live in their own observable so 30 Hz updates repaint four capsules instead of
    /// the entire island (notch path, clip shape and all). Measured: ~30% CPU versus ~1%.
    let levelStore = LevelStore()

    /// True only while the compact Now Playing view — the one thing that draws a waveform — is the
    /// visible activity. The expanded panel draws album art instead, and any higher-priority
    /// activity (a volume HUD, a download, a device connect) covers it entirely.
    var waveformIsVisible: Bool {
        !isExpanded && current == .nowPlaying
    }

    /// Fired whenever `waveformIsVisible` may have changed, so the tap can be started and stopped
    /// with what is on screen rather than with playback.
    var onPresentationChange: (() -> Void)?

    /// Wired by `AppDelegate` to whichever media backend is live.
    var mediaCommand: ((MediaCommand) -> Void)?
    var mediaSeek: ((Double) -> Void)?

    /// Live system levels. The HUD activities are transient by design, but the lock screen needs a
    /// resident value to draw a slider at — a card that only knows the volume for 1.4 seconds after
    /// somebody changed it is not a card you can put a slider on.
    @Published var systemVolume: Float = 0
    @Published var systemMuted = false
    @Published var displayBrightness: Float = 0
    /// Some USB and HDMI outputs expose no settable main volume at all, so the slider hides rather
    /// than sitting there doing nothing.
    @Published var volumeIsSettable = false

    var setVolume: ((Float) -> Void)?
    var setBrightness: ((Float) -> Void)?

    /// Which face the expanded island is showing.
    ///
    /// `auto` is the historic behaviour — whatever `ExpandedView` picks from what is live. The
    /// others are explicit surfaces the user navigates to, and each needs its own size: 380×150
    /// cannot hold a searchable list.
    enum Pane: String, CaseIterable {
        case auto
        case home
        case tray
        case clipboard
        case apps
        case windows

        var symbol: String {
            switch self {
            case .auto: return "sparkles"
            case .home: return "square.grid.2x2"
            case .tray: return "tray"
            case .clipboard: return "clock.arrow.circlepath"
            case .apps: return "square.grid.3x3"
            case .windows: return "macwindow"
            }
        }

        var title: String {
            switch self {
            case .auto: return L("Now")
            case .home: return L("Widgets")
            case .tray: return L("Shelf")
            case .clipboard: return L("Clipboard")
            case .apps: return L("Launcher")
            case .windows: return L("Windows")
            }
        }
    }

    /// The `.auto` size, unchanged, and still what `SelfTest` measures the collapsed island against.
    static let expandedSize = CGSize(width: 380, height: 150)
    static let panelPadding: CGFloat = 40
    static let chargingAccessorySideWidth: CGFloat = 28
    /// A small tray glyph beside the notch while the shelf has anything on it.
    static let shelfAccessorySideWidth: CGFloat = 26

    static func expandedSize(for pane: Pane) -> CGSize {
        switch pane {
        case .auto: return expandedSize
        case .home: return CGSize(width: 560, height: 326)
        case .tray: return CGSize(width: 380, height: 172)
        case .clipboard: return CGSize(width: 430, height: 240)
        case .apps: return CGSize(width: 430, height: 260)
        case .windows: return CGSize(width: 380, height: 190)
        }
    }

    /// The largest any pane can be. The panel is sized from this so switching panes never has to
    /// grow the window mid-animation.
    static var maxExpandedSize: CGSize {
        Pane.allCases.reduce(CGSize.zero) { largest, pane in
            let size = expandedSize(for: pane)
            return CGSize(width: max(largest.width, size.width),
                          height: max(largest.height, size.height))
        }
    }

    var expandedSize: CGSize { Self.expandedSize(for: expandedPane) }

    /// Which face the island opens onto. `.auto` shows whatever is live, which is the fastest
    /// thing to read on a hover; the others are places you go on purpose.
    @Published var expandedPane: Pane = .auto
    var defaultPane: Pane = .auto

    /// The shelf's contents are shared across displays; only geometry and expansion are per-island.
    /// Injected rather than reached for, so the self-test and the render harness can pass a scratch
    /// store instead of the user's real shelf.
    let shelf: ShelfStore
    /// Injected for the same reason as `shelf`: the render harness needs demo data, and the
    /// self-test must not read the developer's real clipboard history.
    let clipboard: ClipboardStore

    private var live: [String: Activity] = [:]
    private var transient: Activity?
    private var expiry: Task<Void, Never>?
    private var shelfObserver: AnyCancellable?

    init(geometry: NotchGeometry,
         shelf: ShelfStore = .shared,
         clipboard: ClipboardStore = .shared) {
        self.geometry = geometry
        self.shelf = shelf
        self.clipboard = clipboard
        // Only the count, and only on change. Republishing the whole store would fire
        // `NotchPanel`'s size observer once per thumbnail that loads.
        shelfObserver = shelf.$itemCount
            .removeDuplicates()
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// Opens the island straight onto the tray — what a successful drop does.
    func revealShelf() {
        expandedPane = .tray
        setExpanded(true)
    }

    /// Shows the tray glyph beside the notch while anything is parked there, so the shelf is
    /// discoverable without opening the island.
    var showsShelfAccessory: Bool { shelfBadgeEnabled && shelf.itemCount > 0 }
    var shelfBadgeEnabled = true

    // MARK: - Activity input

    func push(_ activity: Activity) {
        Debug.log("push \(activity)")
        if activity.isLive {
            live[activity.slot] = activity
        } else {
            transient = activity
            expiry?.cancel()
            let duration = dwell(for: activity)
            expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(duration))
                guard !Task.isCancelled else { return }
                self?.clearTransient()
            }
        }
        recompute()
    }

    /// Copies the resident state of another island, so plugging in a monitor mid-song shows the
    /// song rather than an empty notch until the next update happens to arrive.
    func adopt(from other: IslandCoordinator) {
        media = other.media
        battery = other.battery
        events = other.events
        device = other.device
        download = other.download
        effectsActive = other.effectsActive
        live = other.live
        recompute()
    }

    func withdraw(slot: String) {
        live[slot] = nil
        if transient?.slot == slot { clearTransient() }
        recompute()
    }

    private func clearTransient() {
        expiry?.cancel()
        expiry = nil
        transient = nil
        recompute()
    }

    private func recompute() {
        let before = waveformIsVisible
        let best = live.values.max { $0.priority < $1.priority }
        if let transient {
            if let best, best.priority > transient.priority {
                current = best
            } else {
                current = transient
            }
        } else {
            current = best
        }
        if waveformIsVisible != before { onPresentationChange?() }
    }

    // MARK: - Expansion

    private var hoverTask: Task<Void, Never>?

    /// Called synchronously after expanded geometry becomes current, but before SwiftUI draws it.
    /// Growing while the resting geometry is still current briefly lays the smaller island out in
    /// the larger window, which makes hover expansion appear to shrink and reposition first.
    var onExpand: (() -> Void)?

    /// Every path into `isExpanded` goes through here, so panel growth stays in the same update.
    private func setExpanded(_ value: Bool) {
        guard value != isExpanded else { return }
        let before = waveformIsVisible
        isExpanded = value
        if value { onExpand?() }
        if waveformIsVisible != before { onPresentationChange?() }
    }

    func hover(_ inside: Bool) {
        guard expandOnHover else { return }
        hoverTask?.cancel()

        // Leaving always collapses immediately; only opening is delayed.
        guard inside else {
            hoverTask = nil
            setExpanded(false)
            return
        }
        guard hoverDuration > 0 else {
            setExpanded(true)
            return
        }
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.hoverDuration ?? 0))
            guard !Task.isCancelled else { return }
            self?.setExpanded(true)
        }
    }

    func toggle() {
        if !isExpanded { expandedPane = defaultPane }
        setExpanded(!isExpanded)
    }

    func collapse() {
        setExpanded(false)
        expandedPane = defaultPane
    }

    // MARK: - Layout

    /// Charging is an ambient accessory, including during the first plug-in frame.
    var showsChargingAccessory: Bool {
        battery?.isCharging == true
    }

    /// Alcove's idle state: the notch is never empty when the calendar knows something. The next
    /// upcoming event's title sits beside the bare notch until an activity claims the island.
    var ambientEventTitle: String? {
        guard current == nil, !isExpanded else { return nil }
        return events
            .filter { $0.minutesAway >= 0 }
            .min { $0.start < $1.start }?
            .title
    }

    /// Width reserved left of the notch for that chip. Zero keeps the island exactly the notch,
    /// so a calendar-less machine behaves exactly as before.
    static let ambientChipWidth: CGFloat = 96

    var ambientChipVisible: Bool { ambientEventTitle != nil }

    var currentSize: CGSize {
        if isExpanded { return expandedSize }
        // The physical notch stays centred, so a right-side accessory needs matching clear space
        // on the left; otherwise half the icon lands behind the camera housing.
        let chargingWidth = showsChargingAccessory ? Self.chargingAccessorySideWidth * 2 : 0
        let shelfWidth = showsShelfAccessory ? Self.shelfAccessorySideWidth * 2 : 0
        let ambientWidth: CGFloat = ambientChipVisible ? Self.ambientChipWidth : 0
        guard let current else {
            let accessories = chargingWidth + shelfWidth + ambientWidth
            return CGSize(
                width: geometry.collapsedSize.width + accessories,
                height: accessories > 0
                    ? geometry.collapsedSize.height + 2
                    : geometry.collapsedSize.height
            )
        }
        let sides = current.sideWidths
        return CGSize(
            width: geometry.collapsedSize.width + sides.leading + sides.trailing
                + chargingWidth + shelfWidth,
            height: geometry.collapsedSize.height + 2
        )
    }

    /// Panel is fixed at the largest the island can reach — across every pane, so switching pane
    /// never has to grow the window mid-animation.
    var panelSize: CGSize {
        CGSize(
            width: Self.maxExpandedSize.width + Self.panelPadding * 2,
            height: Self.maxExpandedSize.height + Self.panelPadding
        )
    }

    /// Drives SwiftUI animation — changes whenever the island should move.
    /// A struct rather than an interpolated string: this is read on every body pass, and the string
    /// version allocated one every time to be compared and thrown away.
    struct LayoutToken: Equatable {
        var isExpanded: Bool
        var slot: String?
        var pane: Pane
        var width: Int
        var height: Int
    }

    var layoutToken: LayoutToken {
        let size = currentSize
        return LayoutToken(
            isExpanded: isExpanded,
            slot: current?.slot,
            pane: expandedPane,
            width: Int(size.width),
            height: Int(size.height)
        )
    }
}
