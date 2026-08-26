import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The tray: everything parked on the shelf, as draggable tiles.
struct ShelfPanel: View {
    @ObservedObject var store: ShelfStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header

            if store.items.isEmpty {
                empty
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.items) { item in
                            ShelfTile(item: item, store: store)
                                // A dropped file lands rather than appears, and a removed one
                                // collapses rather than blinking out.
                                .transition(.asymmetric(
                                    insertion: .scale(scale: 0.7).combined(with: .opacity),
                                    removal: .scale(scale: 0.85).combined(with: .opacity)
                                ))
                        }
                    }
                    .padding(.horizontal, 1)
                    .animation(
                        reduceMotion
                            ? .easeOut(duration: 0.14)
                            : .spring(response: 0.34, dampingFraction: 0.74),
                        value: store.items.map(\.id)
                    )
                }
                .frame(height: 88)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(store.items.isEmpty ? L("Shelf") : L("%@ on the shelf", "\(store.items.count)"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)
            Spacer(minLength: 0)
            if !store.items.isEmpty {
                Button(L("Clear")) { store.clear() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .help("Removes everything except pinned items")
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 5) {
            Image(systemName: "tray")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text(L("Drop files on the notch"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Text("Or shake the pointer mid-drag and a basket appears wherever you are.")
                .font(.system(size: 10))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 88)
    }
}

/// One tile. Draggable out, removable, pinnable.
struct ShelfTile: View {
    let item: ShelfItem
    @ObservedObject var store: ShelfStore

    @State private var thumbnail: NSImage?
    @State private var hovering = false

    private var isSelected: Bool { store.selection.contains(item.id) }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(5)
                } else {
                    Image(systemName: symbolName)
                        .font(.system(size: 19, weight: .light))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .frame(width: 62, height: 54)
            .overlay(alignment: .topTrailing) { badges }
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(isSelected ? Color.white.opacity(0.9) : Color.white.opacity(0.08),
                            lineWidth: isSelected ? 1.5 : 1)
            }
            .opacity(item.isStale ? 0.45 : 1)

            Text(item.displayName)
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 66)
        }
        .background {
            // The AppKit drag source sits behind the tile, sized to it. SwiftUI's `.draggable`
            // is macOS 13, but it has no multi-select story and routinely fails to detach the
            // drag image from a non-activating panel at shielding level.
            ShelfDragSource(item: item, store: store)
        }
        .contentShape(Rectangle())
        .scaleEffect(hovering ? 1.04 : 1)
        .animation(.spring(response: 0.26, dampingFraction: 0.7), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.72), value: isSelected)
        .onHover { hovering = $0 }
        .onTapGesture { toggleSelection() }
        .contextMenu { menu }
        .onAppear(perform: loadThumbnail)
        .help(item.isStale ? "\(item.displayName) — moved or unavailable" : item.displayName)
    }

    @ViewBuilder
    private var badges: some View {
        if item.pinned {
            Image(systemName: "pin.fill")
                .font(.system(size: 8))
                .foregroundStyle(.yellow)
                .padding(3)
        } else if hovering {
            Button {
                store.remove(ids: [item.id])
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.8), .black.opacity(0.55))
            }
            .buttonStyle(.plain)
            .offset(x: 4, y: -4)
        }
    }

    @ViewBuilder
    private var menu: some View {
        Button(item.pinned ? L("Unpin") : L("Pin")) { store.togglePin(item.id) }
        if let url = item.url {
            Button(L("Open")) { NSWorkspace.shared.open(url) }
            Button(L("Reveal in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            Button(L("Copy Path")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
            }
            Button(L("Share…")) { ShelfSharing.share([url]) }
        }
        Divider()
        Button(L("Remove")) { store.remove(ids: [item.id]) }
    }

    private var symbolName: String {
        guard let type = item.type else { return "doc" }
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .movie) { return "film" }
        if type.conforms(to: .audio) { return "waveform" }
        if type.conforms(to: .archive) { return "doc.zipper" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .text) { return "doc.text" }
        return "doc"
    }

    /// Selection follows the Finder's rules: plain click replaces, ⌘ toggles, ⇧ adds.
    private func toggleSelection() {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if store.selection.contains(item.id) {
                store.selection.remove(item.id)
            } else {
                store.selection.insert(item.id)
            }
        } else if flags.contains(.shift) {
            store.selection.insert(item.id)
        } else {
            store.selection = store.selection == [item.id] ? [] : [item.id]
        }
    }

    private func loadThumbnail() {
        guard let url = item.url, !item.isStale else { return }
        if let hit = ShelfThumbnailer.shared.cached(item.id) {
            thumbnail = hit
            return
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        ShelfThumbnailer.shared.thumbnail(for: item.id, url: url, scale: scale) { image in
            thumbnail = image
        }
    }
}

/// AirDrop, Messages, Mail — whatever the system offers for these files.
///
/// The picker is a popover, and a popover from a non-activating panel at shielding level opens
/// behind it. Activating for the picker's lifetime is correct here and nowhere else: the user
/// explicitly asked for a share sheet.
@MainActor
enum ShelfSharing {
    static func share(_ urls: [URL]) {
        guard !urls.isEmpty, let window = NSApp.keyWindow ?? NSApp.windows.first else { return }
        NSApp.activate(ignoringOtherApps: true)
        let picker = NSSharingServicePicker(items: urls)
        picker.show(
            relativeTo: CGRect(x: window.frame.width / 2, y: 0, width: 1, height: 1),
            of: window.contentView ?? NSView(),
            preferredEdge: .minY
        )
    }
}
