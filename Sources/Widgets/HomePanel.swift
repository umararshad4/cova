import AppKit
import SwiftUI

/// The Home pane: a grid of widgets the user composes.
struct HomePanel: View {
    @ObservedObject var coordinator: IslandCoordinator
    @ObservedObject var settings = Settings.shared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var editing = false
    @State private var draft: ShelfLayout?

    private var layout: ShelfLayout {
        draft ?? ShelfLayout.decode(settings.shelfHomeLayout)
    }

    var body: some View {
        VStack(spacing: 6) {
            if visibleSlots.isEmpty {
                empty
            } else {
                grid
            }
            if editing { pickerRail }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onDisappear { commit() }
    }

    /// A widget whose droplet is switched off has nothing to draw, so it is not drawn — rather
    /// than rendering an empty card that looks broken.
    private var visibleSlots: [ShelfLayout.Slot] {
        layout.slots.filter { slot in
            guard let widget = ShelfWidget.named(slot.widget) else { return false }
            guard let required = widget.requires,
                  let droplet = DropletRegistry.droplet(required) else { return true }
            return editing || DropletContext.inspector.wants(droplet)
        }
    }

    /// Packs the slots into rows: a wide widget takes a whole row, two small ones share one.
    ///
    /// Built by hand rather than with `LazyVGrid` + `gridCellColumns`, because that modifier only
    /// does anything inside a `Grid` — in a lazy grid it is silently ignored, which would have made
    /// `span` another preference that does nothing.
    static func rows(_ slots: [ShelfLayout.Slot]) -> [[ShelfLayout.Slot]] {
        var rows: [[ShelfLayout.Slot]] = []
        var pending: [ShelfLayout.Slot] = []
        for slot in slots {
            if slot.span == .wide {
                if !pending.isEmpty { rows.append(pending); pending = [] }
                rows.append([slot])
            } else {
                pending.append(slot)
                if pending.count == 2 { rows.append(pending); pending = [] }
            }
        }
        if !pending.isEmpty { rows.append(pending) }
        return rows
    }

    private var grid: some View {
        VStack(spacing: 8) {
            ForEach(Array(Self.rows(visibleSlots).enumerated()), id: \.offset) { rowIndex, row in
                HStack(spacing: 8) {
                    ForEach(row) { slot in
                        ShelfWidgetCard(
                            slot: slot,
                            coordinator: coordinator,
                            editing: editing,
                            index: rowIndex,
                            onRemove: { remove(slot.widget) }
                        )
                        // Rows arrive one after another rather than all at once. 40 ms is enough
                        // to read as the grid assembling and short enough that the last card is
                        // there before anyone could have moved the pointer to it.
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.94).combined(with: .opacity)
                                .animation(appear.delay(Double(rowIndex) * 0.04)),
                            removal: .scale(scale: 0.94).combined(with: .opacity)
                                .animation(.easeOut(duration: 0.14))
                        ))
                    }
                }
            }
        }
        .animation(appear, value: visibleSlots.map(\.widget))
        .onLongPressGesture(minimumDuration: 0.45) { beginEditing() }
    }

    private var appear: Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.36, dampingFraction: 0.82)
    }

    private var empty: some View {
        VStack(spacing: 5) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text(L("No widgets yet"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Button("Choose widgets") { beginEditing() }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.accentColor)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 150)
    }

    /// Slides up from the bottom in edit mode, iOS-springboard style.
    private var pickerRail: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(layout.available()) { widget in
                        Button { add(widget.id) } label: {
                            VStack(spacing: 3) {
                                Image(systemName: widget.symbol)
                                    .font(.system(size: 17, weight: .medium))
                                    .frame(width: 40, height: 40)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(.white.opacity(0.1)))
                                Text(widget.title)
                                    .font(.system(size: 9))
                                    .lineLimit(1)
                                    .frame(width: 48)
                            }
                            .foregroundStyle(.white.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }
                    if layout.available().isEmpty {
                        Text("Everything is already on the grid.")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
                .padding(.horizontal, 2)
            }

            Button { cancel() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(.white.opacity(0.12)))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)

            Button { commit() } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .frame(height: 58)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - Editing

    private func beginEditing() {
        guard !editing else { return }
        draft = ShelfLayout.decode(settings.shelfHomeLayout)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { editing = true }
    }

    private func add(_ id: String) {
        var next = layout
        next.add(id)
        draft = next
    }

    private func remove(_ id: String) {
        var next = layout
        next.remove(id)
        draft = next
    }

    private func commit() {
        guard editing, let draft else { return }
        settings.shelfHomeLayout = draft.encoded()
        self.draft = nil
        withAnimation(.easeOut(duration: 0.18)) { editing = false }
    }

    private func cancel() {
        draft = nil
        withAnimation(.easeOut(duration: 0.18)) { editing = false }
    }
}

/// One card on the grid, and the springboard jiggle when the grid is being edited.
struct ShelfWidgetCard: View {
    let slot: ShelfLayout.Slot
    @ObservedObject var coordinator: IslandCoordinator
    let editing: Bool
    let index: Int
    let onRemove: () -> Void

    @State private var wobble = false

    var body: some View {
        ShelfWidgetContent(id: slot.widget, coordinator: coordinator)
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(white: 0.09)))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        editing ? Color.white.opacity(0.3) : Color.white.opacity(0.08),
                        style: StrokeStyle(lineWidth: 1, dash: editing ? [4, 3] : [])
                    )
            }
            .overlay(alignment: .topLeading) {
                if editing {
                    Button(action: onRemove) {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.white, .red)
                    }
                    .buttonStyle(.plain)
                    .offset(x: -5, y: -5)
                }
            }
            // Phase-offset per index, so the grid does not pulse in lockstep like a single object.
            .rotationEffect(.degrees(editing ? (wobble ? 1.2 : -1.2) : 0))
            .animation(
                editing
                    ? .easeInOut(duration: 0.12).repeatForever(autoreverses: true)
                        .delay(Double(index) * 0.03)
                    : .default,
                value: wobble
            )
            .onChange(of: editing) { _ in wobble = editing }
            .onAppear { wobble = editing }
    }
}

/// The catalog's rendering half. A switch rather than a protocol member, so droplet files stay free
/// of SwiftUI and the island's hot path stays free of `AnyView`.
struct ShelfWidgetContent: View {
    let id: String
    @ObservedObject var coordinator: IslandCoordinator

    var body: some View {
        switch id {
        case "nowPlaying":
            if let media = coordinator.media, media.hasTrack {
                NowPlayingPanel(coordinator: coordinator)
            } else {
                placeholder(L("Nothing playing"), "music.note")
            }
        case "calendar":
            VStack(spacing: 5) {
                if coordinator.events.isEmpty {
                    placeholder(L("Nothing scheduled"), "calendar")
                } else {
                    CalendarPanel(events: coordinator.events)
                }
                EventComposer()
            }
        case "battery":
            BatteryWidget(state: coordinator.battery)
        case "downloads":
            if let download = coordinator.download, download.count > 0 {
                DownloadsPanel(progress: download)
            } else {
                placeholder(L("No downloads"), "arrow.down.circle")
            }
        case "device":
            if let device = coordinator.device, device.hasDetailedBattery {
                DeviceCard(device: device)
            } else {
                placeholder(coordinator.device?.name ?? "No device", "airpodspro")
            }
        case "shelf":
            ShelfPanel(store: coordinator.shelf)
        case "timer":
            TimerWidget(droplet: DropletRegistry.timer)
        case "audioOutput":
            AudioOutputWidget(droplet: DropletRegistry.audioOutput)
        case "weather":
            WeatherWidget(droplet: DropletRegistry.weather)
        case "notes":
            NotesWidget(droplet: DropletRegistry.notes)
        case "quickActions":
            QuickActionsWidget(droplet: DropletRegistry.quickActions)
        case "emoji":
            EmojiWidget(droplet: DropletRegistry.emoji)
        case "reminders":
            RemindersWidget(droplet: DropletRegistry.reminders)
        case "notifications":
            NotificationsWidget(droplet: DropletRegistry.notifications)
        case "lyrics":
            LyricsWidget(droplet: DropletRegistry.lyrics, coordinator: coordinator)
        case "vpn":
            VPNWidget(droplet: DropletRegistry.vpn)
        case "agents":
            AgentsWidget(droplet: DropletRegistry.agents)
        case "transcribe":
            TranscribeWidget(droplet: DropletRegistry.transcribe)
        default:
            placeholder("Unknown widget", "questionmark")
        }
    }

    private func placeholder(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.35))
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Charge and time remaining, as a card rather than a pill.
struct BatteryWidget: View {
    let state: BatteryService.State?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Battery"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)
            if let state {
                HStack(spacing: 6) {
                    Image(systemName: state.isCharging ? "bolt.fill" : "battery.75")
                        .font(.system(size: 13))
                        .foregroundStyle(state.isCharging ? .green : .white.opacity(0.8))
                    Text("\(state.percent)%")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                // Setting Low Power Mode itself is `pmset`, which needs an admin password — so the
                // honest one-tap version is to open the pane that has the switch, rather than to
                // pop an authorisation dialog out of a notch.
                if !state.isCharging, state.percent <= 25 {
                    Button {
                        NSWorkspace.shared.open(URL(string:
                            "x-apple.systempreferences:com.apple.preference.battery")!)
                    } label: {
                        Text("Low Power Mode…")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("—")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
