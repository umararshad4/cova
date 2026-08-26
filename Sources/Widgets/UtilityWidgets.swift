import AppKit
import SwiftUI

/// One note, always where you left it.
struct NotesWidget: View {
    @ObservedObject var droplet: NotesDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Scratch pad"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)
            ZStack(alignment: .topLeading) {
                if droplet.text.isEmpty {
                    Text("Type here. It saves itself.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.35))
                        .padding(.top, 2)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $droplet.text)
                    .font(.system(size: 11))
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A row of things to launch.
struct QuickActionsWidget: View {
    @ObservedObject var droplet: QuickActionsDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("Quick actions"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            if droplet.actions.isEmpty {
                Text("Add apps or links in Settings › Quick actions.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(droplet.actions) { action in
                            Button { droplet.run(action) } label: {
                                VStack(spacing: 3) {
                                    Group {
                                        if let icon = action.icon {
                                            Image(nsImage: icon).resizable()
                                        } else {
                                            Image(systemName: action.symbol)
                                                .font(.system(size: 15))
                                                .frame(width: 30, height: 30)
                                        }
                                    }
                                    .frame(width: 30, height: 30)
                                    Text(action.title)
                                        .font(.system(size: 9))
                                        .lineLimit(1)
                                        .frame(width: 44)
                                }
                                .foregroundStyle(.white.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                            .help(action.raw)
                        }
                    }
                    .padding(.horizontal, 1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Recents first, then a category strip.
struct EmojiWidget: View {
    @ObservedObject var droplet: EmojiDroplet

    @State private var category = EmojiDroplet.categories.first?.id ?? ""

    private var shown: [String] {
        EmojiDroplet.categories.first { $0.id == category }?.emoji ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                ForEach(EmojiDroplet.categories) { item in
                    Button { category = item.id } label: {
                        Image(systemName: item.symbol)
                            .font(.system(size: 10))
                            .frame(width: 22, height: 18)
                            .background(Capsule().fill(.white.opacity(category == item.id ? 0.14 : 0)))
                            .foregroundStyle(.white.opacity(category == item.id ? 0.95 : 0.45))
                    }
                    .buttonStyle(.plain)
                    .help(item.id)
                }
                Spacer(minLength: 0)
                Button { droplet.openSystemPalette() } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10))
                        .frame(width: 22, height: 18)
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
                .help("Open the system emoji palette")
            }

            if !droplet.recents.isEmpty {
                strip(droplet.recents, label: "Recent")
            }
            strip(shown, label: nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func strip(_ emoji: [String], label: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let label {
                Text(label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(emoji, id: \.self) { item in
                        Button { droplet.pick(item) } label: {
                            Text(item).font(.system(size: 17))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 1)
            }
        }
    }
}

/// What is due, and a box to add one in plain English.
struct RemindersWidget: View {
    @ObservedObject var droplet: RemindersDroplet

    @State private var phrase = ""
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("Reminders"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            if droplet.items.isEmpty {
                Text(L("Nothing due."))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(droplet.items) { item in
                            row(item)
                        }
                    }
                }
            }

            HStack(spacing: 4) {
                TextField("Call Sam tomorrow at 3", text: $phrase)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundStyle(.white)
                    .onSubmit(add)
                Button(action: add) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .disabled(phrase.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Capsule().fill(.white.opacity(failed ? 0.02 : 0.08)))
            .overlay(Capsule().stroke(failed ? Color.orange.opacity(0.7) : .clear, lineWidth: 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ item: RemindersService.Item) -> some View {
        HStack(spacing: 5) {
            Button { droplet.complete(item.id) } label: {
                Image(systemName: "circle")
                    .font(.system(size: 10))
                    .foregroundStyle(item.isOverdue ? .orange : .white.opacity(0.5))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                if let due = item.due {
                    Text(due, style: .relative)
                        .font(.system(size: 9))
                        .foregroundStyle(item.isOverdue ? .orange : .white.opacity(0.45))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func add() {
        let trimmed = phrase.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if droplet.add(trimmed) {
            phrase = ""
            failed = false
        } else {
            failed = true
        }
    }
}

/// "Design review Thursday at 2" → an event on Thursday at 2.
///
/// The date is taken *out* of the title rather than repeated in it, which is the whole point:
/// an event called "Design review Thursday at 2" that is also on Thursday at 2 reads as a bug.
struct EventComposer: View {
    @State private var phrase = ""
    @State private var failed = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "plus")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
            TextField("Design review Thursday at 2", text: $phrase)
                .textFieldStyle(.plain)
                .font(.system(size: 10))
                .foregroundStyle(.white)
                .onSubmit(add)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(.white.opacity(0.08)))
        .overlay(Capsule().stroke(failed ? Color.orange.opacity(0.7) : .clear, lineWidth: 1))
        .help(failed ? "Could not find a date in that" : "Type an event in plain English")
    }

    private func add() {
        let trimmed = phrase.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if DropletRegistry.calendar.add(trimmed) {
            phrase = ""
            failed = false
        } else {
            failed = true
        }
    }
}

/// Recent notifications, and an honest banner when they cannot be read.
struct NotificationsWidget: View {
    @ObservedObject var droplet: NotificationsDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("Notifications"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            switch droplet.availability {
            case .needsAccessibility:
                banner("Needs Accessibility",
                       "macOS has no supported way to read notifications, so this reads "
                       + "Notification Center's own accessibility tree.") {
                    Button("Grant Accessibility…") { droplet.requestAccess() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            case .unsupported:
                banner("Not available on this macOS",
                       "Notification Center's layout changed, so there is nothing recognisable to "
                       + "read. This is expected to happen occasionally.") { EmptyView() }
            case .unknown:
                Text("Checking…")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            case .ready:
                if droplet.items.isEmpty {
                    Text(L("Nothing recent."))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(droplet.items) { item in
                                row(item)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { droplet.setWatching(true) }
        .onDisappear { droplet.setWatching(false) }
    }

    private func banner<Action: View>(
        _ title: String, _ detail: String, @ViewBuilder action: () -> Action
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
            action()
        }
    }

    private func row(_ item: NotificationsDroplet.Item) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: "app.badge")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                Text(item.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }
            Text(item.body)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.05)))
    }
}

/// The line playing now, with the next one dimmed underneath.
struct LyricsWidget: View {
    @ObservedObject var droplet: LyricsDroplet
    @ObservedObject var coordinator: IslandCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L("Lyrics"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            if droplet.lines.isEmpty {
                Text(coordinator.media?.hasTrack == true
                     ? "No timed lyrics for this track."
                     : "Nothing playing.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            } else {
                // Driven by the same clock as the scrubber, and paused when nothing is playing so
                // a stopped track does not keep a 60 Hz timeline alive.
                TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : 0.1,
                                        paused: coordinator.media?.isPlaying != true)) { _ in
                    let position = coordinator.media?.liveElapsed ?? 0
                    let shown = droplet.current(at: position)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(shown?.now.isEmpty == false ? shown!.now : "♪")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let next = shown?.next {
                            Text(next)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.42))
                                .lineLimit(1)
                        }
                    }
                    .animation(.easeOut(duration: 0.2), value: shown?.now)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// VPN state and how long the session has been up.
struct VPNWidget: View {
    @ObservedObject var droplet: VPNDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("VPN"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            HStack(spacing: 6) {
                Image(systemName: droplet.status.connected ? "lock.shield.fill" : "lock.open")
                    .font(.system(size: 13))
                    .foregroundStyle(droplet.status.connected ? .green : .white.opacity(0.4))
                VStack(alignment: .leading, spacing: 1) {
                    Text(droplet.status.connected ? "Connected" : "Not connected")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                    if droplet.status.connected {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(VPNDroplet.elapsed(droplet.status.since, now: context.date))
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(droplet.status.interface.map { "Tunnel on \($0)" } ?? "No tunnel carrying the default route")
    }
}

/// Which coding agents are working, and where.
struct AgentsWidget: View {
    @ObservedObject var droplet: AgentProgressDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Agents"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            if droplet.sessions.isEmpty {
                Text(L("Nothing running."))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            } else {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(droplet.sessions.prefix(3)) { session in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(session.isActive(now: context.date)
                                          ? Color.green : Color.white.opacity(0.25))
                                    .frame(width: 6, height: 6)
                                Text(session.agent)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                Text(session.project)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.5))
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Push to talk; the text lands on the clipboard.
struct TranscribeWidget: View {
    @ObservedObject var droplet: TranscribeDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("Dictation"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            switch droplet.phase {
            case .denied:
                Text("Speech recognition was declined. Settings › Privacy has the switch.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            case .unavailableOffline:
                Text("This language has no on-device model, and Tyland will not send your voice to "
                     + "a server instead.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            case .failed(let reason):
                Text(reason)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange.opacity(0.9))
                    .lineLimit(2)
            case .idle, .listening:
                Button { droplet.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: droplet.phase == .listening ? "stop.fill" : "mic.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(droplet.phase == .listening ? L("Stop") : L("Dictate"))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(droplet.phase == .listening
                                               ? Color.red.opacity(0.25) : .white.opacity(0.1)))
                    .foregroundStyle(droplet.phase == .listening ? .red : .white.opacity(0.85))
                }
                .buttonStyle(.plain)

                if !droplet.transcript.isEmpty {
                    Text(droplet.transcript)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
