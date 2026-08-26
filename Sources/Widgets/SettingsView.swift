import SwiftUI

/// The settings window.
///
/// Four fixed panes, one row per droplet, then Privacy and License. The droplet rows are generated
/// from `DropletRegistry`, so a new feature appears here by being registered rather than by
/// somebody remembering to add a toggle — which is how the old Widgets tab ended up as a list that
/// had to be kept in step with the services by hand.
struct SettingsView: View {
    @ObservedObject var settings = Settings.shared
    @ObservedObject var license = License.shared
    let geometry: NotchGeometry

    @State private var route: SettingsRoute? = .general
    @State private var licenseKey = ""
    @State private var licenseError: String?
    @State private var activating = false

    private var gate: DropletContext { .inspector }

    var body: some View {
        NavigationSplitView {
            List(selection: $route) {
                Label("General", systemImage: "gearshape").tag(SettingsRoute.general)
                Label("Appearance", systemImage: "rectangle.topthird.inset.filled")
                    .tag(SettingsRoute.appearance)
                Label("Gestures", systemImage: "hand.draw").tag(SettingsRoute.gestures)
                Label("Sounds", systemImage: "speaker.wave.2").tag(SettingsRoute.sounds)

                Section("Droplets") {
                    ForEach(DropletRegistry.ids, id: \.self) { id in
                        if let droplet = DropletRegistry.droplet(id) {
                            DropletRow(settings: settings, license: license, droplet: droplet,
                                       blockedReason: gate.blockedReason(droplet))
                                .tag(SettingsRoute.droplet(id))
                        }
                    }
                }

                Section {
                    Label("Privacy", systemImage: "hand.raised").tag(SettingsRoute.privacy)
                    Label("License", systemImage: "key").tag(SettingsRoute.license)
                }
            }
            .navigationSplitViewColumnWidth(min: 208, ideal: 228, max: 280)
        } detail: {
            detail
        }
        .frame(width: 760, height: 520)
    }

    @ViewBuilder
    private var detail: some View {
        switch route ?? .general {
        case .general: general
        case .appearance: appearance
        case .gestures: gestures
        case .sounds: sounds
        case .privacy: privacy
        case .license: licensePane
        case .droplet(let id): dropletDetail(id)
        }
    }

    @ViewBuilder
    private func dropletDetail(_ id: String) -> some View {
        if let droplet = DropletRegistry.droplet(id) {
            Form {
                DropletPaneHeader(
                    droplet: droplet,
                    blockedReason: gate.blockedReason(droplet),
                    permissionStatus: { $0.status },
                    openPermission: { $0.openSettingsPane() }
                )
                DropletPane.body(for: id, settings: settings)
            }
            .formStyle(.grouped)
            .navigationTitle(droplet.title)
        }
    }

    // MARK: - License

    private var licensePane: some View {
        Form {
            Section {
                LabeledContent("Status") { Text(statusText).foregroundStyle(.secondary) }
                if License.bypassGate {
                    Text("This build has the paywall switched off — every feature is unlocked "
                         + "regardless of licence state.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Licence key") {
                TextField("TYLAND-…", text: $licenseKey, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.system(.caption, design: .monospaced))
                if let licenseError {
                    Text(licenseError).font(.caption).foregroundStyle(.red)
                }
                HStack {
                    Button(activating ? "Activating…" : "Activate") {
                        activating = true
                        Task {
                            licenseError = await license.activate(licenseKey)
                            if licenseError == nil { licenseKey = "" }
                            activating = false
                        }
                    }
                    .disabled(activating
                              || licenseKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if case .licensed = license.tier {
                        Button("Remove from this Mac") {
                            license.deactivate()
                            licenseError = nil
                        }
                    }
                }
            }

            // Derived from the registry rather than restated, so a feature moving in or out of Pro
            // cannot leave this list describing a product that no longer exists.
            Section("What Pro adds") {
                proRow("Every display", "External monitors, all-displays mode — and therefore any "
                       + "Mac with no built-in display.")
                ForEach(DropletRegistry.ids, id: \.self) { id in
                    if let droplet = DropletRegistry.droplet(id), droplet.isPro {
                        proRow(droplet.title, droplet.summary)
                    }
                }
                proRow("Extra download folders", "Beyond ~/Downloads.")
            }

            Section {
                Text(freeSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("License")
    }

    private var freeSummary: String {
        let free = DropletRegistry.all.filter { !$0.isPro }.map(\.title)
        return "Free forever, with no time limit: \(free.joined(separator: ", ")), every HUD, "
            + "gestures and sounds."
    }

    private var statusText: String {
        switch license.tier {
        case .trial(let days):
            return "Trial — \(days) day\(days == 1 ? "" : "s") left"
        case .licensed(let email, let seats):
            return email.isEmpty ? "Licensed" : "Licensed to \(email) (\(seats) devices)"
        case .expired:
            return "Licence needs refreshing — connect to the internet"
        case .free:
            return "Free"
        }
    }

    private func proRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: license.isPro ? "checkmark.circle.fill" : "lock.fill")
                .font(.callout.weight(.medium))
                .foregroundStyle(license.isPro ? Color.accentColor : .secondary)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    // MARK: - General

    private var general: some View {
        Form {
            Section {
                Toggle("Expand on hover", isOn: $settings.expandOnHover)
                if settings.expandOnHover {
                    LabeledContent("Hover delay") {
                        HStack {
                            Slider(value: $settings.hoverDuration, in: 0...1, step: 0.05)
                            Text(settings.hoverDuration == 0
                                 ? "Instant"
                                 : String(format: "%.2fs", settings.hoverDuration))
                                .monospacedDigit()
                                .frame(width: 62, alignment: .trailing)
                        }
                    }
                }
                Toggle("Launch at login", isOn: $settings.launchAtLogin)
            }

            Section {
                Toggle("Hide while in full screen", isOn: $settings.hideWhileInFullscreen)
                Toggle("Hide from screen capture", isOn: $settings.hideFromScreenCapture)
                Toggle("Hide menu bar icon", isOn: $settings.hideMenuBarIcon)
                if settings.hideMenuBarIcon {
                    Text("With the icon hidden, re-open Settings from Terminal:\n"
                         + App.defaultsCommand("hideMenuBarIcon", "-bool NO"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            Section {
                Picker("Open onto", selection: $settings.islandDefaultPane) {
                    ForEach(IslandCoordinator.Pane.allCases, id: \.rawValue) { pane in
                        Text(pane.title).tag(pane.rawValue)
                    }
                }
                Text(settings.islandDefaultPane == "auto"
                     ? "Shows whatever is live — the fastest thing to read on a hover."
                     : "Always opens on the same face. Switch faces with the bar at the bottom of "
                       + "the island.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Show on", selection: $settings.showOnDisplay) {
                    Text("Built-in display").tag("builtInDisplay")
                    Text("Active display").tag("activeDisplay")
                    Text("All displays").tag("allDisplays")
                }
                Text(displayHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Language") {
                    Text(Localization.displayName(Localization.active))
                        .foregroundStyle(.secondary)
                }
                Text("Tyland follows your system language. Available here: "
                     + Localization.available.map(Localization.displayName).joined(separator: ", ")
                     + ". Anything not yet translated falls back to English rather than to a blank, "
                     + "so a language file can grow one line at a time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Version") {
                    Text("\(App.version) (\(App.build))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("General")
    }

    private var displayHint: String {
        switch settings.showOnDisplay {
        case "activeDisplay":
            return "The island follows the display your pointer is on."
        case "allDisplays":
            return "An island on every screen, each sized to that screen. "
                + "This is the only way to use Tyland on a Mac with no built-in display."
        default:
            return "The island stays on the built-in display, notch or not."
        }
    }

    // MARK: - Appearance

    private var appearance: some View {
        Form {
            Section {
                Toggle("Particle effects", isOn: $settings.showParticles)
                Toggle("Tint with accent colour", isOn: $settings.useAccentColorOnGestures)
            }

            Section("How long HUDs stay") {
                secondsRow("Volume and brightness", $settings.hudDismissDelay, 0.5...5, 0.1)
                secondsRow("Charging", $settings.powerDismissDelay, 1...10, 0.5)
                secondsRow("Devices", $settings.deviceDismissDelay, 1...10, 0.5)
            }

            Section {
                LabeledContent("Detected") {
                    Text(geometry.isPhysical ? "Physical notch" : "Synthetic (no notch on this Mac)")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Size") {
                    Text("\(Int(geometry.collapsedSize.width)) × \(Int(geometry.collapsedSize.height)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            // Real notches vary by model and scaling; synthetic ones are a guess. Both need a knob.
            Section("Calibration") {
                VStack(alignment: .leading) {
                    Text("Width \(settings.notchAdjustedWidth >= 0 ? "+" : "")\(Int(settings.notchAdjustedWidth)) pt")
                    Slider(value: $settings.notchAdjustedWidth, in: -60...60, step: 1)
                }
                VStack(alignment: .leading) {
                    Text("Height \(settings.notchAdjustedHeight >= 0 ? "+" : "")\(Int(settings.notchAdjustedHeight)) pt")
                    Slider(value: $settings.notchAdjustedHeight, in: -12...16, step: 1)
                }
                Button("Reset calibration") {
                    settings.notchAdjustedWidth = 0
                    settings.notchAdjustedHeight = 0
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Appearance")
    }

    // MARK: - Gestures

    private var gestures: some View {
        Form {
            Section {
                Toggle("Natural swipe direction", isOn: $settings.naturalMovement)
            } footer: {
                Text("Two fingers on the island: swipe down to open, up to close, "
                     + "left and right to change track.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Sensitivity") {
                LabeledContent("Swipe distance") {
                    HStack {
                        Slider(value: $settings.gestureThreshold, in: 6...48, step: 1)
                        Text("\(Int(settings.gestureThreshold)) pt")
                            .monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                }
                LabeledContent("Cooldown") {
                    HStack {
                        Slider(value: $settings.gestureCooldown, in: 0.1...1.5, step: 0.05)
                        Text(String(format: "%.2fs", settings.gestureCooldown))
                            .monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Gestures")
    }

    private func secondsRow(
        _ title: String, _ value: Binding<Double>,
        _ range: ClosedRange<Double>, _ step: Double
    ) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range, step: step)
                Text(String(format: "%.1fs", value.wrappedValue))
                    .monospacedDigit()
                    .frame(width: 54, alignment: .trailing)
            }
        }
    }

    // MARK: - Sounds

    private var sounds: some View {
        Form {
            Section {
                Toggle("Sound effects", isOn: $settings.soundsEnabled)
                Picker("Style", selection: $settings.soundTheme) {
                    Text("Synthesised").tag(SoundTheme.synth.rawValue)
                    Text("macOS system sounds").tag(SoundTheme.system.rawValue)
                    Text("Silent").tag(SoundTheme.off.rawValue)
                }
                .disabled(!settings.soundsEnabled)

                LabeledContent("Volume") {
                    Slider(value: $settings.soundVolume, in: 0...1)
                        .disabled(!settings.soundsEnabled)
                }
            }
            Section {
                Text("Synthesised cues are generated at runtime — no audio files are bundled.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sounds")
    }

    // MARK: - Privacy

    private var privacy: some View {
        Form {
            // macOS never re-prompts once someone has said no, so a denied permission is invisible
            // and permanent unless the app says so and points at the pane that fixes it.
            Section("Permissions") {
                ForEach(Permission.allCases) { permission in
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent(permission.title) {
                            HStack(spacing: 8) {
                                Text(permissionLabel(permission.status))
                                    .foregroundStyle(permissionColor(permission.status))
                                Button("Open") { permission.openSettingsPane() }
                                    .buttonStyle(.link)
                            }
                        }
                        Text(neededBy(permission))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 1)
                }
                Text("Tyland never asks for Accessibility or Input Monitoring. Its gestures are "
                     + "delivered by its own window, so they need no permission at all.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("What Tyland can see") {
                // Filtered to what is actually switched on, so this reads as a description of this
                // Mac rather than a brochure.
                ForEach(Permission.allCases) { permission in
                    if DropletRegistry.consumers(of: permission).contains(where: { gate.wants($0) }) {
                        capability(permission.title, permission.reason)
                    }
                }
                if !Permission.allCases.contains(where: { permission in
                    DropletRegistry.consumers(of: permission).contains { gate.wants($0) }
                }) {
                    Text("Nothing you have switched on needs any permission at all.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Diagnostics") {
                // Global *mouse* monitors need no permission; keyboard ones do. That is an Apple
                // behaviour, not a guarantee, and the shelf depends on it — so if it ever stops
                // being true, say so here rather than letting the basket quietly never appear.
                LabeledContent("Pointer events") {
                    Text(DropletRegistry.shelf.receivingMouseEvents ? "Receiving" : "None yet")
                        .foregroundStyle(DropletRegistry.shelf.receivingMouseEvents
                                         ? .green : .secondary)
                }
                let broken = Diagnostics.brokenSymbols
                LabeledContent("System hooks") {
                    Text(broken.isEmpty ? "All working" : "\(broken.count) unavailable")
                        .foregroundStyle(broken.isEmpty ? .green : .orange)
                }
                if !broken.isEmpty {
                    Text("macOS has moved or removed: \(broken.joined(separator: ", ")). "
                         + "The features that used them are switched off rather than misbehaving. "
                         + "An update usually restores them.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Contact support…") { Diagnostics.composeSupportEmail() }
                Text("Opens an email with your version, macOS build and which system hooks are "
                     + "working. Nothing is sent automatically, and nothing is collected in the "
                     + "background.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Privacy")
    }

    /// Derived, not restated. `Permission.neededBy` was a second list that had to be kept in step
    /// with the features it described, and silently wasn't.
    private func neededBy(_ permission: Permission) -> String {
        let wanted = DropletRegistry.consumers(of: permission).filter { gate.wants($0) }
        guard !wanted.isEmpty else { return "Not needed by anything you have switched on." }
        return "Needed by " + wanted.map(\.title).joined(separator: ", ") + "."
    }

    // MARK: - Pieces

    private func permissionLabel(_ status: Permission.Status) -> String {
        switch status {
        case .granted: return "Allowed"
        case .denied: return "Denied"
        case .notDetermined: return "Not asked"
        case .unknown: return "Asked on first use"
        }
    }

    private func permissionColor(_ status: Permission.Status) -> Color {
        switch status {
        case .granted: return .green
        case .denied: return .orange
        default: return .secondary
        }
    }

    private func capability(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.weight(.medium))
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
