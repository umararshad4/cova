import SwiftUI

/// What can go on the Home grid.
///
/// Deliberately *not* a member of the `Droplet` protocol, for the same reason settings panes are
/// not: it keeps SwiftUI out of `*Droplet.swift`, which is what lets `check-settings.sh` keep
/// telling the truth about dead preferences. It also keeps `AnyView` out of the island's hot path
/// — the catalog is only consulted while the Home pane is actually open.
struct ShelfWidget: Identifiable, Equatable {
    enum Span: String, Codable, CaseIterable {
        case small
        case wide

        var columns: Int { self == .wide ? 2 : 1 }
    }

    let id: String
    let title: String
    let symbol: String
    /// The droplet that has to be on for this widget to have anything to show. Nil means always.
    let requires: String?
    let defaultSpan: Span

    static let catalog: [ShelfWidget] = [
        ShelfWidget(id: "nowPlaying", title: "Now Playing", symbol: "music.note",
                    requires: "media", defaultSpan: .wide),
        ShelfWidget(id: "calendar", title: "Calendar", symbol: "calendar",
                    requires: "calendar", defaultSpan: .wide),
        ShelfWidget(id: "battery", title: "Battery", symbol: "battery.75",
                    requires: "battery", defaultSpan: .small),
        ShelfWidget(id: "downloads", title: "Downloads", symbol: "arrow.down.circle",
                    requires: "downloads", defaultSpan: .small),
        ShelfWidget(id: "device", title: "Device", symbol: "airpodspro",
                    requires: "bluetooth", defaultSpan: .small),
        ShelfWidget(id: "shelf", title: "Shelf", symbol: "tray.full",
                    requires: "shelf", defaultSpan: .wide),
        ShelfWidget(id: "timer", title: "Timer", symbol: "timer",
                    requires: "timer", defaultSpan: .small),
        ShelfWidget(id: "audioOutput", title: "Output", symbol: "airplayaudio",
                    requires: "audioOutput", defaultSpan: .small),
        ShelfWidget(id: "weather", title: "Weather", symbol: "cloud.sun",
                    requires: "weather", defaultSpan: .small),
        ShelfWidget(id: "notes", title: "Scratch pad", symbol: "note.text",
                    requires: "notes", defaultSpan: .small),
        ShelfWidget(id: "quickActions", title: "Quick actions", symbol: "square.grid.2x2",
                    requires: "quickActions", defaultSpan: .wide),
        ShelfWidget(id: "emoji", title: "Emoji", symbol: "face.smiling",
                    requires: "emoji", defaultSpan: .wide),
        ShelfWidget(id: "reminders", title: "Reminders", symbol: "checklist",
                    requires: "reminders", defaultSpan: .small),
        ShelfWidget(id: "notifications", title: "Notifications", symbol: "bell.badge",
                    requires: "notifications", defaultSpan: .wide),
        ShelfWidget(id: "lyrics", title: "Lyrics", symbol: "quote.bubble",
                    requires: "lyrics", defaultSpan: .wide),
        ShelfWidget(id: "vpn", title: "VPN", symbol: "lock.shield",
                    requires: "vpn", defaultSpan: .small),
        ShelfWidget(id: "agents", title: "Coding agents", symbol: "chevron.left.forwardslash.chevron.right",
                    requires: "agents", defaultSpan: .small),
        ShelfWidget(id: "transcribe", title: "Dictation", symbol: "waveform.badge.mic",
                    requires: "transcribe", defaultSpan: .small),
    ]

    static func named(_ id: String) -> ShelfWidget? { catalog.first { $0.id == id } }
}

/// The user's Home layout: an ordered list of widgets with their spans.
///
/// Persisted as JSON in a single preference rather than as a pile of keys, because the shape is a
/// list and `@Stored` only knows how to hold `[String]`. One key, one decode.
struct ShelfLayout: Codable, Equatable {
    struct Slot: Codable, Equatable, Identifiable {
        var widget: String
        var span: ShelfWidget.Span
        var id: String { widget }
    }

    var slots: [Slot]

    static let `default` = ShelfLayout(slots: [
        Slot(widget: "nowPlaying", span: .wide),
        Slot(widget: "calendar", span: .small),
        Slot(widget: "shelf", span: .small),
    ])

    /// Unknown ids are dropped rather than rendered as a hole: a widget can disappear between
    /// versions, and a layout saved by a newer build must degrade rather than break.
    static func decode(_ raw: String) -> ShelfLayout {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ShelfLayout.self, from: data)
        else { return .default }
        let known = decoded.slots.filter { ShelfWidget.named($0.widget) != nil }
        return known.isEmpty ? .default : ShelfLayout(slots: known)
    }

    func encoded() -> String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// What the picker rail offers: everything not already placed.
    func available() -> [ShelfWidget] {
        let placed = Set(slots.map(\.widget))
        return ShelfWidget.catalog.filter { !placed.contains($0.id) }
    }

    mutating func add(_ id: String) {
        guard let widget = ShelfWidget.named(id), !slots.contains(where: { $0.widget == id })
        else { return }
        slots.append(Slot(widget: id, span: widget.defaultSpan))
    }

    mutating func remove(_ id: String) { slots.removeAll { $0.widget == id } }

    mutating func move(_ id: String, before other: String) {
        guard let from = slots.firstIndex(where: { $0.widget == id }), id != other else { return }
        let slot = slots.remove(at: from)
        let to = slots.firstIndex { $0.widget == other } ?? slots.count
        slots.insert(slot, at: to)
    }
}

/// The countdown ring that replaces the notch's leading glyph while a timer runs.
struct TimerRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(.orange.opacity(0.22), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: max(fraction, 0.001))
                .stroke(.orange, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 19, height: 19)
    }
}
