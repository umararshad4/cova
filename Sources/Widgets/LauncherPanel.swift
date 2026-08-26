import AppKit
import SwiftUI

/// Search-and-open, as a pane.
struct LauncherPanel: View {
    @ObservedObject var droplet: LauncherDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                TextField("Open…", text: $droplet.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .onSubmit {
                        if let first = droplet.results.first { droplet.launch(first) }
                    }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(0.09)))

            if droplet.results.isEmpty {
                Text(droplet.apps.isEmpty ? "Looking for apps…" : "Nothing matches")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 20)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5),
                              spacing: 8) {
                        ForEach(droplet.results.prefix(30)) { app in
                            Button { droplet.launch(app) } label: {
                                VStack(spacing: 3) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                        .resizable()
                                        .frame(width: 30, height: 30)
                                    Text(app.name)
                                        .font(.system(size: 9))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                .frame(maxWidth: .infinity)
                                .foregroundStyle(.white.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                            .help(app.name)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The snapping grid, and an honest banner when Accessibility is not granted.
struct WindowsPanel: View {
    @ObservedObject var droplet: WindowSnapDroplet

    private static let rows: [[WindowManager.Position]] = [
        [.left, .right, .top, .bottom, .maximize],
        [.topLeft, .topRight, .bottomLeft, .bottomRight, .centre],
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Move the front window")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            if droplet.available {
                ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 6) {
                        ForEach(row) { position in
                            Button { droplet.snap(position) } label: {
                                Image(systemName: position.symbol)
                                    .font(.system(size: 15))
                                    .frame(width: 54, height: 34)
                                    .background(RoundedRectangle(cornerRadius: 8)
                                        .fill(.white.opacity(0.08)))
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                            .help(position.title)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Needs Accessibility")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Moving another app's window is the one thing macOS will not let Tyland "
                         + "do without it. Nothing else here uses it.")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Grant Accessibility…") { droplet.requestAccess() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
