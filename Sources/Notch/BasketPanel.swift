import AppKit
import SwiftUI

/// The floating catch-anywhere basket. Shake the pointer mid-drag and it appears under the cursor.
///
/// One instance app-wide, not one per island: it follows the cursor, and the cursor is on exactly
/// one screen.
@MainActor
final class BasketPanel: NSPanel {
    var onDrop: ((NSPasteboard) -> Bool)?

    private let view = BasketDropView()
    private var watchdog: Heartbeat.Token?
    private var dismissWork: DispatchWorkItem?
    private(set) var isShowing = false

    static let size = CGSize(width: 132, height: 132)

    init() {
        super.init(
            contentRect: CGRect(origin: .zero, size: Self.size),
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
        alphaValue = 0
        // Same level as the notch. The drag image is composited by the window server above every
        // window anyway, so the basket can never occlude what the user is carrying.
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = NotchPanel.everywhere

        view.onDrop = { [weak self] pasteboard in
            let accepted = self?.onDrop?(pasteboard) ?? false
            if accepted { self?.catchAndDismiss() }
            return accepted
        }
        contentView = view
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Pops the basket centred on the cursor, clamped onto the screen it is on.
    ///
    /// Suppressed when the pointer is already inside the notch's drop zone: two competing targets
    /// forty points apart is worse than one.
    func present(at point: CGPoint, suppressedIn zone: CGRect?) {
        if let zone, zone.contains(point) { return }
        guard !isShowing else {
            setFrameOrigin(clampedOrigin(for: point))
            return
        }
        isShowing = true
        dismissWork?.cancel()
        dismissWork = nil
        view.reset()
        setFrameOrigin(clampedOrigin(for: point))
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            animator().alphaValue = 1
        }
        watchdog = Heartbeat.shared.subscribe(.fast) { [weak self] in
            guard NSEvent.pressedMouseButtons == 0 else { return }
            self?.dismiss()
        }
    }

    private func clampedOrigin(for point: CGPoint) -> CGPoint {
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
            ?? NSScreen.main
        let visible = (screen?.visibleFrame ?? .zero).insetBy(dx: 8, dy: 8)
        var origin = CGPoint(x: point.x - Self.size.width / 2, y: point.y - Self.size.height / 2)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - Self.size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - Self.size.height)
        return origin
    }

    /// A drop landing on the mouse-up frame still has to register, so the basket lingers briefly
    /// rather than vanishing the instant the button comes up.
    func dismiss(after delay: TimeInterval = 0.25) {
        guard isShowing else { return }
        if let watchdog { Heartbeat.shared.cancel(watchdog) }
        watchdog = nil
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isShowing else { return }
            self.isShowing = false
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.12
                self.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, !self.isShowing else { return }
                self.orderOut(nil)
            })
        }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func catchAndDismiss() {
        view.playCatch()
        dismiss(after: 0.32)
    }
}

final class BasketDropView: NSView {
    var onDrop: ((NSPasteboard) -> Bool)?

    private var host: NSHostingView<BasketView>?
    private var state = BasketView.State()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let hosting = NSHostingView(rootView: BasketView(state: state))
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = bounds
        addSubview(hosting)
        host = hosting
        registerForDraggedTypes(ShelfPayload.acceptedTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func reset() {
        state.isTargeted = false
        state.caught = false
    }

    func playCatch() { state.caught = true }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = DropZoneView.operation(for: sender.draggingSourceOperationMask)
        state.isTargeted = operation != []
        return operation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        DropZoneView.operation(for: sender.draggingSourceOperationMask)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { state.isTargeted = false }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        state.isTargeted = false
        return onDrop?(sender.draggingPasteboard) ?? false
    }
}
