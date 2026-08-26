import SwiftUI

/// What the settings sidebar can show.
///
/// Fixed rows are cases; every droplet is one `.droplet(id)`. The old Widgets tab was a hand-written
/// list of the same toggles, which is exactly the thing that drifts: a feature could ship without a
/// toggle, or keep a toggle after the feature was removed, and nothing would say so.
enum SettingsRoute: Hashable {
    case general
    case appearance
    case gestures
    case sounds
    case privacy
    case license
    case droplet(String)
}

/// One sidebar row for a droplet: its name, its master toggle, and why it is not running.
///
/// The toggle lives in the row rather than only inside the pane so switching a feature off stays a
/// single click, which is what the Widgets tab was good at.
struct DropletRow: View {
    @ObservedObject var settings: Settings
    @ObservedObject var license: License
    let droplet: any Droplet
    let blockedReason: String?

    var body: some View {
        HStack(spacing: 6) {
            Label(droplet.title, systemImage: droplet.symbol)
                .lineLimit(1)
            Spacer(minLength: 4)
            if droplet.isPro, !license.isPro {
                Text("PRO")
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.accentColor.opacity(0.18), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            } else if blockedReason != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
            Toggle("", isOn: enabledBinding)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    /// `Pref.path` is a key path rather than a name, so this works for every droplet without the
    /// settings window knowing which preference any of them owns.
    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settings[keyPath: droplet.enabled.path] },
            set: { settings[keyPath: droplet.enabled.path] = $0 }
        )
    }
}

/// The header every droplet pane gets: what it does, and — when the toggle is on but nothing is
/// happening — why. "The switch is green and nothing works" is the worst answer an app can give.
struct DropletPaneHeader: View {
    let droplet: any Droplet
    let blockedReason: String?
    let permissionStatus: (Permission) -> Permission.Status
    let openPermission: (Permission) -> Void

    var body: some View {
        Section {
            Text(droplet.summary)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let blockedReason {
                Label(blockedReason, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            ForEach(droplet.requiredPermissions) { permission in
                LabeledContent(permission.title) {
                    HStack(spacing: 8) {
                        Text(statusLabel(permissionStatus(permission)))
                            .foregroundStyle(statusColor(permissionStatus(permission)))
                        Button("Open") { openPermission(permission) }
                            .buttonStyle(.link)
                    }
                }
            }
        }
    }

    private func statusLabel(_ status: Permission.Status) -> String {
        switch status {
        case .granted: return "Allowed"
        case .denied: return "Denied"
        case .notDetermined: return "Not asked"
        case .unknown: return "Asked on first use"
        }
    }

    private func statusColor(_ status: Permission.Status) -> Color {
        switch status {
        case .granted: return .green
        case .denied: return .orange
        default: return .secondary
        }
    }
}
