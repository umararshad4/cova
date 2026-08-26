import SwiftUI

/// The first thing a new user sees.
///
/// Before this existed, launching Tyland fired up to five system alerts demanding Calendar, camera,
/// Bluetooth and audio access from an app with no window, no Dock icon and a blank icon. That reads
/// as spyware, and it is almost certainly the single largest reason someone would ask for their
/// money back.
///
/// Two steps, because asking in the right order is most of the fix: choose what you want, *then* be
/// asked only for what those choices actually need. The README claimed this behaviour long before
/// the code did — the old screen listed every `Permission` case unconditionally. Deriving the list
/// from the droplet registry is what makes the claim true.
///
/// Nothing here requests anything on its own. Each capability is explained, and asked for only when
/// the user presses its button — or never, because Skip is a first-class option and the app works
/// without any of them.
struct OnboardingView: View {
    @ObservedObject var settings = Settings.shared
    /// Set by the window controller when the user is done.
    var onFinish: () -> Void

    private enum Step { case features, permissions }

    @State private var step: Step = .features
    @State private var statuses: [Permission: Permission.Status] = [:]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                switch step {
                case .features: featureList
                case .permissions: permissionList
                }
            }
            Divider()
            footer
        }
        .frame(width: 520, height: 560)
        .onAppear(perform: refresh)
    }

    private var header: some View {
        VStack(spacing: 12) {
            NotchPreview()
                .frame(width: 240, height: 52)
            Text("Tyland")
                .font(.title2.weight(.semibold))
            Text(step == .features
                 ? "A Dynamic Island for your notch — or for any Mac without one."
                 : "Only what the features you chose actually need.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 26)
        .padding(.bottom, 20)
        .padding(.horizontal, 22)
    }

    // MARK: - Step 1: what to show

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pick what you want in the island. You can change any of it later in Settings.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(DropletRegistry.ids, id: \.self) { id in
                if let droplet = DropletRegistry.droplet(id) {
                    featureRow(droplet)
                }
            }
        }
        .padding(22)
    }

    private func featureRow(_ droplet: any Droplet) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: droplet.symbol)
                .frame(width: 20)
                .foregroundStyle(.secondary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(droplet.title).font(.callout.weight(.medium))
                Text(droplet.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { settings[keyPath: droplet.enabled.path] },
                set: { settings[keyPath: droplet.enabled.path] = $0 }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Step 2: permissions, derived

    /// Only what an enabled, licensed, un-flagged droplet actually needs. Asking for Calendar
    /// access on behalf of a widget the user just switched off is the thing that reads as spyware.
    private var requested: [Permission] {
        Permission.allCases.filter { permission in
            DropletRegistry.consumers(of: permission).contains { DropletContext.inspector.wants($0) }
        }
    }

    @ViewBuilder
    private var permissionList: some View {
        VStack(alignment: .leading, spacing: 14) {
            if requested.isEmpty {
                Text("Nothing you have chosen needs any permission at all. Tyland is ready to go.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Tyland works with none of these. Turn on what you want — you can change any "
                     + "of it later in Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(requested) { permission in
                    row(permission)
                }
            }
        }
        .padding(22)
    }

    private func row(_ permission: Permission) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(permission.title).font(.callout.weight(.medium))
                    statusBadge(statuses[permission] ?? .unknown)
                }
                Text(permission.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Needed by: \(neededBy(permission))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 8)
            action(for: permission)
        }
        .padding(.vertical, 6)
    }

    /// Derived from what the user just chose, not from a second hand-maintained list.
    private func neededBy(_ permission: Permission) -> String {
        DropletRegistry.consumers(of: permission)
            .filter { DropletContext.inspector.wants($0) }
            .map(\.title)
            .joined(separator: ", ")
    }

    @ViewBuilder
    private func action(for permission: Permission) -> some View {
        switch statuses[permission] ?? .unknown {
        case .notDetermined:
            Button("Allow") {
                permission.request { _ in refresh() }
            }
        case .granted:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .denied:
            Button("Open Settings") { permission.openSettingsPane() }
                .buttonStyle(.link)
        case .unknown:
            // No pre-flight API exists for these; macOS asks the first time the feature runs.
            Text("On first use").font(.caption).foregroundStyle(.tertiary)
        }
    }

    private func statusBadge(_ status: Permission.Status) -> some View {
        Group {
            switch status {
            case .granted: Text("Allowed").foregroundStyle(.green)
            case .denied: Text("Denied").foregroundStyle(.orange)
            case .notDetermined: Text("Not asked").foregroundStyle(.secondary)
            case .unknown: EmptyView()
            }
        }
        .font(.caption2.weight(.medium))
    }

    private var footer: some View {
        HStack {
            Toggle("Launch at login", isOn: $settings.launchAtLogin)
            Spacer()
            if step == .permissions {
                Button("Back") { step = .features }
            }
            Button(step == .features ? "Continue" : "Start using Tyland") {
                if step == .features {
                    refresh()
                    step = .permissions
                } else {
                    onFinish()
                }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(18)
    }

    private func refresh() {
        var next: [Permission: Permission.Status] = [:]
        for permission in Permission.allCases { next[permission] = permission.status }
        statuses = next
    }
}

/// A static drawing of the island, so the first screen shows the thing being described.
private struct NotchPreview: View {
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 10)
                .fill(LinearGradient(
                    colors: [Color(white: 0.30), Color(white: 0.12)],
                    startPoint: .top, endPoint: .bottom
                ))
            NotchShape(topRadius: 8, bottomRadius: 12)
                .fill(.black)
                .frame(width: 128, height: 26)
                .overlay(alignment: .trailing) {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 7, height: 7)
                        .padding(.trailing, 16)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
