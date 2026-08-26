import AppKit
import ApplicationServices

/// Knows when a drag is in flight, what it is carrying, and when the pointer is being shaken.
///
/// **This registers no keyboard mask, deliberately.** `NSEvent.addGlobalMonitorForEvents` requires
/// Accessibility for keyboard-class masks only; mouse events carry no TCC gate. Adding `.keyDown`
/// here would quietly make the whole app depend on a permission it advertises that it never asks
/// for — and that grant resets on every rebuild.
@MainActor
final class DragWatcher {
    /// A drag started, carrying something the shelf can accept.
    var onBegin: ((ShelfPayload) -> Void)?
    /// The pointer moved during such a drag.
    var onMove: ((CGPoint) -> Void)?
    /// The pointer was shaken during such a drag.
    var onShake: ((CGPoint) -> Void)?
    /// The drag ended, however it ended.
    var onEnd: (() -> Void)?

    var sensitivity: Double = 0.5 {
        didSet { jiggle.tuning = JiggleDetector.Tuning(sensitivity: sensitivity) }
    }

    private var monitors: [Any] = []
    private var jiggle = JiggleDetector(sensitivity: 0.5)
    private var lastDragChangeCount = 0
    private(set) var isDragging = false

    /// Local *and* global. A global monitor never sees events delivered to our own windows, so a
    /// drag begun over the island would otherwise be invisible.
    func start() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) {
            monitors.append(local)
        }
        lastDragChangeCount = NSPasteboard(name: .drag).changeCount
        Debug.log("drag watcher: \(monitors.count) monitors")
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        finish()
    }

    /// Whether mouse events are actually arriving. Surfaced in Settings › Privacy so a future macOS
    /// change that silently breaks this is visible rather than a mystery.
    private(set) var eventsSeen = 0

    private func handle(_ event: NSEvent) {
        if eventsSeen == 0 {
            // The discriminating fact, logged once: mouse-class global monitors carry no TCC gate,
            // unlike keyboard-class ones. If a future macOS changes that, this line says so — and
            // `receivingMouseEvents` surfaces it in Settings rather than the shelf just going quiet.
            Debug.log("drag watcher: first mouse event, accessibility trusted=\(AXIsProcessTrusted())")
        }
        eventsSeen &+= 1
        switch event.type {
        case .leftMouseDown:
            finish()
        case .leftMouseDragged:
            let location = NSEvent.mouseLocation
            if !isDragging { classify() }
            guard isDragging else { return }
            onMove?(location)
            if jiggle.accept(point: location, at: event.timestamp) { onShake?(location) }
        case .leftMouseUp:
            finish()
        default:
            break
        }
    }

    /// Reads the drag pasteboard once per gesture. A window drag or a rubber-band selection writes
    /// nothing to it, so neither can ever arm the drop zone or the basket — which is the primary
    /// defence against a basket that pops up while you are dragging a window title bar.
    private func classify() {
        let pasteboard = NSPasteboard(name: .drag)
        let count = pasteboard.changeCount
        guard count != lastDragChangeCount else { return }
        lastDragChangeCount = count
        guard let payload = ShelfPayload.read(pasteboard) else {
            Debug.log("drag watcher: pasteboard \(count) carries nothing droppable "
                      + "(\(pasteboard.types?.map(\.rawValue).joined(separator: ",") ?? "none"))")
            return
        }
        Debug.log("drag watcher: armed for \(payload)")
        isDragging = true
        jiggle.reset()
        onBegin?(payload)
    }

    private func finish() {
        jiggle.reset()
        guard isDragging else { return }
        isDragging = false
        onEnd?()
    }
}
