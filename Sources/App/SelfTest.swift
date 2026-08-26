import AppKit
import Combine
import CryptoKit
import SwiftUI

/// Exercises `@Stored` without touching the user's real preferences.
@MainActor
final class StoredProbe: ObservableObject {
    @Stored("probe.flag") var flag = true
    @Stored("probe.count") var count = 7
    @Stored("probe.label") var label = "hello"
}

/// `Tyland --self-test`. The smallest thing that fails if the core maths breaks.
///
/// ponytail: precondition-based, no test framework. Add XCTest when there's enough logic to warrant
/// it. It must be `precondition` and not `assert`: Swift compiles `assert` out whenever the assert
/// configuration is Debug-off, which `-O` turns off — so the *release* binary, the only one anyone
/// ever ships, evaluated none of these and printed "self-test passed" unconditionally.
@MainActor
func runSelfTests() {
    // --- NotchShape: outline must extend past the box by the top radius on both sides ---
    let box = CGRect(x: 0, y: 0, width: 200, height: 32)
    let bounds = NotchShape(topRadius: 8, bottomRadius: 10).path(in: box).boundingRect
    precondition(abs(bounds.minX - (box.minX - 8)) < 0.01, "left fillet missing: \(bounds)")
    precondition(abs(bounds.maxX - (box.maxX + 8)) < 0.01, "right fillet missing: \(bounds)")
    precondition(abs(bounds.minY - box.minY) < 0.01, "shape must start flush with the screen edge")
    precondition(abs(bounds.maxY - box.maxY) < 0.01, "shape must not exceed its height")

    // --- Radii larger than the box must clamp, not invert the path ---
    let squished = NotchShape(topRadius: 500, bottomRadius: 500).path(in: box).boundingRect
    precondition(squished.height <= box.height + 0.01, "bottom radius did not clamp: \(squished)")
    precondition(squished.width.isFinite && squished.width > 0, "path inverted under large radii")

    // --- Geometry: synthetic fallback and calibration ---
    //
    // A CI runner has no logged-in GUI session, so there may be no screen at all. Skipping the
    // display-dependent half is right; crashing on it would mean the release job could never run
    // any of these checks, which is how the harness ended up untrusted in the first place.
    guard let screen = NSScreen.main else {
        print("self-test: no display attached — display-dependent checks skipped")
        runHeadlessSelfTests()
        exit(0)
    }
    let g = NotchGeometry.detect(screen: screen)
    precondition(g.collapsedSize.width > 0 && g.collapsedSize.height > 0, "collapsed size must be positive")
    precondition(g.topY == screen.frame.maxY, "island must anchor to the top of the screen")
    precondition(screen.frame.minX...screen.frame.maxX ~= g.centerX, "centre must sit on the screen")
    if !g.isPhysical {
        precondition(g.collapsedSize == NotchGeometry.syntheticSize, "synthetic notch should use the default size")
    }

    let calibrated = NotchGeometry.detect(
        screen: screen,
        calibration: .init(width: 240, height: 38)
    )
    if !calibrated.isPhysical {
        precondition(calibrated.collapsedSize == CGSize(width: 240, height: 38), "calibration ignored")
    }

    // --- Brightness: automatic sensor changes must never look like key presses ---
    let brightness = BrightnessService()
    var displayHUDs = 0
    var keyboardHUDs = 0
    brightness.onDisplayChange = { _ in displayHUDs += 1 }
    brightness.onKeyboardChange = { _ in keyboardHUDs += 1 }
    brightness.accept(display: 0.8, keyboard: 0.2, requestedHUD: nil)
    precondition(displayHUDs == 0 && keyboardHUDs == 0,
           "sensor-only brightness changes must stay silent")
    let displayKeyDown = (2 << 16) | (10 << 8)
    precondition(BrightnessService.hudTarget(subtype: 8, data1: displayKeyDown) == .display,
           "display-brightness key-down must request the display HUD")
    let keyboardKeyDown = (21 << 16) | (10 << 8)
    precondition(BrightnessService.hudTarget(subtype: 8, data1: keyboardKeyDown) == .keyboard,
           "keyboard-brightness key-down must request the keyboard HUD")
    let displayKeyUp = (2 << 16) | (11 << 8)
    precondition(BrightnessService.hudTarget(subtype: 8, data1: displayKeyUp) == nil,
           "brightness key-up must not duplicate the HUD")
    brightness.accept(display: 0.9, keyboard: 0.3, requestedHUD: .display)
    brightness.accept(display: 0.9, keyboard: 0.3, requestedHUD: .keyboard)
    precondition(displayHUDs == 1 && keyboardHUDs == 1,
           "each explicit brightness key must show only its matching HUD")

    // --- Lifecycle: lock spaces must never survive sleep or a successful login ---
    var lockLifecycle = LockLifecycleState()
    lockLifecycle.apply(.locked)
    precondition(lockLifecycle.shouldPresent, "locking must present the lock-screen card")
    lockLifecycle.apply(.willSleep)
    precondition(!lockLifecycle.shouldPresent, "sleep must tear down the private lock-screen space")
    lockLifecycle.apply(.didWake(isLocked: true))
    precondition(lockLifecycle.shouldPresent, "wake may restore the card only when still locked")
    lockLifecycle.apply(.sessionBecameActive(isLocked: false))
    precondition(!lockLifecycle.shouldPresent, "login must tear down the lock-screen card")

    var runtime = RuntimePresentationState()
    precondition(!runtime.isHidden, "Tyland must be visible during a normal session")
    runtime.isFullScreen = true
    precondition(runtime.isHidden && !runtime.effectsActive,
           "fullscreen must hide Tyland and pause continuous effects")
    runtime.isFullScreen = false
    runtime.lifecycleSuppressed = true
    precondition(runtime.isHidden && !runtime.effectsActive,
           "lock and sleep must hide Tyland and pause continuous effects")
    precondition(Private.hasActiveFullScreenSpace([
        ["Current Space": ["type": 4]],
    ]), "native fullscreen Spaces must be detected even when the menu bar stays visible")
    precondition(!Private.hasActiveFullScreenSpace([
        ["Current Space": ["type": 0]],
    ]), "a normal desktop Space must not hide Tyland")

    runHeadlessSelfTests()

    // --- Coordinator: panel must always contain the largest island ---
    //
    // Built against an empty scratch shelf on purpose. The default is `ShelfStore.shared`, and a
    // developer with anything parked on their real shelf would otherwise fail the very first
    // assertion — a self-test that depends on the machine it runs on is worse than none.
    let scratchShelf = ShelfStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()))
    let c = IslandCoordinator(geometry: g, shelf: scratchShelf)
    precondition(c.currentSize == g.collapsedSize, "must start collapsed")

    // An empty shelf must not widen the bare notch; a full one must reserve room for its glyph.
    scratchShelf.seedForTesting(3)
    precondition(c.currentSize.width > g.collapsedSize.width,
                 "a non-empty shelf must reserve room for its glyph")
    scratchShelf.seedForTesting(0)
    precondition(c.currentSize == g.collapsedSize,
                 "emptying the shelf must return the island to the bare notch")
    var sizeAtExpansion: CGSize?
    c.onExpand = { sizeAtExpansion = c.currentSize }
    c.toggle()
    precondition(sizeAtExpansion == IslandCoordinator.expandedSize,
           "expansion must start from expanded geometry, not briefly lay out the resting size")
    c.onExpand = nil
    precondition(c.currentSize == IslandCoordinator.expandedSize, "expanding did not change size")
    precondition(c.panelSize.width >= c.currentSize.width, "panel narrower than expanded island")
    precondition(c.panelSize.height >= c.currentSize.height, "panel shorter than expanded island")

    // Every pane must fit the panel, or switching pane clips the island mid-animation.
    for pane in IslandCoordinator.Pane.allCases {
        c.expandedPane = pane
        precondition(c.panelSize.width >= c.currentSize.width, "panel narrower than pane \(pane)")
        precondition(c.panelSize.height >= c.currentSize.height, "panel shorter than pane \(pane)")
        // And no pane may exceed the size the window is actually grown to on expansion. An
        // NSWindow frame cannot be interpolated alongside a SwiftUI animation, so the window is
        // held at the largest pane and the island animates inside it — a pane bigger than that
        // would be clipped by the window itself, which no amount of SwiftUI can animate around.
        precondition(IslandCoordinator.maxExpandedSize.width >= c.currentSize.width,
                     "pane \(pane) is wider than maxExpandedSize")
        precondition(IslandCoordinator.maxExpandedSize.height >= c.currentSize.height,
                     "pane \(pane) is taller than maxExpandedSize")
    }
    c.expandedPane = .auto
    c.collapse()
    precondition(!c.isExpanded, "collapse() failed")

    // A drop confirmation shows over music, and gives it back when it expires.
    precondition(!Activity.shelf(count: 1).isLive, "the drop confirmation must expire")
    precondition(Activity.shelf(count: 1).priority > Activity.nowPlaying.priority,
                 "a drop must be acknowledged over whatever is playing")
    c.push(.nowPlaying)
    c.push(.shelf(count: 2))
    precondition(c.current == .shelf(count: 2), "a fresh drop must show")
    c.withdraw(slot: "shelf")
    precondition(c.current == .nowPlaying, "music must return once the drop confirmation is gone")
    c.withdraw(slot: "nowPlaying")

    // Opening the tray must actually open the island, not just set a pane nobody sees.
    c.revealShelf()
    precondition(c.isExpanded && c.expandedPane == .tray, "a drop must open the island onto the tray")
    c.collapse()
    c.expandedPane = .auto

    // --- Hover hot zone must track the island, not the window it grows ---
    // The window is always wider than the island and grows ahead of expansion; if the hot zone ever
    // follows the window, hovering feeds itself and the island chatters open and shut.
    let collapsedZone = NotchPanel.hotZone(island: c.currentSize, geometry: g)
    precondition(collapsedZone.width < c.panelSize.width, "collapsed hot zone must be smaller than the panel")
    precondition(collapsedZone.contains(CGPoint(x: g.centerX, y: g.topY - 1)), "notch centre must be hot")
    precondition(!collapsedZone.contains(CGPoint(x: g.centerX, y: g.topY - IslandCoordinator.expandedSize.height)),
           "collapsed hot zone must not reach where only the expanded island goes")
    c.toggle()
    precondition(NotchPanel.hotZone(island: c.currentSize, geometry: g).width > collapsedZone.width,
           "expanded hot zone should cover the expanded island")
    c.collapse()

    // --- Activity priority: a HUD must preempt music, and music must come back ---
    c.push(.nowPlaying)
    precondition(c.current == .nowPlaying, "live activity should show when nothing outranks it")

    c.push(.volume(level: 0.5, muted: false))
    precondition(c.current == .volume(level: 0.5, muted: false), "volume must preempt music")

    // Same slot replaces rather than stacking.
    c.push(.volume(level: 0.7, muted: false))
    precondition(c.current == .volume(level: 0.7, muted: false), "same-slot activity should replace")

    c.withdraw(slot: "volume")
    precondition(c.current == .nowPlaying, "music must return once the HUD is withdrawn")

    // A lower-priority live activity must not displace a higher-priority one.
    c.push(.focus(name: "Work", symbol: "moon.fill"))
    precondition(c.current == .nowPlaying, "focus outranks nothing here; music has higher priority")

    c.withdraw(slot: "nowPlaying")
    precondition(c.current == .focus(name: "Work", symbol: "moon.fill"), "focus should surface once music is gone")

    c.withdraw(slot: "focus")
    precondition(c.current == nil, "withdrawing everything must return to bare notch")
    precondition(c.currentSize == g.collapsedSize, "bare notch must be exactly the notch size")

    // Charging remains visible after the one-shot plug-in HUD has expired.
    c.battery = .init(percent: 50, isCharging: true, isPluggedIn: true, isCharged: false)
    precondition(c.currentSize.width > g.collapsedSize.width,
           "active charging must reserve room for its persistent indicator")
    c.push(.power(.pluggedIn(percent: 50)))
    precondition(c.showsChargingAccessory,
           "persistent charging icon must appear on the first plug-in frame")
    c.withdraw(slot: "power")

    // --- MediaState: progress must extrapolate, and never divide by a bad duration ---
    var m = MediaState()
    m.title = "Track"
    m.duration = 100
    m.elapsed = 10
    m.rate = 1
    m.stamp = Date().timeIntervalSince1970 - 5
    precondition(abs(m.liveElapsed - 15) < 0.5, "elapsed should advance with the clock: \(m.liveElapsed)")
    precondition(m.progress > 0.14 && m.progress < 0.16, "progress should track elapsed: \(m.progress)")

    m.rate = 0
    precondition(m.liveElapsed == 10, "paused playback must not advance")

    // A track that reports no duration must not produce NaN/infinite progress.
    var noDuration = MediaState()
    noDuration.title = "Live stream"
    noDuration.duration = 0
    noDuration.elapsed = 42
    precondition(noDuration.progress == 0, "zero duration must yield zero progress, not NaN")
    precondition(noDuration.progress.isFinite, "progress must always be finite")

    // Elapsed beyond the end must clamp rather than overshoot the scrubber.
    var overrun = MediaState()
    overrun.duration = 10
    overrun.elapsed = 9
    overrun.rate = 1
    overrun.stamp = Date().timeIntervalSince1970 - 60
    precondition(overrun.liveElapsed <= 10.001, "elapsed must clamp to duration: \(overrun.liveElapsed)")
    precondition(overrun.progress <= 1.0, "progress must clamp to 1")

    // --- Seek detection: a scrub in the player must survive MediaService's repaint filter ---
    var playing = MediaState()
    playing.duration = 300
    playing.elapsed = 30
    playing.rate = 1
    playing.stamp = 1_000
    // Ten seconds later, having simply played on: no jump, so no repaint.
    var advanced = playing
    advanced.elapsed = 40
    advanced.stamp = 1_010
    precondition(!playing.seeked(to: advanced), "normal playback must not read as a seek")
    // Same instant, but the user dragged to 3:00.
    var scrubbed = advanced
    scrubbed.elapsed = 180
    precondition(playing.seeked(to: scrubbed), "a scrub forward must be detected")
    scrubbed.elapsed = 5
    precondition(playing.seeked(to: scrubbed), "a scrub backward must be detected")
    // Scrubbing while paused still moves the anchor, and rate 0 predicts no movement.
    var paused = playing
    paused.rate = 0
    var pausedScrub = paused
    pausedScrub.elapsed = 120
    precondition(paused.seeked(to: pausedScrub), "a scrub while paused must be detected")
    precondition(!paused.seeked(to: paused), "a paused track sitting still is not a seek")

    // --- Artwork cache: decode once, downsample, and never hand back a stale image ---
    var noArt = MediaState()
    precondition(noArt.artwork == nil && noArt.accent == .white, "no artwork means no image and no tint")

    func cover(_ color: NSColor) -> Data {
        let image = NSImage(size: NSSize(width: 1200, height: 1200))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: 1200, height: 1200).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { fatalError("could not build test artwork") }
        return png
    }

    noArt.artworkData = cover(NSColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
    guard let decoded = noArt.artwork else { fatalError("artwork failed to decode") }
    precondition(max(decoded.size.width, decoded.size.height) <= 256,
           "artwork must be downsampled, got \(decoded.size)")
    precondition(noArt.artwork === decoded, "a repeat read must hit the cache, not decode again")
    let blue = noArt.accent
    precondition(blue != .white, "a blue cover should produce a tint")

    // A different track must invalidate the entry rather than reuse it.
    var other = MediaState()
    other.artworkData = cover(NSColor(red: 0.9, green: 0.3, blue: 0.1, alpha: 1))
    precondition(other.artwork !== decoded, "changed artwork must not return the cached image")
    precondition(other.accent != blue, "changed artwork must not return the cached tint")

    // --- Activity: HUDs outrank music, ambient indicators never do ---
    precondition(Activity.volume(level: 0, muted: false).priority > Activity.nowPlaying.priority,
           "volume must outrank music")
    precondition(Activity.nowPlaying.priority > Activity.focus(name: "", symbol: "").priority,
           "music must outrank focus")
    precondition(Activity.nowPlaying.isLive, "music must persist until withdrawn")
    precondition(!Activity.volume(level: 0, muted: false).isLive, "volume must expire")

    // --- Downloads: only browser placeholders count as in-flight ---
    precondition(DownloadsService.partialExtensions.contains("crdownload"), "chrome partials")
    precondition(!DownloadsService.partialExtensions.contains("zip"), "a finished zip is not a download")

    let downloadFixture = FileManager.default.temporaryDirectory
        .appendingPathComponent("tyland-download-self-test-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: downloadFixture, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: downloadFixture) }
    FileManager.default.createFile(
        atPath: downloadFixture.appendingPathComponent("sample.crdownload").path,
        contents: Data(repeating: 0, count: 2_048)
    )
    let knownDownload = DownloadsService.snapshot(in: downloadFixture, totalBytes: 4_096)
    precondition(knownDownload.count == 1 && knownDownload.receivedBytes == 2_048,
           "download snapshot must report the live placeholder size")
    precondition(knownDownload.fraction == 0.5, "known download total must produce real progress")
    let unknownDownload = DownloadsService.snapshot(in: downloadFixture)
    precondition(unknownDownload.fraction == nil,
           "missing browser total must remain indeterminate, never invent a percentage")

    let downloads = DownloadsService(directoryURL: downloadFixture)
    var observedDownloadBytes: [Int64] = []
    downloads.onProgress = { observedDownloadBytes.append($0.receivedBytes) }
    downloads.start()
    func waitForDownload(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.05)))
        }
        return condition()
    }
    precondition(waitForDownload { observedDownloadBytes.last == 2_048 },
           "download service must publish its initial snapshot")
    let partialHandle = try! FileHandle(
        forWritingTo: downloadFixture.appendingPathComponent("sample.crdownload")
    )
    try! partialHandle.seekToEnd()
    try! partialHandle.write(contentsOf: Data(repeating: 0, count: 2_048))
    try! partialHandle.close()
    precondition(waitForDownload { observedDownloadBytes.last == 4_096 },
           "download progress must refresh while an existing partial file grows")
    downloads.stop()

    // --- Battery ring thresholds ---
    precondition(BatteryRing.tint(for: 90) == .green, "high battery green")
    precondition(BatteryRing.tint(for: 35) == .yellow, "middling battery yellow")
    precondition(BatteryRing.tint(for: 5) == .red, "low battery red")

    // --- Device battery: combined wins, else the lower bud ---
    let buds = DeviceEvent(name: "AirPods", symbol: "airpods", connected: true,
                           batteryPercent: nil, batteryLeft: 80, batteryRight: 55, batteryCase: 100)
    precondition(buds.ringPercent == 55, "ring should show the weaker bud: \(String(describing: buds.ringPercent))")
    precondition(buds.hasDetailedBattery, "per-bud levels should enable the detailed card")
    let plain = DeviceEvent(name: "Speaker", symbol: "hifispeaker", connected: true,
                            batteryPercent: nil, batteryLeft: nil, batteryRight: nil, batteryCase: nil)
    precondition(plain.ringPercent == nil && !plain.hasDetailedBattery, "no battery means no ring")


    // --- AppleScript parsing: unit-separated, and Spotify's ms durations normalised ---
    let sep = "\u{1F}"
    let spotify = AppleScriptMediaBackend.parse(
        ["playing", "Song, With Commas", "Artist", "Album", "215000", "12.5"].joined(separator: sep),
        bundleIdentifier: "com.spotify.client"
    )
    precondition(spotify.title == "Song, With Commas", "commas in titles must survive")
    precondition(spotify.isPlaying && spotify.duration == 215, "ms duration should normalise to seconds")
    let music = AppleScriptMediaBackend.parse(
        ["paused", "T", "A", "Al", "215", "1"].joined(separator: sep),
        bundleIdentifier: "com.apple.Music"
    )
    precondition(!music.isPlaying && music.duration == 215, "seconds duration should pass through")
    precondition(AppleScriptMediaBackend.parse("", bundleIdentifier: "x").title.isEmpty, "empty is safe")

    // --- Route: "leave in" is start minus travel ---
    let route = RouteEstimate(destination: "Office", travelMinutes: 20,
                              eventStart: Date().addingTimeInterval(50 * 60))
    precondition(abs(route.leaveInMinutes - 30) <= 1, "leave-in should be 30: \(route.leaveInMinutes)")
    precondition(!route.isUrgent, "30 minutes out is not urgent")
    let late = RouteEstimate(destination: "Office", travelMinutes: 40,
                             eventStart: Date().addingTimeInterval(10 * 60))
    precondition(late.leaveInMinutes < 0 && late.isUrgent, "already-late routes are urgent")

    // --- Scrubber: hovering thickens the bar but must not move anything below it ---
    func barHeight(active: Bool) -> CGFloat {
        NSHostingView(rootView: ScrubberBar(width: 150, fraction: 0.25, tint: .white, active: active))
            .fittingSize.height
    }
    precondition(barHeight(active: false) == ScrubberBar.restHeight,
           "resting bar must be \(ScrubberBar.restHeight)pt, got \(barHeight(active: false))")
    precondition(barHeight(active: true) == barHeight(active: false),
           "hover thickening must overflow, not reflow: \(barHeight(active: true)) vs \(barHeight(active: false))")

    // --- Scrubber wave: zero amplitude is straight; motion stays inside its drawing slot ---
    let waveRect = CGRect(x: 0, y: 0, width: 150, height: ScrubberBar.waveHeight)
    let flatWave = SquigglyProgressShape(amplitude: 0, wavelength: ScrubberBar.wavelength, phase: 0)
        .path(in: waveRect).boundingRect
    precondition(flatWave.height < 0.01, "zero-amplitude progress must be straight: \(flatWave)")
    let wave = SquigglyProgressShape(
        amplitude: ScrubberBar.waveAmplitude,
        wavelength: ScrubberBar.wavelength,
        phase: 0
    )
        .path(in: waveRect).boundingRect
    precondition(wave.height > ScrubberBar.waveAmplitude * 1.9,
           "playing progress must visibly wave: \(wave)")
    precondition(wave.minY >= waveRect.minY && wave.maxY <= waveRect.maxY,
           "progress wave must stay inside its drawing slot: \(wave)")

    // --- Sounds: every cue must render, or the app crashes on a keypress ---
    precondition(SoundService.allCuesResolve(), "every SoundCue must produce a buffer")

    print("self-test passed — notch: \(g.isPhysical ? "physical" : "synthetic") \(g.collapsedSize)")
}


/// Everything that needs no display. Also the whole suite a headless CI runner can execute.
@MainActor
func runHeadlessSelfTests() {
    runDropletRegistryTests()
    runShelfSelfTests()
    runJiggleSelfTests()
    runClipboardSelfTests()
    runShelfLayoutSelfTests()
    runTimerSelfTests()
    runWeatherSelfTests()
    runReminderSelfTests()
    runP6SelfTests()

    // --- Kill switch: signed, version-aware, and fails open on anything suspect ---
    let flagKey = Curve25519.Signing.PrivateKey()
    let flagPublicHex = flagKey.publicKey.rawRepresentation.map { String(format: "%02x", $0) }.joined()

    func flagBlob(disabled: [String], versions: [String]? = nil, signedBy key: Curve25519.Signing.PrivateKey) -> String {
        var object: [String: Any] = ["issued": Date().timeIntervalSince1970, "disabled": disabled]
        if let versions { object["versions"] = versions }
        let json = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        let signature = try! key.signature(for: json)
        return "\(json.base64URLEncoded).\(signature.base64URLEncoded)"
    }

    precondition(
        FeatureFlags.verify(flagBlob(disabled: ["lockScreen"], signedBy: flagKey),
                            publicKeyHex: flagPublicHex, version: "1.0.0") == ["lockScreen"],
        "a correctly signed flag list must be applied"
    )
    precondition(
        FeatureFlags.verify(flagBlob(disabled: ["lockScreen"], signedBy: Curve25519.Signing.PrivateKey()),
                            publicKeyHex: flagPublicHex, version: "1.0.0") == nil,
        "a flag list signed by anyone else must be ignored — otherwise whoever owns the URL owns the app"
    )
    precondition(
        FeatureFlags.verify("garbage", publicKeyHex: flagPublicHex, version: "1.0.0") == nil,
        "an unparseable payload must fail open, not crash"
    )
    precondition(
        FeatureFlags.verify(flagBlob(disabled: ["audioTap"], versions: ["9.9.9"], signedBy: flagKey),
                            publicKeyHex: flagPublicHex, version: "1.0.0") == [],
        "a flag aimed at another version must not disable anything here"
    )
    precondition(
        FeatureFlags.verify(flagBlob(disabled: ["audioTap"], versions: ["1.0.0"], signedBy: flagKey),
                            publicKeyHex: flagPublicHex, version: "1.0.0") == ["audioTap"],
        "a flag aimed at this version must apply"
    )
    precondition(
        FeatureFlags.verify(flagBlob(disabled: [], signedBy: flagKey),
                            publicKeyHex: flagPublicHex, version: "1.0.0") == [],
        "an empty list is the normal, everything-is-fine answer"
    )

    // --- The paywall must arm itself, and must never arm without a usable key ---
    precondition(License.bypassGate == (License.publicKeyHex == License.placeholderKeyHex),
                 "a build with the placeholder key must not enforce a gate no licence can open")

    // --- Meeting links: found where the tools actually put them, and nowhere else ---
    func event(url: URL? = nil, location: String? = nil, notes: String? = nil) -> CalendarEvent {
        CalendarEvent(id: "e", title: "Standup", start: Date(), isAllDay: false,
                      location: location, url: url, notes: notes)
    }

    precondition(event(url: URL(string: "https://zoom.us/j/123")).meetingURL != nil,
                 "a Zoom link in the URL field must be found")
    precondition(event(location: "https://meet.google.com/abc-defg-hij").meetingURL != nil,
                 "Google Meet puts its link in the location field")
    precondition(event(notes: "Dial in: https://teams.microsoft.com/l/meetup-join/x").meetingURL != nil,
                 "Teams puts its link in the notes")
    precondition(event(url: URL(string: "zoommtg://zoom.us/join?confno=1")).meetingURL != nil,
                 "the native scheme has no host and must still be recognised")
    precondition(event(url: URL(string: "https://example.com/agenda")).meetingURL == nil,
                 "an ordinary link is not a meeting — a Join button that opens a wiki is worse than none")
    precondition(event(location: "Room 4, Second Floor").meetingURL == nil,
                 "a physical location is not a meeting link")
    precondition(event().meetingURL == nil, "no link anywhere means no Join button")
    // Subdomain matching must not be fooled by a lookalike host.
    precondition(event(url: URL(string: "https://evil-zoom.us.attacker.com/x")).meetingURL == nil,
                 "a host that merely contains a known domain must not match")

    // --- Licence verification, against a keypair generated right here ---
    //
    // Signing with a real key rather than a canned vector means this exercises the actual CryptoKit
    // path, and cannot pass because someone stubbed the verifier out.
    let signingKey = Curve25519.Signing.PrivateKey()
    let publicHex = signingKey.publicKey.rawRepresentation.map { String(format: "%02x", $0) }.joined()
    let machine = "TEST-MACHINE-UUID"
    let now = Date()

    func blob(machine boundTo: String, expiresIn days: Double, tier: String = "pro") -> String {
        let payload = License.Payload(
            tier: tier,
            email: "buyer@example.com",
            machine: boundTo,
            issued: now.timeIntervalSince1970,
            expires: now.addingTimeInterval(days * 86_400).timeIntervalSince1970,
            seats: 3
        )
        let json = try! JSONEncoder().encode(payload)
        let signature = try! signingKey.signature(for: json)
        return "\(json.base64URLEncoded).\(signature.base64URLEncoded)"
    }

    let goodKey = blob(machine: machine, expiresIn: 45)
    precondition(License.verify(goodKey, publicKeyHex: publicHex, machine: machine, now: now) == .success,
                 "a correctly signed licence must verify")

    // Flip one byte of the payload; the signature must stop matching.
    var tampered = Array(goodKey)
    let dotIndex = tampered.firstIndex(of: ".")!
    tampered[dotIndex - 1] = tampered[dotIndex - 1] == "A" ? "B" : "A"
    precondition(License.verify(String(tampered), publicKeyHex: publicHex, machine: machine, now: now) != .success,
                 "a modified payload must not verify — this is the whole point")

    precondition(License.verify(blob(machine: machine, expiresIn: -1),
                                publicKeyHex: publicHex, machine: machine, now: now) != .success,
                 "a blob past its refresh deadline must be rejected")

    precondition(License.verify(blob(machine: "SOMEONE-ELSES-MAC", expiresIn: 45),
                                publicKeyHex: publicHex, machine: machine, now: now) != .success,
                 "a licence bound to another Mac must not work here")

    precondition(License.verify(blob(machine: "", expiresIn: 45),
                                publicKeyHex: publicHex, machine: machine, now: now) == .success,
                 "an unbound licence must work on any Mac")

    let otherKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        .map { String(format: "%02x", $0) }.joined()
    precondition(License.verify(goodKey, publicKeyHex: otherKey, machine: machine, now: now) != .success,
                 "a licence signed by a different key must not verify")

    precondition(License.verify("not-a-licence", publicKeyHex: publicHex, machine: machine, now: now) != .success,
                 "garbage input must be rejected, not crash")

    // Tier resolution: trial, licensed, expired, free.
    precondition(License.resolve(blob: nil, publicKeyHex: publicHex, machine: machine,
                                 trialStart: now, now: now).isPro,
                 "a fresh trial is Pro")
    precondition(!License.resolve(blob: nil, publicKeyHex: publicHex, machine: machine,
                                  trialStart: now.addingTimeInterval(-30 * 86_400), now: now).isPro,
                 "an elapsed trial is not Pro")
    precondition(License.resolve(blob: nil, publicKeyHex: publicHex, machine: machine,
                                 trialStart: nil, now: now) == .free,
                 "no trial record and no licence is the free tier")
    precondition(License.resolve(blob: goodKey, publicKeyHex: publicHex, machine: machine,
                                 trialStart: nil, now: now).isPro,
                 "a valid licence is Pro even with no trial record")
    precondition(License.resolve(blob: blob(machine: machine, expiresIn: -1), publicKeyHex: publicHex,
                                 machine: machine, trialStart: nil, now: now) == .expired,
                 "a lapsed blob reports expired, not free — the user did pay")

    // The free tier must never lose a free feature. Encoded here so the rule cannot drift.
    precondition(License.Tier.free.isPro == false && License.Tier.expired.isPro == false,
                 "non-Pro tiers must not report Pro")

    // --- Preference storage: defaults, round-trip, and change notification ---
    let scratchSuite = "tyland.selftest.\(ProcessInfo.processInfo.processIdentifier)"
    if let scratch = UserDefaults(suiteName: scratchSuite) {
        let realStore = PreferenceStore.defaults
        PreferenceStore.defaults = scratch
        defer {
            PreferenceStore.defaults = realStore
            scratch.removePersistentDomain(forName: scratchSuite)
        }

        let probe = StoredProbe()
        var notifications = 0
        let subscription = probe.objectWillChange.sink { _ in notifications += 1 }

        precondition(probe.flag, "an unset preference must report its declared default")
        precondition(probe.count == 7, "numeric defaults must survive too")
        precondition(probe.label == "hello", "string defaults must survive too")

        probe.flag = false
        probe.count = 12
        probe.label = "changed"
        precondition(!probe.flag && probe.count == 12 && probe.label == "changed",
                     "a written preference must read back")
        precondition(scratch.bool(forKey: "probe.flag") == false,
                     "a written preference must reach UserDefaults, not just the cache")
        precondition(notifications == 3,
                     "every write must notify, or the settings window and the app drift apart")

        // Zero and false are legitimate values, not "unset" — the old `defaults.bool(forKey:)`
        // read could not tell the difference, which is how a false default became unwritable.
        precondition(scratch.object(forKey: "probe.flag") != nil,
                     "false must be stored rather than treated as absent")
        subscription.cancel()
    }

    // --- Fullscreen must be scoped to the island's own display ---
    let twoDisplays: [[String: Any]] = [
        ["Display Identifier": "AAAA-1111", "Current Space": ["type": 0]],
        ["Display Identifier": "BBBB-2222", "Current Space": ["type": 4]],
    ]
    precondition(!Private.hasActiveFullScreenSpace(twoDisplays, matching: "AAAA-1111"),
                 "a fullscreen app on another monitor must not hide the island on this one")
    precondition(Private.hasActiveFullScreenSpace(twoDisplays, matching: "BBBB-2222"),
                 "a fullscreen app on this monitor must hide the island on it")
    precondition(Private.hasActiveFullScreenSpace(twoDisplays),
                 "an unscoped query keeps the any-display meaning")
    precondition(Private.hasActiveFullScreenSpace(twoDisplays, matching: "no-such-display"),
                 "an unrecognised layout falls back to any-display rather than reporting nothing")
    precondition(Private.hasActiveFullScreenSpace(
        [["Display Identifier": "Main", "Current Space": ["type": 4]]], matching: "AAAA-1111"
    ), "some macOS versions label the main display \"Main\" rather than by UUID")

    // --- Each recording kind owns its own slot ---
    let recordingSlots = Set(RecordingKind.allCases.map { Activity.recording($0).slot })
    precondition(recordingSlots.count == RecordingKind.allCases.count,
                 "sharing one slot let a closing mic stream withdraw the camera indicator")

    // --- Downloads: abandoned placeholders must age out, and must not ring the chime ---
    let t0 = Date()
    let growing = DownloadsService.activePartials(
        sizes: ["/d/a.crdownload": 100], known: [:], now: t0
    )
    precondition(growing.active == ["/d/a.crdownload"], "a newly seen partial is active")
    precondition(growing.finished == 0, "nothing finished yet")

    let stalled = DownloadsService.activePartials(
        sizes: ["/d/a.crdownload": 100],
        known: growing.states,
        now: t0.addingTimeInterval(DownloadsService.staleAfter + 1)
    )
    precondition(stalled.active.isEmpty,
                 "a placeholder that stopped growing must drop out, or the 2 Hz poll never stops")
    precondition(stalled.finished == 0, "ageing one out is not a completion and must stay silent")

    let stillGrowing = DownloadsService.activePartials(
        sizes: ["/d/a.crdownload": 250],
        known: growing.states,
        now: t0.addingTimeInterval(DownloadsService.staleAfter + 1)
    )
    precondition(stillGrowing.active == ["/d/a.crdownload"], "growth restarts the clock")

    let completed = DownloadsService.activePartials(
        sizes: [:], known: growing.states, now: t0.addingTimeInterval(1)
    )
    precondition(completed.active.isEmpty && completed.finished == 1,
                 "a live placeholder disappearing is a real completion")

    let abandoned = DownloadsService.activePartials(
        sizes: [:],
        known: stalled.states,
        now: t0.addingTimeInterval(DownloadsService.staleAfter + 2)
    )
    precondition(abandoned.finished == 0,
                 "deleting an already-stale placeholder must not ring the completion chime")
}


/// The droplet registry, checked structurally.
///
/// These are the assertions the registry makes cheap. Each one stands for a bug that used to be
/// possible only at runtime, on someone else's Mac: a slot two features both withdraw, a `Pref`
/// whose key string and key path drifted apart, a free-forever feature that quietly grew a pro
/// gate, an onboarding prompt for a permission nothing uses any more.
@MainActor
func runDropletRegistryTests() {
    let all = DropletRegistry.all
    precondition(!all.isEmpty, "an empty registry means nothing ships")

    // --- Ids are unique, and shaped like the log names and debugSkipServices tokens they become ---
    precondition(Set(all.map(\.id)).count == all.count, "duplicate droplet id")
    for droplet in all {
        precondition(droplet.id.range(of: "^[a-z][A-Za-z0-9]*$", options: .regularExpression) != nil,
                     "\(droplet.id): ids become Debug.log names and debugSkipServices tokens")
        precondition(!droplet.title.isEmpty && !droplet.symbol.isEmpty && !droplet.summary.isEmpty,
                     "\(droplet.id): a droplet with no description cannot be listed in Settings")
    }

    // --- Slots are owned by exactly one droplet ---
    //
    // Two owners means one can withdraw the other's card. That bug already happened once, when
    // microphone and camera shared the "recording" slot and a closing mic stream turned the camera
    // indicator off for the rest of the call.
    var owner: [String: String] = [:]
    for droplet in all {
        for slot in droplet.slots {
            precondition(owner[slot] == nil,
                         "\(droplet.id) and \(owner[slot]!) both claim slot \(slot)")
            owner[slot] = droplet.id
        }
    }

    // --- Declared slots must be slots something can actually push ---
    //
    // A typo here withdraws nothing, silently, forever.
    var known = Set([
        Activity.volume(level: 0, muted: false), .brightness(level: 0), .keyboardBacklight(level: 0),
        .power(.fullyCharged), .nowPlaying, .focus(name: "", symbol: ""),
        .download(DownloadProgress(count: 0, receivedBytes: 0, totalBytes: nil)),
    ].map(\.slot))
    known.insert("device")
    known.insert("route")
    known.insert(Activity.shelf(count: 1).slot)
    known.insert(Activity.clipboard(.text).slot)
    known.insert(Activity.timer(label: "", display: "", fraction: 0).slot)
    known.insert(Activity.vpn(interface: "", since: nil).slot)
    known.insert(Activity.agent(name: "", project: "", count: 1).slot)
    for kind in RecordingKind.allCases { known.insert(Activity.recording(kind).slot) }
    for droplet in all {
        for slot in droplet.slots {
            precondition(known.contains(slot),
                         "\(droplet.id) declares slot \(slot), which no Activity ever pushes")
        }
    }

    // --- The shared ActivityService refcount ---
    //
    // Focus and recording run off one service. If a release stopped it while the other droplet
    // still held it, turning Focus off would silently kill the microphone indicator too.
    var refcount = ActivitySource.Refcount()
    precondition(refcount.retain("focus"), "the first retain must start the service")
    precondition(!refcount.retain("focus"), "retaining twice under one id must not start it twice")
    precondition(!refcount.retain("recording"), "a second holder must not restart a running service")
    precondition(!refcount.release("focus"), "releasing one of two holders must not stop the service")
    precondition(!refcount.release("focus"), "releasing an id that no longer holds must do nothing")
    precondition(refcount.isHeld, "the remaining holder must keep it running")
    precondition(refcount.release("recording"), "releasing the last holder must stop the service")
    precondition(!refcount.isHeld, "no holders means not running")
    precondition(refcount.retain("focus"), "it must be startable again after the last release")

    // --- Kill switches are claimed at most once ---
    var claimed = Set<String>()
    for droplet in all {
        guard let feature = droplet.killSwitch else { continue }
        precondition(claimed.insert(feature.rawValue).inserted,
                     "two droplets claim kill switch \(feature.rawValue)")
    }

    // --- dependsOn is acyclic and points inside the registry ---
    for droplet in all {
        var seen: Set<String> = [droplet.id]
        var node = droplet.dependsOn
        while let parent = node {
            precondition(all.contains { $0 === parent },
                         "\(droplet.id) depends on an unregistered droplet")
            precondition(seen.insert(parent.id).inserted, "dependsOn cycle through \(parent.id)")
            node = parent.dependsOn
        }
    }

    // --- The free tier must never lose a free feature ---
    //
    // Encodes the README's Free/Pro table, so moving one of these behind the paywall is a failed
    // build rather than a support thread.
    let freeForever: Set<String> = [
        "media", "battery", "bluetooth", "focus", "recording", "downloads",
    ]
    for droplet in all where freeForever.contains(droplet.id) {
        precondition(!droplet.isPro,
                     "\(droplet.id) is advertised as free forever but declares a pro gate")
    }

    // --- Every permission is wanted by someone ---
    //
    // A ratchet, not a snapshot. `awaitingConversion` lists the permissions still owned by a
    // hand-wired service; it must shrink to empty as the conversion finishes, and a droplet that
    // lands without declaring the permission it needs fails the build here. The other direction is
    // true by the type system, so this is the half worth asserting.
    let awaitingConversion: Set<Permission> = []
    for permission in Permission.allCases where !awaitingConversion.contains(permission) {
        precondition(!DropletRegistry.consumers(of: permission).isEmpty,
                     "\(permission.rawValue) is offered in onboarding but no droplet uses it")
    }
    for permission in awaitingConversion {
        precondition(DropletRegistry.consumers(of: permission).isEmpty,
                     "\(permission.rawValue) now has a droplet — drop it from awaitingConversion")
    }

    // --- Pref: the key string and the key path must address the same preference ---
    let suite = "tyland.selftest.droplets.\(ProcessInfo.processInfo.processIdentifier)"
    let scratch = UserDefaults(suiteName: suite)!
    let realStore = PreferenceStore.defaults
    PreferenceStore.defaults = scratch
    defer {
        PreferenceStore.defaults = realStore
        scratch.removePersistentDomain(forName: suite)
    }

    let probe = Settings()
    let legacyKeys: Set<String> = [
        "showNowPlaying", "showWaveform", "showBattery", "showBluetooth", "showFocus",
        "showRecording", "showDownloads", "showCalendar", "showRoute", "lockScreenEnabled",
    ]
    for droplet in all {
        scratch.removeObject(forKey: droplet.enabled.key)
        probe[keyPath: droplet.enabled.path] = true
        precondition(scratch.bool(forKey: droplet.enabled.key),
                     "\(droplet.id): Pref key \"\(droplet.enabled.key)\" and its key path disagree")

        // Historic names are grandfathered by name; everything new is prefixed with its id, so a
        // droplet's preferences are greppable and a settings pane can be generated from them later.
        if !legacyKeys.contains(droplet.enabled.key) {
            precondition(droplet.enabled.key.hasPrefix(droplet.id + "."),
                         "\(droplet.id): new preference keys must start with \"\(droplet.id).\"")
        }
    }

    // --- setRunning is idempotent in both directions ---
    //
    // dryRun so the suite never spawns a Bluetooth thread or trips a TCC prompt on a CI runner.
    let context = DropletContext(
        islands: IslandGroup(),
        settings: probe,
        license: License.shared,
        flags: FeatureFlags.shared,
        sound: SoundService()
    )
    context.dryRun = true
    for droplet in all { droplet.attach(to: context) }
    for droplet in all {
        droplet.setRunning(true)
        droplet.setRunning(true)
        precondition(droplet.isRunning, "\(droplet.id): a double start must be idempotent")
        droplet.setRunning(false)
        droplet.setRunning(false)
        precondition(!droplet.isRunning, "\(droplet.id): a double stop must be idempotent")
    }

    // --- wants(): every axis must be able to withhold ---
    for droplet in all { probe[keyPath: droplet.enabled.path] = false }
    precondition(all.allSatisfy { !context.wants($0) },
                 "a droplet the user switched off must never be wanted")
    precondition(Permission.allCases.allSatisfy { permission in
        !DropletRegistry.consumers(of: permission).contains { context.wants($0) }
    }, "with every droplet off, onboarding must ask for nothing")
}


/// The file shelf. Everything here is pure or uses a scratch directory — no windows, no drags.
@MainActor
func runShelfSelfTests() {
    // --- A drop must copy, never move ---
    //
    // The whole shelf hangs on this. Accepting `.move` would mean dropping a document from the
    // Desktop onto the notch deletes it from the Desktop.
    precondition(DropZoneView.operation(for: [.copy, .move, .link]) == .copy,
                 "a drop onto the shelf must never move or link the source file")
    precondition(DropZoneView.operation(for: [.move]) == [],
                 "a source that will not copy must be refused, not forced")
    precondition(DropZoneView.operation(for: []) == [],
                 "an empty source mask must be refused")

    // --- Bookmarks, not paths: an item must follow its file across a rename ---
    let scratch = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("tyland-selftest-\(ProcessInfo.processInfo.processIdentifier)")
    try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    let original = scratch.appendingPathComponent("before.txt")
    try? Data("hello".utf8).write(to: original)
    if let bookmark = try? original.bookmarkData() {
        let renamed = scratch.appendingPathComponent("after.txt")
        try? FileManager.default.moveItem(at: original, to: renamed)
        let record = ShelfRecord(ShelfItem(
            id: UUID(), bookmark: bookmark, displayName: "before.txt",
            typeIdentifier: "public.plain-text", byteSize: 5, addedAt: Date(),
            sourceBundleID: nil, pinned: false, isStaged: false, url: nil
        ))
        let (url, _) = ShelfStore.resolve(record)
        precondition(url?.lastPathComponent == "after.txt",
                     "a shelf item must follow its file across a rename — a stored path would be stale")
    }

    // --- A bookmark to a deleted file resolves stale rather than pretending ---
    let doomed = scratch.appendingPathComponent("doomed.txt")
    try? Data("x".utf8).write(to: doomed)
    if let bookmark = try? doomed.bookmarkData() {
        try? FileManager.default.removeItem(at: doomed)
        let record = ShelfRecord(ShelfItem(
            id: UUID(), bookmark: bookmark, displayName: "doomed.txt",
            typeIdentifier: "public.plain-text", byteSize: 1, addedAt: Date(),
            sourceBundleID: nil, pinned: false, isStaged: false, url: nil
        ))
        precondition(ShelfStore.resolve(record).stale,
                     "a deleted file must read as stale, not as a healthy item that renders empty")
    }

    // --- Capacity: newest kept, oldest dropped, pins exempt ---
    func item(_ name: String, pinned: Bool = false) -> ShelfItem {
        ShelfItem(id: UUID(), bookmark: Data(), displayName: name,
                  typeIdentifier: "public.data", byteSize: 0, addedAt: Date(),
                  sourceBundleID: nil, pinned: pinned, isStaged: false, url: nil)
    }
    let crowded = [item("new1"), item("new2"), item("pinned", pinned: true),
                   item("old1"), item("old2"), item("old3")]
    let (kept, dropped) = ShelfStore.trim(crowded, max: 3)
    precondition(kept.count == 4, "three unpinned plus the pin must survive a cap of three")
    precondition(kept.contains { $0.pinned }, "a pinned item must survive the cap")
    precondition(dropped.map(\.displayName) == ["old2", "old3"],
                 "eviction must drop the oldest, not the newest: got \(dropped.map(\.displayName))")
    precondition(ShelfStore.trim([item("a"), item("b")], max: 5).dropped.isEmpty,
                 "an under-capacity shelf must drop nothing")
    let allPinned = [item("p1", pinned: true), item("p2", pinned: true)]
    precondition(ShelfStore.trim(allPinned, max: 1).dropped.isEmpty,
                 "pins must survive even when they alone exceed the cap")

    // --- Staged files must never escape the app's own container ---
    let base = URL(fileURLWithPath: "/tmp/container")
    let staged = ShelfStore.stagingURL(base: base, id: UUID(), ext: "txt")
    precondition(staged.path.hasPrefix(base.appendingPathComponent("Staging").path),
                 "staged drops must stay inside the app's own folder")

    // --- Dropped text becomes a usefully named item, not a shelf full of "Text" ---
    precondition(ShelfStore.title(for: "Invoice 2031\nsecond line") == "Invoice 2031",
                 "a text drop must be named after its first line")
    precondition(ShelfStore.title(for: "   \n\n") == "Text", "whitespace must fall back to a label")
    precondition(ShelfStore.title(for: String(repeating: "x", count: 80)).count <= 41,
                 "a long first line must be truncated, not used whole")
}

/// The shake detector. Pure, so every one of these is a real regression guard rather than a mock.
@MainActor
func runJiggleSelfTests() {
    /// Drives a shake of `reversals` legs and counts how many times it fires.
    func shake(_ detector: inout JiggleDetector, reversals: Int, secondsPerLeg: Double = 0.05,
               legLength: CGFloat = 40) -> Int {
        var fired = 0
        var time = 0.0
        var x: CGFloat = 500
        // Prime `last`, so the first real sample has something to compare against.
        _ = detector.accept(point: CGPoint(x: x, y: 400), at: time)
        for leg in 0..<reversals {
            let direction: CGFloat = leg.isMultiple(of: 2) ? 1 : -1
            x += legLength * direction
            time += secondsPerLeg
            if detector.accept(point: CGPoint(x: x, y: 400), at: time) { fired += 1 }
        }
        return fired
    }

    // A straight drag across the screen must never pop the basket. This is the one that matters:
    // a false positive interrupts the thing the user is already doing.
    var straight = JiggleDetector(sensitivity: 0.5)
    var fired = 0
    var time = 0.0
    for step in 0..<120 {
        time += 0.008
        if straight.accept(point: CGPoint(x: CGFloat(step) * 12, y: 400), at: time) { fired += 1 }
    }
    precondition(fired == 0, "a straight drag must never pop the basket")

    // A real shake fires exactly once — not once per reversal, or the basket strobes.
    var shaken = JiggleDetector(sensitivity: 0.5)
    precondition(shake(&shaken, reversals: 8) == 1,
                 "a shake must fire once; the cooldown must swallow its own tail")

    // A slow, deliberate back-and-forth is not a shake.
    var slow = JiggleDetector(sensitivity: 0.5)
    precondition(shake(&slow, reversals: 8, secondsPerLeg: 0.9) == 0,
                 "the speed floor must reject a deliberate back-and-forth")

    // A circular stir is not a shake: the axis lock must reject it.
    var stirred = JiggleDetector(sensitivity: 0.5)
    var stirFired = 0
    var angle = 0.0
    var stirTime = 0.0
    _ = stirred.accept(point: CGPoint(x: 500, y: 400), at: stirTime)
    for _ in 0..<80 {
        angle += .pi / 6
        stirTime += 0.02
        let point = CGPoint(x: 500 + cos(angle) * 30, y: 400 + sin(angle) * 30)
        if stirred.accept(point: point, at: stirTime) { stirFired += 1 }
    }
    precondition(stirFired == 0, "a circular stir must not read as a shake")

    // The sensitivity slider must be monotonic, or it lies to the user.
    let lazy = JiggleDetector.Tuning(sensitivity: 0)
    let eager = JiggleDetector.Tuning(sensitivity: 1)
    precondition(eager.requiredReversals <= lazy.requiredReversals,
                 "a higher sensitivity must never demand more shaking")
    precondition(eager.window >= lazy.window,
                 "a higher sensitivity must never demand a faster shake")
    precondition(eager.minSpeed <= lazy.minSpeed,
                 "a higher sensitivity must never demand a faster pointer")
    precondition(eager.minTravel <= lazy.minTravel,
                 "a higher sensitivity must never demand a longer leg")
}


/// The clipboard. Every one of these stands for a bug that would otherwise only show up on
/// somebody else's Mac — a recorded password, a history that eats a disk, a duplicate loop.
@MainActor
func runClipboardSelfTests() {
    func type(_ raw: String) -> NSPasteboard.PasteboardType { .init(raw) }

    // --- A password manager's clipboard must never be recorded ---
    //
    // This is the whole privacy story, and the subtle half is the last assertion: password managers
    // put a plain string on the pasteboard *as well*, so a check that stops at "is there text here"
    // records the password anyway.
    precondition(ClipboardStore.shouldSkip(types: [type("org.nspasteboard.ConcealedType")]),
                 "concealed content must never be recorded")
    precondition(ClipboardStore.shouldSkip(types: [type("com.agilebits.onepassword")]),
                 "1Password's private type must never be recorded")
    precondition(ClipboardStore.shouldSkip(types: [type("org.nspasteboard.TransientType")]),
                 "transient content must never be recorded")
    precondition(!ClipboardStore.shouldSkip(types: [.string]), "ordinary text must be recorded")
    precondition(ClipboardStore.shouldSkip(types: [.string, type("org.nspasteboard.ConcealedType")]),
                 "one concealed type must veto the whole item, not be outvoted by a plain one")

    // --- Both caps bind, and a pin survives either ---
    func entry(_ name: String, bytes: Int = 10, pinned: Bool = false, age: TimeInterval = 0)
        -> ClipboardEntry {
        ClipboardEntry(
            id: UUID(), kind: .text, text: name, blob: nil,
            sourceBundleID: nil, sourceAppName: nil,
            createdAt: Date().addingTimeInterval(-age),
            pinned: pinned, collection: nil, ocrText: nil, byteSize: bytes,
            contentHash: ClipboardEntry.hash(Data(name.utf8)), truncated: false
        )
    }
    let many = [entry("a"), entry("b"), entry("pin", pinned: true), entry("c"), entry("d")]
    let byCount = ClipboardStore.trim(many, maxItems: 2, maxBytes: .max)
    precondition(byCount.kept.count == 3, "two unpinned plus the pin must survive a cap of two")
    precondition(byCount.kept.contains { $0.pinned }, "a pinned entry must survive the count cap")
    precondition(byCount.dropped.map(\.text) == ["c", "d"],
                 "eviction must drop the oldest, not the newest")

    let heavy = [entry("big1", bytes: 700), entry("big2", bytes: 700), entry("big3", bytes: 700)]
    let byBytes = ClipboardStore.trim(heavy, maxItems: .max, maxBytes: 1_500)
    precondition(byBytes.kept.count == 2, "the byte cap must bind independently of the count cap")
    precondition(byBytes.kept.reduce(0) { $0 + $1.byteSize } <= 1_500, "the byte cap must hold")

    // --- Retention expires by age, and spares pins ---
    let now = Date()
    let aged = [entry("fresh", age: 3_600),
                entry("stale", age: 40 * 86_400),
                entry("stalePin", pinned: true, age: 40 * 86_400)]
    let surviving = ClipboardStore.expire(aged, olderThan: 7, now: now)
    precondition(surviving.map(\.text) == ["fresh", "stalePin"],
                 "retention must expire by age and spare pins")
    precondition(ClipboardStore.expire(aged, olderThan: 0, now: now).count == aged.count,
                 "a retention of zero must mean forever, not delete everything")

    // --- Dedup: copying the same string twice moves one entry, it does not make two ---
    let first = entry("same")
    let again = entry("same")
    let merged = ClipboardStore.merge([first, entry("other")], incoming: again)
    precondition(merged.count == 2, "an identical re-copy must move the existing entry, not append")
    precondition(merged.first?.text == "same", "the re-copied entry must move to the front")
    precondition(ClipboardStore.merge([entry("x")], incoming: entry("y")).count == 2,
                 "different content must actually be added")

    // --- Echo suppression: our own write must not come back as a new entry ---
    let store = ClipboardStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()))
    store.expect(changeCount: 4_242)
    precondition(!store.wouldCapture(changeCount: 4_242),
                 "writing our own entry back must not re-capture it — that is an infinite loop")
    precondition(store.wouldCapture(changeCount: 4_243), "someone else's copy must still capture")

    // --- Long text is truncated rather than held whole in the index ---
    let long = String(repeating: "x", count: ClipboardStore.inlineTextLimit + 10)
    let clamped = ClipboardStore.clamp(long)
    precondition(clamped.truncated, "text past the inline cap must be flagged truncated")
    precondition(clamped.text.utf8.count < long.utf8.count, "truncation must actually shorten it")
    precondition(!ClipboardStore.clamp("short").truncated, "short text must be kept whole")

    // --- Recognised text must be searchable, or OCR is decorative ---
    var withOCR = entry("Screenshot")
    withOCR.ocrText = "INVOICE 2031"
    precondition(withOCR.searchHaystack.localizedCaseInsensitiveContains("invoice"),
                 "recognised text must join the search haystack")

    // --- Blobs must never escape the app's own folder ---
    let base = URL(fileURLWithPath: "/tmp/container")
    precondition(ClipboardStore.blobURL(base: base, name: "a.png").path
                    .hasPrefix(base.appendingPathComponent("Blobs").path),
                 "clipboard blobs must stay inside the app's own folder")

    // --- Collection colours are stable and derived, so renaming is the only edit there is ---
    precondition(ClipboardCollection.color(for: "Work") == ClipboardCollection.color(for: "Work"),
                 "a collection's colour must be stable across launches")
}


/// The Home grid's layout model. Pure, and every case here stands for a way a saved layout can be
/// wrong: a widget removed between versions, a span that does nothing, a grid that loses a card.
@MainActor
func runShelfLayoutSelfTests() {
    func slot(_ id: String, _ span: ShelfWidget.Span) -> ShelfLayout.Slot {
        ShelfLayout.Slot(widget: id, span: span)
    }

    // --- Row packing: a wide widget owns its row, two small ones share ---
    //
    // This is what makes `span` real. LazyVGrid silently ignores gridCellColumns, so an earlier
    // draft had a span preference that changed nothing at all.
    let packed = HomePanel.rows([
        slot("nowPlaying", .wide), slot("calendar", .small),
        slot("shelf", .small), slot("battery", .small),
    ])
    precondition(packed.count == 3, "expected 3 rows, got \(packed.count)")
    precondition(packed[0].count == 1 && packed[0][0].span == .wide, "a wide widget must own its row")
    precondition(packed[1].count == 2, "two small widgets must share a row")
    precondition(packed[2].count == 1, "an odd small widget must still get a row")
    precondition(packed.flatMap { $0 }.count == 4, "packing must not lose a widget")

    // A wide widget arriving mid-row must not swallow the small one already pending.
    let interrupted = HomePanel.rows([slot("battery", .small), slot("nowPlaying", .wide)])
    precondition(interrupted.count == 2 && interrupted[0].count == 1,
                 "a pending small widget must be flushed before a wide one takes its own row")
    precondition(HomePanel.rows([]).isEmpty, "an empty layout must produce no rows")

    // --- Round trip ---
    let layout = ShelfLayout(slots: [slot("nowPlaying", .wide), slot("battery", .small)])
    precondition(ShelfLayout.decode(layout.encoded()) == layout, "a layout must survive a round trip")

    // --- Corrupt or empty input falls back rather than rendering nothing ---
    precondition(ShelfLayout.decode("") == .default, "no saved layout must fall back to the default")
    precondition(ShelfLayout.decode("{not json") == .default, "corrupt JSON must fall back")

    // --- A widget that no longer exists is dropped, not rendered as a hole ---
    let stale = ShelfLayout(slots: [slot("nowPlaying", .wide), slot("removedInV9", .small)])
    let cleaned = ShelfLayout.decode(stale.encoded())
    precondition(cleaned.slots.map(\.widget) == ["nowPlaying"],
                 "a layout saved by a newer build must degrade, not break")
    let allStale = ShelfLayout(slots: [slot("gone", .small)])
    precondition(ShelfLayout.decode(allStale.encoded()) == .default,
                 "a layout with nothing recognisable must fall back to the default")

    // --- Editing ---
    var edited = ShelfLayout(slots: [slot("nowPlaying", .wide)])
    edited.add("battery")
    edited.add("battery")
    precondition(edited.slots.count == 2, "adding the same widget twice must add it once")
    edited.add("notAWidget")
    precondition(edited.slots.count == 2, "an unknown widget must not be addable")
    precondition(!edited.available().contains { $0.id == "battery" },
                 "the picker must not offer a widget already on the grid")
    edited.remove("battery")
    precondition(edited.available().contains { $0.id == "battery" },
                 "removing a widget must return it to the picker")

    // --- Every catalog entry names a real droplet, or its requirement can never be met ---
    for widget in ShelfWidget.catalog {
        guard let required = widget.requires else { continue }
        precondition(DropletRegistry.droplet(required) != nil,
                     "widget \(widget.id) requires droplet \(required), which is not registered")
    }
    precondition(Set(ShelfWidget.catalog.map(\.id)).count == ShelfWidget.catalog.count,
                 "duplicate widget id in the catalog")
    for slot in ShelfLayout.default.slots {
        precondition(ShelfWidget.named(slot.widget) != nil,
                     "the default layout names \(slot.widget), which is not in the catalog")
    }
}


/// The timer. Pure, driven by a synthetic clock — every interesting bug in a countdown is a
/// boundary, and none of them are reachable if the clock is real.
@MainActor
func runTimerSelfTests() {
    // --- A countdown ends exactly once ---
    var countdown = TimerEngine()
    countdown.start(10)
    precondition(countdown.phase == .running, "starting must run")
    precondition(countdown.tick(9) == .none, "it must not finish early")
    precondition(countdown.tick(1) == .finished, "it must finish when it reaches zero")
    precondition(countdown.phase == .idle, "a finished countdown must go idle")
    precondition(countdown.tick(5) == .none, "a finished countdown must not keep firing")

    // --- Never shows a negative time ---
    var overshoot = TimerEngine()
    overshoot.start(5)
    _ = overshoot.tick(60)
    precondition(overshoot.display == "0:00", "an overshoot must clamp, not read -0:55")

    // --- Formatting crosses the hour ---
    var long = TimerEngine()
    long.start(3_725)
    precondition(long.display == "1:02:05", "past an hour must read h:mm:ss, got \(long.display)")
    long.start(65)
    precondition(long.display == "1:05", "under an hour must read m:ss, got \(long.display)")

    // --- Pomodoro: the long break lands on the cycle, not one past it ---
    var pomodoro = TimerEngine()
    pomodoro.settings = TimerEngine.Settings(work: 10, shortBreak: 4, longBreak: 8, cycle: 4)
    pomodoro.startPomodoro()
    precondition(pomodoro.phase == .work, "a Pomodoro must start with work")

    var phases: [TimerEngine.Phase] = []
    for _ in 0..<8 {
        if case .phaseChanged(let phase) = pomodoro.tick(pomodoro.remaining) { phases.append(phase) }
    }
    precondition(phases == [.shortBreak, .work, .shortBreak, .work,
                            .shortBreak, .work, .longBreak, .work],
                 "the long break must land on the fourth work interval, got \(phases)")

    // --- Pause and resume keep the phase and the duration agreeing ---
    var paused = TimerEngine()
    paused.settings = TimerEngine.Settings(work: 10, shortBreak: 4, longBreak: 8, cycle: 4)
    paused.startPomodoro()
    _ = paused.tick(3)
    paused.pause()
    precondition(paused.phase == .paused, "pause must pause")
    let held = paused.remaining
    _ = paused.tick(5)
    precondition(paused.remaining == held, "a paused timer must not advance")
    paused.resume()
    precondition(paused.phase == .work, "resuming a work interval must return to work, not to a break")

    // --- Progress is a real fraction ---
    var progress = TimerEngine()
    progress.start(100)
    precondition(progress.fraction == 0, "a fresh timer must read 0")
    _ = progress.tick(25)
    precondition(abs(progress.fraction - 0.25) < 0.001, "a quarter elapsed must read 0.25")
    precondition(TimerEngine().fraction == 0, "an idle timer must not divide by zero")

    // --- Reset clears everything, including the Pomodoro count ---
    var dirty = TimerEngine()
    dirty.startPomodoro()
    _ = dirty.tick(dirty.remaining)
    dirty.reset()
    precondition(dirty.phase == .idle && dirty.remaining == 0 && dirty.completed == 0,
                 "reset must clear the phase, the clock and the cycle count")
}


/// Weather. The parsing and the privacy coarsening, both pure — the network is not involved.
@MainActor
func runWeatherSelfTests() {
    // --- Coordinates must actually be coarsened before they leave the Mac ---
    //
    // This is a privacy claim the app makes in its own settings pane, so it is worth a test rather
    // than a comment: a silently exact coordinate is a regression nobody would ever notice.
    precondition(WeatherService.coarsen(52.379189) == 52.4, "latitude must round to one decimal")
    precondition(WeatherService.coarsen(-4.899431) == -4.9, "a negative longitude must round too")
    precondition(WeatherService.coarsen(0) == 0, "zero must survive rounding")

    let url = WeatherService.url(latitude: 52.379189, longitude: 4.899431, fahrenheit: false)
    let query = url?.query ?? ""
    precondition(query.contains("latitude=52.4") && query.contains("longitude=4.9"),
                 "the request must carry the rounded coordinate, not the exact one: \(query)")
    precondition(!query.contains("52.379"), "the exact latitude must never reach the query string")
    precondition(url?.scheme == "https", "weather must never be fetched over plain HTTP")

    precondition(WeatherService.url(latitude: 0, longitude: 0, fahrenheit: true)?
                    .query?.contains("temperature_unit=fahrenheit") == true,
                 "the unit preference must reach the request")

    // --- Parsing a recorded payload ---
    let payload = Data("""
    {"current":{"temperature_2m":17.4,"apparent_temperature":16.1,"is_day":1,"weather_code":61},
     "daily":{"temperature_2m_max":[19.8],"temperature_2m_min":[11.2]}}
    """.utf8)
    guard let parsed = WeatherService.parse(payload) else {
        preconditionFailure("a well-formed payload must parse")
    }
    precondition(parsed.temperature == 17.4, "temperature must survive parsing")
    precondition(parsed.high == 19.8 && parsed.low == 11.2, "today's range must survive parsing")
    precondition(parsed.summary == "Rain", "code 61 is rain, got \(parsed.summary)")
    precondition(parsed.symbol == "cloud.rain.fill", "code 61 must pick the rain symbol")

    // --- A broken or partial payload must degrade, not crash ---
    precondition(WeatherService.parse(Data("not json".utf8)) == nil, "junk must parse to nil")
    precondition(WeatherService.parse(Data("{}".utf8)) == nil, "an empty object must parse to nil")
    precondition(WeatherService.parse(Data(#"{"current":{"temperature_2m":9}}"#.utf8)) == nil,
                 "a payload with no weather code must parse to nil rather than guessing")

    // A payload with no daily block is still usable — the range is optional, the temperature is not.
    let noDaily = WeatherService.parse(Data(#"{"current":{"temperature_2m":9,"weather_code":0}}"#.utf8))
    precondition(noDaily?.temperature == 9 && noDaily?.high == nil,
                 "a missing daily block must lose the range, not the reading")

    // --- Night codes pick night symbols ---
    precondition(WeatherService.symbol(for: 0, isDay: false) == "moon.stars.fill",
                 "a clear night must not draw the sun")
    precondition(WeatherService.symbol(for: 999, isDay: true) == "cloud.fill",
                 "an unknown WMO code must fall back rather than render nothing")
}


/// Natural-language dates and reminder ordering. Both pure; neither needs EventKit.
@MainActor
func runReminderSelfTests() {
    // --- The date comes out of the title, rather than being repeated back ---
    //
    // This is the whole point of the feature. A reminder called "Call Sam tomorrow at 3pm" that is
    // *also* due tomorrow at 3pm reads as a bug, and it is the obvious thing to get wrong.
    let calendar = Calendar.current
    let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()

    let lunch = NaturalDate.parse("Lunch with Sam tomorrow at 1pm", relativeTo: noon)
    precondition(lunch.title == "Lunch with Sam",
                 "the date must be removed from the title, got \(lunch.title.debugDescription)")
    precondition(lunch.date != nil, "a phrase naming a time must produce a date")
    precondition(lunch.hasTime, "1pm must register as a time, not just a day")

    // Trailing prepositions left behind by the removal.
    precondition(NaturalDate.parse("Standup on Monday", relativeTo: noon).title == "Standup",
                 "a dangling 'on' must be trimmed")
    precondition(NaturalDate.parse("Ship the build by Friday", relativeTo: noon).title
                    == "Ship the build", "a dangling 'by' must be trimmed")

    // --- A phrase with no date is still a valid reminder ---
    let plain = NaturalDate.parse("Buy milk", relativeTo: noon)
    precondition(plain.title == "Buy milk" && plain.date == nil,
                 "a phrase with no date must keep its whole title and have no due date")
    precondition(!plain.hasTime, "no date means no time")

    // --- A phrase that is only a date keeps its text rather than becoming untitled ---
    let bare = NaturalDate.parse("tomorrow", relativeTo: noon)
    precondition(!bare.title.isEmpty,
                 "a phrase that is only a date must keep its text, not create an untitled reminder")

    precondition(NaturalDate.parse("   ", relativeTo: noon).title.isEmpty,
                 "whitespace must produce nothing, so the add button has something to refuse")

    // --- A day with no clock time is a day, not midnight ---
    let allDay = NaturalDate.parse("Dentist on 14 March", relativeTo: noon)
    precondition(!allDay.hasTime,
                 "a date with no clock time must not claim one — otherwise it lands at midnight")

    // --- Ordering: dated first and soonest first, undated last ---
    func item(_ title: String, _ due: Date?) -> RemindersService.Item {
        RemindersService.Item(id: title, title: title, due: due, completed: false, listName: nil)
    }
    let now = Date()
    let sorted = RemindersService.sort([
        item("undated", nil),
        item("later", now.addingTimeInterval(7_200)),
        item("overdue", now.addingTimeInterval(-3_600)),
        item("soon", now.addingTimeInterval(600)),
    ], now: now)
    precondition(sorted.map(\.title) == ["overdue", "soon", "later", "undated"],
                 "overdue first, then soonest, undated last — got \(sorted.map(\.title))")

    precondition(item("late", now.addingTimeInterval(-60)).isOverdue, "a past due date is overdue")
    precondition(!item("soon", now.addingTimeInterval(60)).isOverdue, "a future due date is not")
    precondition(!item("undated", nil).isOverdue, "an undated reminder can never be overdue")
}


/// The P6 data sources: lyrics timing, VPN classification, agent transcripts. All pure.
@MainActor
func runP6SelfTests() {
    // --- LRC parsing ---
    //
    // Three timestamp shapes exist in the wild and the fractional part is ambiguous: "50" after a
    // dot is hundredths, "500" is milliseconds. Reading one as the other drifts every line by half
    // a second, which is exactly enough to be maddening and not enough to look broken.
    let lrc = """
    [ar:Someone]
    [00:12.50]First line
    [00:15.000]Second line
    [01:02]Third line
    [00:20.75][02:30.75]Repeated chorus
    """
    let lines = LRC.parse(lrc)
    precondition(lines.count == 5, "expected 5 timed lines, got \(lines.count)")
    precondition(lines[0].time == 12.5, "two fractional digits are hundredths, got \(lines[0].time)")
    precondition(lines[1].time == 15.0, "three fractional digits are milliseconds")
    precondition(lines.contains { $0.time == 62 }, "a timestamp with no fraction must parse")
    precondition(lines.filter { $0.text == "Repeated chorus" }.count == 2,
                 "a line with two timestamps must appear at both times")
    precondition(!lines.contains { $0.text.contains("ar:") },
                 "a metadata tag must never be treated as a lyric")
    precondition(lines.map(\.time) == lines.map(\.time).sorted(), "lines must come back in order")

    // --- Which line is showing ---
    precondition(LRC.index(at: 0, in: lines) == nil, "before the first line, nothing is showing")
    precondition(LRC.index(at: 12.5, in: lines) == 0, "the first line shows exactly on its stamp")
    precondition(LRC.index(at: 14.9, in: lines) == 0, "a line holds until the next one starts")
    precondition(LRC.index(at: 9_999, in: lines) == lines.count - 1,
                 "past the end, the last line holds rather than vanishing")
    precondition(LRC.index(at: 5, in: []) == nil, "an empty lyric set must not crash the lookup")

    // --- Unsynced lyrics are ignored ---
    let plainOnly = Data(#"{"plainLyrics":"words words words","syncedLyrics":""}"#.utf8)
    precondition(LyricsService.parse(plainOnly).isEmpty,
                 "unsynced lyrics must be ignored — a wall of text in a notch is no use")
    precondition(LyricsService.parse(Data("junk".utf8)).isEmpty, "junk must parse to nothing")

    // --- VPN classification ---
    //
    // macOS keeps several utun interfaces up at all times for its own services, so the existence of
    // one is not a VPN. What makes it one is carrying the default route — but the *name* test still
    // has to be right, and it is the half that can be tested without a VPN to hand.
    precondition(VPNDroplet.isTunnel("utun4"), "utun is a tunnel")
    precondition(VPNDroplet.isTunnel("ppp0"), "ppp is a tunnel")
    precondition(VPNDroplet.isTunnel("wg0"), "wireguard is a tunnel")
    precondition(!VPNDroplet.isTunnel("en0"), "ethernet is not a tunnel")
    precondition(!VPNDroplet.isTunnel("awdl0"), "AirDrop's interface is not a VPN")
    precondition(!VPNDroplet.isTunnel("bridge0"), "a bridge is not a tunnel")

    // --- Session timer ---
    let start = Date()
    precondition(VPNDroplet.elapsed(start, now: start.addingTimeInterval(5)) == "0m 05s",
                 "the first minute must read seconds, not 0m")
    precondition(VPNDroplet.elapsed(start, now: start.addingTimeInterval(3_845)) == "1h 04m",
                 "past an hour must read hours and minutes")
    precondition(VPNDroplet.elapsed(nil, now: start) == "—", "no start time must read as unknown")
    precondition(VPNDroplet.elapsed(start, now: start.addingTimeInterval(-10)) == "0m 00s",
                 "a clock that went backwards must clamp, not show a negative session")

    // --- Agent project names ---
    precondition(AgentProgressDroplet.prettyProject("-Users-me-Work-tyland") == "tyland",
                 "an encoded project path must read as the project")
    precondition(AgentProgressDroplet.prettyProject("plain") == "plain",
                 "an unencoded name must be left alone")

    // --- Scanning a directory that is not there must be quiet, not fatal ---
    precondition(AgentProgressDroplet.scan(
        roots: [("Nobody", "/nonexistent/path/for/self-test")], now: Date()
    ).isEmpty, "a missing agent directory must simply be skipped")
}
