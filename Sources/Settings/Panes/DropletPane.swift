import SwiftUI

/// The settings a droplet owns beyond its on/off switch.
///
/// Deliberately *not* a member of the `Droplet` protocol. Keeping views out of `*Droplet.swift`
/// files is what lets `scripts/check-settings.sh` keep telling the truth: a pane living beside the
/// logic would make every preference it displays look "read" to the audit even when nothing
/// consumes it, which is the failure this whole guard exists to catch.
///
/// A droplet with nothing to configure has no case here and shows only its header.
enum DropletPane {
    @MainActor @ViewBuilder
    static func body(for id: String, settings: Settings) -> some View {
        switch id {
        case "media": MediaPane(settings: settings)
        case "battery": BatteryPane(settings: settings)
        case "bluetooth": BluetoothPane(settings: settings)
        case "calendar": CalendarPane(settings: settings)
        case "routes": RoutePane(settings: settings)
        case "downloads": DownloadsPane(settings: settings)
        case "shelf": ShelfSettingsPane(settings: settings)
        case "clipboard": ClipboardSettingsPane(settings: settings)
        case "timer": TimerSettingsPane(settings: settings)
        case "weather": WeatherSettingsPane(settings: settings)
        case "quickActions": QuickActionsSettingsPane(settings: settings)
        case "windows": WindowsSettingsPane(settings: settings)
        case "menuBar": MenuBarSettingsPane(settings: settings)
        case "lyrics": LyricsSettingsPane()
        case "lockScreen": LockScreenPane(settings: settings)
        default: EmptyView()
        }
    }
}

private struct MediaPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            Picker("Source", selection: $settings.musicApp) {
                Text("System (any player)").tag("system")
                Text("Apple Music").tag("music")
                Text("Spotify").tag("spotify")
            }
        } footer: {
            Text("System reads whatever is playing through the media helper. The other two drive "
                 + "that app directly, which works without the helper but has no artwork.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct BatteryPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            StepperRow(title: "Warn below", value: $settings.lowBatteryThreshold,
                       range: 5...50, step: 5, suffix: "%")
        }
    }
}

private struct BluetoothPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            Toggle("Warn when a device connects low", isOn: $settings.warnOnLowConnectBattery)
            if settings.warnOnLowConnectBattery {
                StepperRow(title: "Device warns below", value: $settings.deviceLowBatteryThreshold,
                           range: 5...50, step: 5, suffix: "%")
            }
        }
    }
}

private struct CalendarPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            StepperRow(title: "Look ahead", value: $settings.calendarLookaheadHours,
                       range: 1...72, step: 1, suffix: "h")
            StepperRow(title: "Show at most", value: $settings.calendarEventLimit,
                       range: 1...10, step: 1, suffix: " events")
        }
    }
}

private struct RoutePane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            Picker("Travel by", selection: $settings.routeTransportType) {
                Text("Driving").tag("automobile")
                Text("Walking").tag("walking")
                Text("Transit").tag("transit")
            }
            StepperRow(title: "Add buffer", value: $settings.routeBufferMinutes,
                       range: 0...60, step: 5, suffix: " min")
            StepperRow(title: "Urgent below", value: $settings.routeUrgentMinutes,
                       range: 1...60, step: 1, suffix: " min")
        } footer: {
            Text("Not live turn-by-turn — macOS exposes no way to read Maps' route state. This is "
                 + "MapKit travel time to the next event that has an address.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct DownloadsPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section("Watched folders") {
            LabeledContent("Downloads") {
                Text("Always watched").foregroundStyle(.secondary)
            }
            ForEach(settings.downloadFolders, id: \.self) { path in
                HStack {
                    Text(URL(fileURLWithPath: path).lastPathComponent)
                    Spacer()
                    Button("Remove") { settings.downloadFolders.removeAll { $0 == path } }
                        .buttonStyle(.link)
                }
                .help(path)
            }
            Button("Add folder…") { addFolder() }
        }

        Section {
            Toggle("Read download sizes from browsers", isOn: $settings.readBrowserDownloadTotals)
        } footer: {
            Text("Chrome, Edge, Brave, Vivaldi and Opera record a download's total size in their "
                 + "history database. Reading it is the only way to show an exact progress bar for "
                 + "those browsers. Tyland reads three columns — file path, total bytes and start "
                 + "time — and never URLs or browsing history. Turn this off and downloads show an "
                 + "indeterminate ring instead.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The app is not sandboxed, so a plain path is enough — no security-scoped bookmark needed.
    /// macOS still gates the folder through TCC on first read, which is the honest behaviour.
    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Watch"
        panel.message = "Choose a folder to watch for downloads."
        guard panel.runModal() == .OK else { return }
        var folders = settings.downloadFolders
        for url in panel.urls where !folders.contains(url.path) {
            folders.append(url.path)
        }
        settings.downloadFolders = folders
    }
}

private struct ShelfSettingsPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            StepperRow(title: "Keep at most", value: $settings.shelfMaxItems,
                       range: 5...200, step: 5, suffix: " items")
            Toggle("Show a tray glyph beside the notch", isOn: $settings.shelfBadgeEnabled)
            Toggle("Remove an item after dragging it out", isOn: $settings.shelfRemoveOnDragOut)
        } footer: {
            Text("Pinned items are never removed, by the cap or by Clear.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section("Drop target") {
            LabeledContent("Reaches down") {
                HStack {
                    Slider(value: $settings.shelfDropZoneHeight, in: 60...260, step: 10)
                    Text("\(Int(settings.shelfDropZoneHeight)) pt")
                        .monospacedDigit()
                        .frame(width: 54, alignment: .trailing)
                }
            }
            LabeledContent("Confirmation stays") {
                HStack {
                    Slider(value: $settings.shelfConfirmDelay, in: 0.5...6, step: 0.5)
                    Text(String(format: "%.1fs", settings.shelfConfirmDelay))
                        .monospacedDigit()
                        .frame(width: 54, alignment: .trailing)
                }
            }
        }

        Section {
            LabeledContent("Shake sensitivity") {
                HStack {
                    Text("Deliberate").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $settings.basketShakeSensitivity, in: 0...1, step: 0.05)
                    Text("Twitchy").font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Floating basket")
        } footer: {
            Text("Shake the pointer while dragging and a basket appears under the cursor. It only "
                 + "arms for drags carrying files, text or images — dragging a window or "
                 + "rubber-band selecting can never trigger it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ClipboardSettingsPane: View {
    @ObservedObject var settings: Settings
    @State private var newCollection = ""

    var body: some View {
        Section {
            StepperRow(title: "Keep at most", value: $settings.clipboardMaxItems,
                       range: 10...1000, step: 10, suffix: " entries")
            StepperRow(title: "Disk limit", value: $settings.clipboardMaxMegabytes,
                       range: 10...2000, step: 10, suffix: " MB")
            StepperRow(title: "Forget after", value: $settings.clipboardRetentionDays,
                       range: 0...365, step: 1, suffix: settings.clipboardRetentionDays == 0
                           ? " days (never)" : " days")
            Toggle("Flash a pill on every copy", isOn: $settings.clipboardHUDOnCopy)
        } footer: {
            Text("Pinned entries are never removed, by either cap or by Clear.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section {
            Toggle("Read text out of copied images", isOn: $settings.ocrEnabled)
        } header: {
            Text("Text recognition")
        } footer: {
            Text("Uses Apple's Vision framework, entirely on this Mac. Nothing is uploaded, and "
                 + "recognised text is searchable alongside everything else. Skipped for very "
                 + "large images and in Low Power Mode.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section {
            Toggle("Paste directly when I pick an entry", isOn: $settings.clipboardPasteDirectly)
            if settings.clipboardPasteDirectly, !Paster.canPasteDirectly {
                Label("Needs Accessibility. Without it, picking an entry copies it instead.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button("Grant Accessibility…") { Paster.requestAccessibility() }
            }
        } header: {
            Text("Pasting")
        } footer: {
            Text("Off by default, and the default is genuinely fine: the island never takes focus "
                 + "from your app, so ⌘V lands where you expect. Pressing ⌘V for you means "
                 + "synthesising a key event, which is the one thing in Tyland that needs "
                 + "Accessibility.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section("Collections") {
            ForEach(settings.clipboardCollections, id: \.self) { name in
                HStack {
                    Circle()
                        .fill(ClipboardCollection.color(for: name))
                        .frame(width: 8, height: 8)
                    Text(name)
                    Spacer()
                    Button("Remove") {
                        settings.clipboardCollections.removeAll { $0 == name }
                    }
                    .buttonStyle(.link)
                }
            }
            HStack {
                TextField("New collection", text: $newCollection)
                Button("Add") {
                    let name = newCollection.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty, !settings.clipboardCollections.contains(name) else { return }
                    settings.clipboardCollections.append(name)
                    newCollection = ""
                }
                .disabled(newCollection.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }

        Section("Never record") {
            ForEach(settings.clipboardExcludedApps, id: \.self) { bundleID in
                HStack {
                    Text(bundleID).font(.system(.caption, design: .monospaced))
                    Spacer()
                    Button("Remove") {
                        settings.clipboardExcludedApps.removeAll { $0 == bundleID }
                    }
                    .buttonStyle(.link)
                }
            }
            Button("Add app…") { addExcludedApp() }
            Text("Password managers are skipped already — they mark their own clipboard as "
                 + "concealed and Tyland honours that. This is for anything else.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func addExcludedApp() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Exclude"
        panel.message = "Choose an app whose copies should never be recorded."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  !settings.clipboardExcludedApps.contains(id) else { continue }
            settings.clipboardExcludedApps.append(id)
        }
    }
}

private struct TimerSettingsPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            StepperRow(title: "Focus", value: $settings.pomodoroWorkMinutes,
                       range: 5...90, step: 5, suffix: " min")
            StepperRow(title: "Short break", value: $settings.pomodoroShortBreakMinutes,
                       range: 1...30, step: 1, suffix: " min")
            StepperRow(title: "Long break", value: $settings.pomodoroLongBreakMinutes,
                       range: 5...60, step: 5, suffix: " min")
            StepperRow(title: "Long break after", value: $settings.pomodoroCycle,
                       range: 2...8, step: 1, suffix: " sessions")
        } header: {
            Text("Pomodoro")
        } footer: {
            Text("The countdown timer takes its duration from the ruler on the widget itself.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct WeatherSettingsPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            Picker("Units", selection: $settings.weatherFahrenheit) {
                Text("Celsius").tag(false)
                Text("Fahrenheit").tag(true)
            }
        } footer: {
            Text("Conditions come from Open-Meteo, which needs no account and no API key. This is "
                 + "the only feature in Tyland that sends anything off this Mac, which is why it "
                 + "is off until you turn it on — and your coordinates are rounded to one decimal "
                 + "place (about 11 km) first, so what leaves is a city rather than an address.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct QuickActionsSettingsPane: View {
    @ObservedObject var settings: Settings
    @State private var link = ""

    var body: some View {
        Section("Actions") {
            ForEach(settings.quickActions, id: \.self) { raw in
                HStack {
                    Text(QuickActionsDroplet.Action(raw: raw).title)
                    Spacer()
                    Button("Remove") { settings.quickActions.removeAll { $0 == raw } }
                        .buttonStyle(.link)
                }
                .help(raw)
            }
            HStack {
                Button("Add app or file…") { addFile() }
                Spacer()
            }
            HStack {
                TextField("https://… or shortcuts://…", text: $link)
                Button("Add") {
                    let trimmed = link.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty, !settings.quickActions.contains(trimmed) else { return }
                    settings.quickActions.append(trimmed)
                    link = ""
                }
                .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose an app, file or folder to put on the quick actions row."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !settings.quickActions.contains(url.path) {
            settings.quickActions.append(url.path)
        }
    }
}

private struct WindowsSettingsPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            StepperRow(title: "Gap around a snapped window", value: $settings.windowSnapGap,
                       range: 0...40, step: 2, suffix: " pt")
            if !WindowManager.isAvailable {
                Label("Accessibility is not granted, so snapping does nothing.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button("Grant Accessibility…") { WindowManager.requestAccess() }
            }
        } footer: {
            Text("This is the only feature that needs Accessibility. Note that the grant is keyed "
                 + "to the app's code signature, so an unsigned build has to be re-granted every "
                 + "time it is rebuilt.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct MenuBarSettingsPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            StepperRow(title: "Tuck away again after", value: $settings.menuBarAutoHideSeconds,
                       range: 0...120, step: 5,
                       suffix: settings.menuBarAutoHideSeconds == 0 ? "s (never)" : "s")
            Button(DropletRegistry.menuBar.hidden ? "Show items" : "Hide items") {
                DropletRegistry.menuBar.toggle()
            }
        } footer: {
            Text("macOS gives no app a way to hide another app's menu bar item. What works — and "
                 + "what every menu bar manager does — is to add a second item of our own and let "
                 + "it grow: the bar lays out right to left, so a wide item pushes everything to "
                 + "its left off the screen.\n\nSo this hides the items to the *left* of Tyland's. "
                 + "⌘-drag items in the menu bar to choose which those are. It needs no "
                 + "Accessibility and no private API, which is why it does not break when macOS "
                 + "updates — but it cannot hide anything to the right of Tyland's, or the system "
                 + "items.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct LyricsSettingsPane: View {
    var body: some View {
        Section {
            EmptyView()
        } footer: {
            Text("Apple exposes no lyrics API — not for Music, not through the media helper — so "
                 + "there is no local route to this at all. Lyrics come from LRCLIB, which is "
                 + "community-contributed and needs no account. What leaves this Mac is the track "
                 + "title, the artist, the album and the duration; that is not nothing, which is "
                 + "why this is off until you turn it on. Unsynced lyrics are ignored — a wall of "
                 + "text in a notch is no use.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct LockScreenPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            if settings.lockScreenEnabled {
                LabeledContent("Position") {
                    HStack {
                        Slider(value: $settings.lockScreenPosition, in: 0.5...0.9, step: 0.01)
                        Text(String(format: "%.2f", settings.lockScreenPosition))
                            .monospacedDigit()
                            .frame(width: 46, alignment: .trailing)
                    }
                }
            }
        } footer: {
            Text("Experimental. This uses undocumented window APIs and may break in any macOS "
                 + "update. If the lock screen ever misbehaves, recover from Terminal:\n"
                 + App.defaultsCommand("lockScreenEnabled", "-bool NO") + " && pkill -x Tyland")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

/// A stepper that reads as a labelled value rather than a bare number.
struct StepperRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let suffix: String

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            LabeledContent(title) {
                Text("\(value)\(suffix)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}
