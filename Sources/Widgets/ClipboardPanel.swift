import AppKit
import SwiftUI

/// Clipboard history, as a row of cards with search and collections.
struct ClipboardPanel: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var settings = Settings.shared

    @State private var searching = false
    @State private var confirmation: UUID?

    var body: some View {
        VStack(spacing: 8) {
            header

            if store.visible.isEmpty {
                empty
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.visible) { entry in
                            ClipboardCard(
                                entry: entry,
                                store: store,
                                confirmed: confirmation == entry.id,
                                onUse: { use(entry) }
                            )
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .frame(height: 156)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                searching.toggle()
                if !searching { store.query = "" }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(.white.opacity(searching ? 0.18 : 0.08)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.8))

            if searching {
                TextField(L("Search"), text: $store.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.white.opacity(0.1)))
            } else {
                chips
            }

            Spacer(minLength: 0)

            Button(L("Clear")) { store.clear() }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .help("Removes everything except pinned entries")
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                chip(nil, label: L("Clipboard"), symbol: "clock.arrow.circlepath")
                ForEach(settings.clipboardCollections, id: \.self) { name in
                    chip(name, label: name, symbol: nil)
                }
            }
        }
    }

    private func chip(_ value: String?, label: String, symbol: String?) -> some View {
        let selected = store.activeCollection == value
        return Button {
            store.activeCollection = value
        } label: {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 9))
                } else {
                    Circle()
                        .fill(ClipboardCollection.color(for: value))
                        .frame(width: 6, height: 6)
                }
                Text(label).font(.system(size: 10, weight: .medium)).lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(.white.opacity(selected ? 0.12 : 0)))
            .foregroundStyle(.white.opacity(selected ? 0.95 : 0.55))
        }
        .buttonStyle(.plain)
    }

    private var empty: some View {
        VStack(spacing: 5) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text(store.query.isEmpty ? L("Nothing copied yet") : L("No matches"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Text("Copy something and it appears here. Passwords never do.")
                .font(.system(size: 10))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 156)
    }

    private func use(_ entry: ClipboardEntry) {
        Paster.paste(entry, from: store, directly: settings.clipboardPasteDirectly)
        confirmation = entry.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if confirmation == entry.id { confirmation = nil }
        }
    }
}

/// One history card: a coloured band naming its collection, a preview, and a footer of facts.
struct ClipboardCard: View {
    let entry: ClipboardEntry
    @ObservedObject var store: ClipboardStore
    let confirmed: Bool
    let onUse: () -> Void

    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            band
            body_
            footer
        }
        .frame(width: 168, height: 152)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.07)))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(hovering ? Color.white.opacity(0.9) : Color.white.opacity(0.08),
                        lineWidth: hovering ? 1.5 : 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .scaleEffect(hovering ? 1.025 : 1)
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: confirmed)
        .onHover { hovering = $0 }
        .onTapGesture(perform: onUse)
        .contextMenu { menu }
    }

    private var band: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.collection ?? title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(relativeTime)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 0)
            Image(systemName: entry.pinned ? "pin.fill" : entry.kind.symbol)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .background(ClipboardCollection.color(for: entry.collection ?? entry.sourceAppName))
    }

    @ViewBuilder
    private var body_: some View {
        Group {
            if confirmed {
                VStack(spacing: 3) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.accentColor)
                    Text(Settings.shared.clipboardPasteDirectly && Paster.canPasteDirectly
                         ? "Pasted" : "Copied — press ⌘V")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entry.kind == .image, let image = store.image(for: entry) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(6)
            } else {
                Text(entry.text)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 9)
                    .padding(.top, 7)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Image(systemName: entry.pinned ? "star.fill" : "star")
                .font(.system(size: 8))
                .foregroundStyle(entry.pinned ? .yellow : .white.opacity(0.4))
            Text("\(entry.characterCount) characters")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 8))
                .foregroundStyle(.white.opacity(0.4))
            Text("\(entry.lineCount)")
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.horizontal, 9)
        .padding(.bottom, 7)
    }

    private var title: String {
        entry.sourceAppName ?? entry.kind.rawValue.capitalized
    }

    private var relativeTime: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: entry.createdAt, relativeTo: Date())
    }

    @ViewBuilder
    private var menu: some View {
        Button(entry.pinned ? L("Unpin") : L("Pin")) { store.togglePin(entry.id) }
        if let ocr = entry.ocrText, !ocr.isEmpty {
            Button("Copy recognised text") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(ocr, forType: .string)
                store.expect(changeCount: NSPasteboard.general.changeCount)
            }
        }
        let collections = Settings.shared.clipboardCollections
        if !collections.isEmpty {
            Menu("Move to") {
                Button("Clipboard") { store.assign(entry.id, to: nil) }
                ForEach(collections, id: \.self) { name in
                    Button(name) { store.assign(entry.id, to: name) }
                }
            }
        }
        Divider()
        Button(L("Remove")) { store.remove(entry.id) }
    }
}
