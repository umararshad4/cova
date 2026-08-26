import AppKit
import SwiftUI

/// `Tyland --render-ui <dir>`. Renders the island's states to PNGs offscreen — no panel, no
/// hover, no menu bar. The design harness: every visual change gets verified here first.
@MainActor
func renderUIStates(to directory: String) {
    let dir = URL(fileURLWithPath: directory, isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

    // Synthetic notch geometry, same as a non-notch Mac gets.
    let geometry = NotchGeometry(
        collapsedSize: NotchGeometry.syntheticSize,
        centerX: IslandCoordinator.expandedSize.width / 2,
        topY: 0,
        isPhysical: false
    )

    let scratch = URL(fileURLWithPath: NSTemporaryDirectory())

    func render(_ name: String, _ size: CGSize,
                shelf: ShelfStore? = nil, clipboard: ClipboardStore? = nil,
                _ configure: (IslandCoordinator) -> Void) {
        let coordinator = IslandCoordinator(
            geometry: geometry,
            shelf: shelf ?? ShelfStore(directory: scratch),
            clipboard: clipboard ?? ClipboardStore(directory: scratch)
        )
        configure(coordinator)

        let host = NSHostingView(rootView: ZStack {
            // Mid-grey backdrop: without it the black island renders black-on-black.
            Rectangle().fill(Color(white: 0.55))
            IslandView(coordinator: coordinator)
        })
        host.frame = CGRect(origin: .zero, size: CGSize(
            width: size.width + IslandCoordinator.panelPadding * 2,
            height: size.height + IslandCoordinator.panelPadding
        ))
        host.layoutSubtreeIfNeeded()

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            FileHandle.standardError.write("render \(name): no bitmap rep\n".data(using: .utf8)!)
            return
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
        print("rendered \(name)")
    }

    var media = MediaState()
    media.title = "Whatchu Gonna Do - Sped Up"
    media.artist = "Mr Flintstone"
    media.duration = 236
    media.elapsed = 18
    media.rate = 1
    media.stamp = Date().timeIntervalSince1970

    let events = CalendarPanel.demoEvents

    render("1-idle-ambient", geometry.collapsedSize) {
        $0.events = events
    }

    render("2-pill-nowplaying", geometry.collapsedSize) {
        $0.media = media
        $0.push(.nowPlaying)
    }

    render("3-hud-volume", geometry.collapsedSize) {
        $0.push(.volume(level: 0.35, muted: false))
    }

    render("4-expanded-nowplaying", IslandCoordinator.expandedSize) {
        $0.media = media
        $0.push(.nowPlaying)
        $0.toggle()
    }

    render("5-expanded-calendar", IslandCoordinator.expandedSize) {
        $0.events = events
        $0.toggle()
    }

    render("6-expanded-home", IslandCoordinator.expandedSize(for: .home),
           shelf: ShelfStore.demo()) {
        $0.media = media
        $0.events = events
        $0.battery = .init(percent: 68, isCharging: true, isPluggedIn: true, isCharged: false)
        $0.push(.nowPlaying)
        $0.expandedPane = .home
        $0.toggle()
        $0.expandedPane = .home
    }

    let trayPane = IslandCoordinator.expandedSize(for: .tray)

    render("7-expanded-shelf", trayPane, shelf: ShelfStore.demo()) {
        $0.expandedPane = .tray
        $0.toggle()
    }

    render("7b-expanded-shelf-empty", trayPane) {
        $0.expandedPane = .tray
        $0.toggle()
    }

    render("8-expanded-clipboard", IslandCoordinator.expandedSize(for: .clipboard),
           clipboard: ClipboardStore.demo()) {
        $0.expandedPane = .clipboard
        $0.toggle()
    }

    render("9-pill-shelf-drop", geometry.collapsedSize) {
        $0.push(.shelf(count: 3))
    }

    // The lock screen is its own window on its own CGS Space, so it renders standalone too — and
    // it is the one surface that is otherwise only inspectable by locking the Mac.
    let locked = IslandCoordinator(geometry: geometry, shelf: ShelfStore(directory: scratch))
    locked.media = media
    locked.battery = .init(percent: 68, isCharging: true, isPluggedIn: true, isCharged: false)
    locked.events = events
    locked.displayBrightness = 0.72
    locked.systemVolume = 0.35
    locked.volumeIsSettable = true
    renderStandalone("12-lock-screen", CGSize(width: 560, height: 235), to: dir) {
        AnyView(LockScreenView(coordinator: locked).padding(6))
    }

    let quiet = IslandCoordinator(geometry: geometry, shelf: ShelfStore(directory: scratch))
    quiet.battery = .init(percent: 41, isCharging: false, isPluggedIn: false, isCharged: false)
    quiet.displayBrightness = 0.5
    quiet.systemVolume = 0.6
    quiet.volumeIsSettable = true
    renderStandalone("13-lock-screen-quiet", CGSize(width: 560, height: 115), to: dir) {
        AnyView(LockScreenView(coordinator: quiet).padding(6))
    }

    // The drop overlay and the basket are their own windows, so they render standalone rather than
    // through a coordinator.
    renderStandalone("10-drop-zone", CGSize(width: 300, height: 140), to: dir) {
        AnyView(ShelfDropOverlay(isTargeted: true))
    }
    renderStandalone("11-basket", BasketPanel.size, to: dir) {
        let state = BasketView.State()
        state.isTargeted = true
        return AnyView(BasketView(state: state))
    }
}

/// For surfaces that are not the island — the drop overlay and the floating basket.
@MainActor
private func renderStandalone(
    _ name: String, _ size: CGSize, to dir: URL, _ build: () -> AnyView
) {
    let host = NSHostingView(rootView: ZStack {
        Rectangle().fill(Color(white: 0.55))
        build()
    })
    host.frame = CGRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
    host.cacheDisplay(in: host.bounds, to: rep)
    guard let png = rep.representation(using: .png, properties: [:]) else { return }
    try? png.write(to: dir.appendingPathComponent("\(name).png"))
    print("rendered \(name)")
}
