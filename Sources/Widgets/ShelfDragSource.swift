import AppKit
import SwiftUI

/// Makes a shelf tile draggable into any other app.
///
/// AppKit rather than SwiftUI's `.draggable`, for three reasons that all bite in this window:
/// `.draggable` has no multi-item story, it copies bytes through an `NSItemProvider` instead of
/// handing over a file URL, and it frequently fails to detach the drag image from a
/// `.nonactivatingPanel` at shielding level.
struct ShelfDragSource: NSViewRepresentable {
    let item: ShelfItem
    let store: ShelfStore

    func makeNSView(context: Context) -> DragSourceView {
        let view = DragSourceView()
        view.item = item
        view.store = store
        view.removeOnDragOut = store.removeOnDragOut
        return view
    }

    func updateNSView(_ view: DragSourceView, context: Context) {
        view.item = item
        view.store = store
        view.removeOnDragOut = store.removeOnDragOut
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var item: ShelfItem?
    var store: ShelfStore?
    /// Whether a drag that ends successfully should take the item off the shelf.
    var removeOnDragOut = false

    private var origin: NSPoint?

    override func mouseDown(with event: NSEvent) {
        origin = event.locationInWindow
        // Deliberately not consumed: the SwiftUI tap gesture above handles selection.
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin, let item, let store else { return super.mouseDragged(with: event) }
        let travelled = hypot(event.locationInWindow.x - origin.x,
                              event.locationInWindow.y - origin.y)
        guard travelled > 4 else { return }
        self.origin = nil

        // Drag the whole selection when this tile is part of it; otherwise just this one.
        let dragged: [ShelfItem] = store.selection.contains(item.id)
            ? store.items.filter { store.selection.contains($0.id) }
            : [item]
        let urls = dragged.compactMap(\.url)
        guard !urls.isEmpty else { return }

        let items: [NSDraggingItem] = zip(dragged, urls).enumerated().map { index, pair in
            let dragging = NSDraggingItem(pasteboardWriter: pair.1 as NSURL)
            let image = ShelfThumbnailer.shared.cached(pair.0.id)
                ?? NSWorkspace.shared.icon(forFile: pair.1.path)
            // Fanned slightly so a multi-item drag reads as more than one file.
            let offset = CGFloat(index) * 3
            dragging.setDraggingFrame(
                CGRect(x: bounds.minX + offset, y: bounds.minY - offset,
                       width: bounds.width, height: bounds.height),
                contents: image
            )
            return dragging
        }

        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .stack
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    /// Always `.copy`, in every context.
    ///
    /// A shelf that `.move`s would take the file out of the folder it came from — dragging a
    /// document to a Mail compose window would delete it off the user's Desktop. The shelf is a
    /// staging area, not a cut buffer.
    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        guard removeOnDragOut, operation != [], let item, let store else { return }
        let ids: Set<UUID> = store.selection.contains(item.id) ? store.selection : [item.id]
        Task { @MainActor in store.remove(ids: ids) }
    }
}
