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
