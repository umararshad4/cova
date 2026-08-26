import AppKit
import SwiftUI

/// A transparent strip across the top of a screen that catches drags aimed at the notch.
///
/// **Why a second panel rather than growing `NotchPanel`.** `NotchPanel` is deliberately sized to
/// the island *as it is now*, because a window larger than the island swallows menu-bar clicks and
/// AppKit does not forward them. Its comments document three separate bugs fixed by that
/// arrangement, and all three come straight back if the drag path resizes it: a drag that ends
/// somewhere else strands a large window over the menu bar for at least the 0.45 s shrink defer
/// (forever, on a missed mouse-up), and `hotZone` is derived from `currentSize` precisely so hover
/// cannot feed itself. Registering the hosting view for dragged types does not work either — it is
/// chicken-and-egg, since `draggingEntered` only fires once the drag is already inside a 228×46
/// window, and `hitTest` returns nil over most of it.
///
/// At rest this window costs nothing: `alphaValue` 0 and `ignoresMouseEvents`, which makes it
/// transparent to drags and to the menu bar alike.
final class DropZonePanel: NSPanel {
    /// Fires with the dropped pasteboard. Returns whether the drop was accepted.
    var onDrop: ((NSPasteboard) -> Bool)?

    private let view = DropZoneView()
    private var geometry: NotchGeometry
    private var watchdog: Heartbeat.Token?
    private(set) var isArmed = false

    /// How far down the screen the zone reaches. Generous, because a drag aimed at a 32pt notch is
    /// aimed by hand.
    var zoneHeight: CGFloat = 150

    init(geometry: NotchGeometry, screen: NSScreen) {
        self.geometry = geometry
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        alphaValue = 0
        // One above the notch, so the island can never intercept a drop meant for the zone.
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        collectionBehavior = NotchPanel.everywhere

        view.onDrop = { [weak self] pasteboard in self?.onDrop?(pasteboard) ?? false }
        contentView = view
        applyFrame()
        orderFrontRegardless()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func update(geometry: NotchGeometry) {
        self.geometry = geometry
        applyFrame()
    }

    private func applyFrame() {
        let width = IslandCoordinator.maxExpandedSize.width + 80
        setFrame(
            CGRect(x: geometry.centerX - width / 2,
                   y: geometry.topY - zoneHeight,
                   width: width, height: zoneHeight),
            display: false
        )
    }

    // MARK: - Arming

    func arm(_ payload: ShelfPayload) {
        guard !isArmed else { return }
        isArmed = true
        view.payloadKind = payload
        applyFrame()
        ignoresMouseEvents = false
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            animator().alphaValue = 1
        }
        // Belt and braces, and the reason this is safe to ship: a missed mouse-up would otherwise
        // leave a live window over the top 150pt of the screen — the menu bar included — forever.
        // Same shape as `NotchPanel.watchForExit()`, and it exists only while armed.
        watchdog = Heartbeat.shared.subscribe(.fast) { [weak self] in
            guard NSEvent.pressedMouseButtons == 0 else { return }
            self?.disarm()
        }
    }

    /// Idempotent, and called from four places: mouse-up, a completed drop, the drag ending, and
    /// the watchdog. Over-calling it is free; under-calling it is the worst bug in the app.
    func disarm() {
        guard isArmed else { return }
        isArmed = false
        view.isTargeted = false
        if let watchdog { Heartbeat.shared.cancel(watchdog) }
        watchdog = nil
        ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            animator().alphaValue = 0
        }
    }

    func setVisible(_ visible: Bool) {
        if visible {
            collectionBehavior = NotchPanel.everywhere
            orderFrontRegardless()
        } else {
            disarm()
            if isVisible { orderOut(nil) }
        }
    }
}

/// The registered drag destination. A plain `NSView` — `hitTest` is untouched, so none of
/// `NotchPanel`'s careful hover machinery is involved in the drop path at all.
final class DropZoneView: NSView {
    var onDrop: ((NSPasteboard) -> Bool)?
    var payloadKind: ShelfPayload?

    var isTargeted = false {
        didSet {
            guard isTargeted != oldValue else { return }
            host?.rootView = ShelfDropOverlay(isTargeted: isTargeted)
        }
    }

    private var host: NSHostingView<ShelfDropOverlay>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let hosting = NSHostingView(rootView: ShelfDropOverlay(isTargeted: false))
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = bounds
        addSubview(hosting)
        host = hosting
        registerForDraggedTypes(ShelfPayload.acceptedTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Always `.copy`, and never forced when the source offers nothing.
    ///
    /// A shelf that accepted `.move` would take the file out of the folder it came from — dropping
    /// a document from the Desktop onto the notch would delete it. Pure and static so
    /// `--self-test` can assert it without a window.
    static func operation(for source: NSDragOperation) -> NSDragOperation {
        source.contains(.copy) ? .copy : []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = Self.operation(for: sender.draggingSourceOperationMask)
        isTargeted = operation != []
        return operation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.operation(for: sender.draggingSourceOperationMask)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isTargeted = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isTargeted = false
        // URLs only — no disk I/O on this path. Reading a file here could block the main actor on
        // a TCC prompt, which is the failure that once stalled every MainActor task in the process.
        return onDrop?(sender.draggingPasteboard) ?? false
    }
}
