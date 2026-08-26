import AppKit
import Combine
import QuartzCore
import SwiftUI

struct LockLifecycleState {
    enum Event {
        case locked
        case unlocked
        case willSleep
        case didWake(isLocked: Bool)
        case sessionBecameActive(isLocked: Bool)
    }

    private(set) var isLocked = false
    private(set) var isSleeping = false

    var shouldPresent: Bool { isLocked && !isSleeping }
    var suppressesMainPanel: Bool { isLocked || isSleeping }

    mutating func apply(_ event: Event) {
        switch event {
        case .locked:
            isLocked = true
        case .unlocked:
            isLocked = false
        case .willSleep:
            isSleeping = true
        case let .didWake(isLocked), let .sessionBecameActive(isLocked):
            isSleeping = false
            self.isLocked = isLocked
        }
    }
}

/// Renders the island on the login window by parking a panel in a private, high-level CGS Space —
/// the same technique the shipping Alcove uses (`CGSSpaceCreate`, `CGSSpaceSetAbsoluteLevel`,
/// `CGSAddWindowsToSpaces`, `CGSShowSpaces`).
///
/// This is the most dangerous code in the app. Alcove's author locked himself out of his Mac four
/// times building it. Three guardrails, none of them optional:
///
///  1. Disabled by default. Turn on with:
///       defaults write <bundle-id> lockScreenEnabled -bool YES
///     Escape hatch, usable over SSH if the UI is unreachable:
///       defaults write <bundle-id> lockScreenEnabled -bool NO && pkill -x Tyland
///  2. A watchdog force-tears-down the space shortly after unlock, even if the unlock
///     notification is missed.
///  3. Every private symbol is resolved at runtime; if any is missing the feature disables itself
///     rather than half-building a space it cannot destroy.
///
/// Before enabling: log in on a second admin account and confirm SSH works from another machine.
@MainActor
final class LockScreenController {
    private var panel: NSPanel?
    /// Keeps the card the size of what is in it. Without this, a track starting *after* the screen
    /// locked leaves the media block drawn into a card that was sized for no media — which reads as
    /// the card being clipped, and is the obvious bug to ship here.
    private var sizeObserver: AnyCancellable?
    private var space: UInt64 = 0
    private var connection: Int32 = 0
    private var watchdog: Task<Void, Never>?
    private var pollToken: Heartbeat.Token?
    private var lifecycle = LockLifecycleState()

    /// Readable so `AppDelegate` can tell whether the island it renders is still the primary one.
    let coordinator: IslandCoordinator

    var onSuppressionChange: ((Bool) -> Void)?

    /// Same key as before, now through `Settings` so the toggle in the Privacy tab is the real
    /// switch rather than a second copy of it.
    var isEnabled: Bool { Settings.shared.lockScreenEnabled }

    /// All symbols must resolve, or we refuse to start.
    private var symbolsAvailable: Bool {
        Private.cgsMainConnectionID != nil
            && Private.cgsSpaceCreate != nil
            && Private.cgsSpaceDestroy != nil
            && Private.cgsSpaceSetAbsoluteLevel != nil
            && Private.cgsSpaceAddWindows != nil
            && Private.cgsShowSpaces != nil
            && Private.cgsHideSpaces != nil
    }

    init(coordinator: IslandCoordinator) {
        self.coordinator = coordinator
    }

    /// macOS already draws the clock and the date, so this carries only what the system does not.
    ///
    /// Sized to what is actually in it: the media block is the tall part, and a card that reserves
    /// room for it while nothing is playing is a rectangle of empty space over the login window.
    private static func panelSize(for coordinator: IslandCoordinator) -> CGSize {
        let hasMedia = coordinator.media?.hasTrack == true
        let hasChips = coordinator.battery != nil
            || coordinator.events.contains { $0.minutesAway >= 0 }
        let sliders: CGFloat = coordinator.volumeIsSettable ? 63 : 39
        return CGSize(
            width: 560,
            height: (hasMedia ? 132 : 0) + sliders + (hasChips ? 40 : 0)
        )
    }

    /// Where the card's centre sits, as a fraction of screen height measured from the top.
    /// Nudge without rebuilding:
    ///   defaults write <bundle-id> lockScreenPosition -float 0.72
    private static var verticalFraction: Double {
        min(max(Settings.shared.lockScreenPosition, 0.05), 0.95)
    }

    func start() {
        if !isEnabled {
            Debug.log("lock screen: disabled (set lockScreenEnabled to enable)")
        } else if !symbolsAvailable {
            Debug.log("lock screen: private symbols unavailable, staying off")
        }

        let center = DistributedNotificationCenter.default()
        // `.deliverImmediately` is essential: by default distributed notifications are suspended
        // while an app is inactive, and this app is *always* inactive at the moment the screen
        // locks — so the lock notification would be queued and never acted on.
        center.addObserver(
            self, selector: #selector(screenLocked),
            name: NSNotification.Name("com.apple.screenIsLocked"), object: nil,
            suspensionBehavior: .deliverImmediately
        )
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ] {
            workspaceCenter.addObserver(
                self, selector: #selector(systemWillSleep), name: name, object: nil
            )
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspaceCenter.addObserver(
                self, selector: #selector(systemDidWake), name: name, object: nil
            )
        }
        workspaceCenter.addObserver(
            self,
            selector: #selector(sessionBecameActive),
            name: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil
        )
        center.addObserver(
            self, selector: #selector(screenUnlocked),
            name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil,
            suspensionBehavior: .deliverImmediately
        )
        // Belt and braces: the notification can be suppressed or missed entirely, so lock state is
        // also sampled on the shared heartbeat. This is the mechanism that actually has to work.
        pollToken = Heartbeat.shared.subscribe(.slow) { [weak self] in self?.pollLockState() }

        Debug.log("lock screen: armed")
        lifecycle.apply(.didWake(isLocked: Private.screenIsLocked))
        reconcile()

        // Diagnostic: present immediately without locking, then tear down.
        //   defaults write <bundle-id> debugPresentLockScreen -bool YES
        if UserDefaults.standard.bool(forKey: "debugPresentLockScreen") {
            present()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(6))
                self?.teardown()
                Debug.log("lock screen: diagnostic teardown done")
            }
        }
    }

    private func pollLockState() {
        // `isSleeping` is only ever cleared by a wake notification, and this poll is the net that
        // catches a missed one — so it cannot be gated on the flag itself. A stuck flag suppresses
        // the main panel outright, which is the island vanishing until the next sleep cycle. Ask
        // the display whether we are actually awake instead of trusting the bookkeeping.
        if lifecycle.isSleeping {
            guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
            Debug.log("lock screen: recovered a missed wake")
            lifecycle.apply(.didWake(isLocked: Private.screenIsLocked))
            reconcile()
            return
        }
        let locked = Private.screenIsLocked
        guard locked != lifecycle.isLocked else { return }
        Debug.log("lock screen: state changed, locked=\(locked)")
        lifecycle.apply(locked ? .locked : .unlocked)
        reconcile()
    }

    func stop() {
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let pollToken { Heartbeat.shared.cancel(pollToken) }
        pollToken = nil
        teardown()
    }

    // MARK: - Lock cycle

    @objc private func screenLocked() {
        lifecycle.apply(.locked)
        reconcile()
    }

    @objc private func screenUnlocked() {
        lifecycle.apply(.unlocked)
        reconcile()
    }

    @objc private func systemWillSleep() {
        lifecycle.apply(.willSleep)
        reconcile()
    }

    @objc private func systemDidWake() {
        lifecycle.apply(.didWake(isLocked: Private.screenIsLocked))
        reconcile()
    }

    @objc private func sessionBecameActive() {
        lifecycle.apply(.sessionBecameActive(isLocked: Private.screenIsLocked))
        reconcile()
    }

    private func reconcile() {
        onSuppressionChange?(lifecycle.suppressesMainPanel)
        guard lifecycle.shouldPresent else {
            teardown()
            return
        }
        guard isEnabled, symbolsAvailable else { return }
        present()
        startWatchdog()
    }

    private func present() {
        guard panel == nil,
              isEnabled,
              symbolsAvailable,
              let screen = NSScreen.main,
              let mainConnection = Private.cgsMainConnectionID,
              let spaceCreate = Private.cgsSpaceCreate,
              let setLevel = Private.cgsSpaceSetAbsoluteLevel,
              let addWindows = Private.cgsSpaceAddWindows,
              let showSpaces = Private.cgsShowSpaces
        else { return }

        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: Self.panelSize(for: coordinator)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Transport buttons need clicks. `hitTest` keeps everything except the buttons inert, so
        // the card cannot swallow a click meant for the password field behind it.
        panel.ignoresMouseEvents = false
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let host = LockScreenHostingView(rootView: LockScreenView(coordinator: coordinator))
        // The sliders work with nothing playing, so the card is interactive whenever it is up.
        host.controlsVisible = { true }
        panel.contentView = host

        // objectWillChange fires before the value lands, so read it on the next turn.
        sizeObserver = coordinator.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.syncSize() }
        }

        let size = Self.panelSize(for: coordinator)
        let frame = screen.frame
        // AppKit's origin is bottom-left; the fraction is measured from the top.
        let centreY = frame.maxY - frame.height * Self.verticalFraction
        panel.setFrame(
            CGRect(
                x: frame.midX - size.width / 2,
                y: centreY - size.height / 2,
                width: size.width,
                height: size.height
            ),
            display: true
        )
        panel.orderFrontRegardless()

        connection = mainConnection()
        // The literal 1 matters; nil returns 0 and nothing ever shows.
        space = spaceCreate(connection, 1, 0)
        guard space != 0 else {
            Debug.log("lock screen: space creation failed")
            panel.orderOut(nil)
            panel.close()
            connection = 0
            return
        }

        // Order matters: level, then show, then adopt the window.
        setLevel(connection, space, Private.lockScreenSpaceLevel)
        showSpaces(connection, [space] as CFArray)
        addWindows(connection, space, [panel.windowNumber] as CFArray, 7)

        self.panel = panel
        Debug.log("lock screen: presented in space \(space)")
    }

    /// Idempotent — safe to call from the unlock notification, the watchdog, and `stop()`.
    /// Re-frames the card when its content changes shape. Position is recomputed too, because the
    /// card is centred on a fraction of screen height — growing it downward only would walk it off
    /// the bottom of the screen over a few track changes.
    private func syncSize() {
        guard let panel, let screen = NSScreen.main else { return }
        let size = Self.panelSize(for: coordinator)
        guard size != panel.frame.size else { return }
        let frame = screen.frame
        let centreY = frame.maxY - frame.height * Self.verticalFraction
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(
                CGRect(x: frame.midX - size.width / 2, y: centreY - size.height / 2,
                       width: size.width, height: size.height),
                display: true
            )
        }
    }

    private func teardown() {
        sizeObserver = nil
        watchdog?.cancel()
        watchdog = nil

        if space != 0 {
            Private.cgsHideSpaces?(connection, [space] as CFArray)
            Private.cgsSpaceDestroy?(connection, space)
            space = 0
        }

        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        connection = 0
    }

    /// Belt and braces: if the unlock notification never lands, poll the session state and tear
    /// down anyway. A private space that outlives the lock screen is what locks people out.
    private func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                if !Private.screenIsLocked {
                    Debug.log("lock screen: watchdog tore down a stale space")
                    self.lifecycle.apply(.unlocked)
                    self.reconcile()
                    return
                }
            }
        }
    }
}

/// The current track, as a standalone card. No clock or date — macOS already draws those on the
/// lock screen, and duplicating them put this panel straight on top of the system time.
/// The lock screen card.
///
/// Deliberately still carries **no clock and no date**: macOS already draws both, and duplicating
/// them put an earlier version of this card straight on top of the system time.
///
/// Everything else is here because the login window is the one place you cannot reach any of it —
/// changing the volume, skipping a track or checking the battery otherwise means unlocking first.
struct LockScreenView: View {
    @ObservedObject var coordinator: IslandCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var media: MediaState? {
        guard let media = coordinator.media, media.hasTrack else { return nil }
        return media
    }

    var body: some View {
        VStack(spacing: 0) {
            if let media {
                mediaRow(media)
                Divider().overlay(.white.opacity(0.08)).padding(.horizontal, 18)
            }
            slidersRow
            if !chips.isEmpty {
                Divider().overlay(.white.opacity(0.08)).padding(.horizontal, 18)
                chipsRow
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { LockCardBackground(tint: media?.accent ?? .accentColor, artwork: media?.artwork) }
        .animation(motion, value: media?.artworkData)
        .animation(motion, value: media?.isPlaying)
    }

    private var motion: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.82)
    }

    // MARK: - Media

    private func mediaRow(_ media: MediaState) -> some View {
        HStack(spacing: 14) {
            Artwork(image: media.artwork, size: 76, cornerRadius: 14)
                .shadow(color: media.accent.opacity(0.5), radius: 14, y: 4)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
                .id(media.artworkData)

            VStack(alignment: .leading, spacing: 4) {
                Text(media.displayTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                Text(media.artist)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)

                scrubber(media)
                transport(media)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    /// Elapsed, bar and remaining on one row, like the island's. Drag to seek: on the island this
    /// is worth it, and on the lock screen it is worth *more* — there is no other way to scrub
    /// without unlocking.
    private func scrubber(_ media: MediaState) -> some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : 0.2,
                                paused: !media.isPlaying)) { _ in
            HStack(spacing: 8) {
                Text(Self.clock(media.liveElapsed))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 34, alignment: .leading)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(media.accent)
                            .frame(width: max(0, geo.size.width * media.progress))
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { value in
                                guard media.duration > 0, geo.size.width > 0 else { return }
                                let fraction = min(max(value.location.x / geo.size.width, 0), 1)
                                coordinator.mediaSeek?(fraction * media.duration)
                            }
                    )
                }
                .frame(height: 4)

                Text("-" + Self.clock(max(media.duration - media.liveElapsed, 0)))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 38, alignment: .trailing)
            }
        }
        .frame(height: 14)
    }

    private func transport(_ media: MediaState) -> some View {
        HStack(spacing: 18) {
            LockButton(symbol: "backward.fill", size: 14) {
                coordinator.mediaCommand?(.previous)
            }
            LockButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", size: 20) {
                coordinator.mediaCommand?(.togglePlayPause)
            }
            LockButton(symbol: "forward.fill", size: 14) {
                coordinator.mediaCommand?(.next)
            }
            Spacer(minLength: 0)
            if let download = coordinator.download, download.count > 0 {
                HStack(spacing: 5) {
                    DownloadProgressGlyph(progress: download, diameter: 15)
                    Text(download.compactLabel)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.7))
                }
                .transition(.opacity)
            }
        }
        .padding(.top, 2)
    }

    static func clock(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: - Sliders

    /// Brightness and volume, the two things you most often want without unlocking.
    private var slidersRow: some View {
        VStack(spacing: 9) {
            LockSlider(
                symbol: "sun.max.fill",
                value: coordinator.displayBrightness,
                tint: .white
            ) { coordinator.setBrightness?($0) }

            if coordinator.volumeIsSettable {
                LockSlider(
                    symbol: coordinator.systemMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    value: coordinator.systemMuted ? 0 : coordinator.systemVolume,
                    tint: .white
                ) { coordinator.setVolume?($0) }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: - Chips

    /// Ambient facts, only when there is something to say. An empty row of placeholders would be
    /// worse than no row.
    private var chips: [(symbol: String, text: String, tint: Color)] {
        var result: [(String, String, Color)] = []
        if let battery = coordinator.battery {
            result.append((
                battery.isCharging ? "bolt.fill" : "battery.75",
                "\(battery.percent)%",
                battery.isCharging ? .green : .white
            ))
        }
        if let event = coordinator.events.first(where: { $0.minutesAway >= 0 }) {
            result.append(("calendar", event.title, .white))
        }
        return result.map { (symbol: $0.0, text: $0.1, tint: $0.2) }
    }

    private var chipsRow: some View {
        HStack(spacing: 8) {
            ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                HStack(spacing: 5) {
                    Image(systemName: chip.symbol)
                        .font(.system(size: 10))
                        .foregroundStyle(chip.tint)
                    Text(chip.text)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(.white.opacity(0.08)))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
        .padding(.top, 2)
    }
}

/// A slider you can drag anywhere along, not a knob you have to hit.
///
/// `Slider` is deliberately not used: it wants focus and a control tint, and on the login window a
/// focusable control is the last thing anybody wants near the password field.
private struct LockSlider: View {
    let symbol: String
    let value: Float
    let tint: Color
    let onChange: (Float) -> Void

    @State private var dragging: Float?

    private var shown: Float { dragging ?? value }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(tint.opacity(0.85))
                .frame(width: 16)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule()
                        .fill(tint.opacity(0.9))
                        .frame(width: max(6, geo.size.width * CGFloat(shown)))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            guard geo.size.width > 0 else { return }
                            let next = Float(min(max(drag.location.x / geo.size.width, 0), 1))
                            dragging = next
                            onChange(next)
                        }
                        .onEnded { _ in dragging = nil }
                )
            }
            .frame(height: 6)
            .animation(.easeOut(duration: 0.12), value: shown)

            Text("\(Int(shown * 100))")
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 24, alignment: .trailing)
        }
    }
}

private struct LockCardBackground: View {
    let tint: Color
    let artwork: NSImage?

    private static let radius: CGFloat = 26

    var body: some View {
        ZStack {
            // The artwork itself, blurred past recognition and scaled well beyond the card, so the
            // card takes its colour from what is playing rather than from a flat tint. Clipped
            // first: a blur radius this large samples far outside the frame otherwise.
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 560, height: 260)
                    .blur(radius: 48, opaque: true)
                    .opacity(0.55)
                    .clipped()
            }

            Rectangle().fill(.black.opacity(artwork == nil ? 0.62 : 0.42))

            LinearGradient(
                colors: [tint.opacity(0.28), .clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            LinearGradient(
                colors: [.white.opacity(0.07), .clear],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.5)
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.5), radius: 22, y: 8)
        .animation(.easeInOut(duration: 0.45), value: tint)
    }
}

/// Only the transport buttons accept clicks. Everything else in the lock-screen card passes
/// through, so the card cannot intercept a click meant for the login field behind it.
///
/// The rect is explicit rather than delegated to SwiftUI: `NSHostingView` reports *itself* as the
/// hit for any interactive SwiftUI content, so testing `hit === self` would have rejected the
/// buttons too and left them dead.
private final class LockScreenHostingView<Content: View>: NSHostingView<Content> {
    var controlsVisible: () -> Bool = { true }

    /// The card is now interactive across its whole face — sliders, scrubber and transport — so
    /// hit testing admits the card rect rather than a trailing strip. What it must still never do
    /// is claim anything *outside* the card: the panel is bigger than the drawn surface by its
    /// shadow, and swallowing a click meant for the password field is the failure mode that
    /// matters on this window above all others.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard controlsVisible() else { return nil }
        let local = superview.map { convert(point, from: $0) } ?? point
        return bounds.insetBy(dx: 2, dy: 2).contains(local) ? super.hitTest(point) : nil
    }
}

/// A transport control sized for glancing at, with a visible press state.
private struct LockButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    @State private var pressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(.white.opacity(pressed ? 0.6 : 0.9))
            .frame(width: size + 12, height: size + 10)
            .contentShape(Rectangle())
            .scaleEffect(pressed ? 0.88 : 1)
            .animation(.interpolatingSpring(stiffness: 520, damping: 22), value: pressed)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in pressed = true }
                    .onEnded { _ in
                        pressed = false
                        action()
                    }
            )
    }
}
