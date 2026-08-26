import AppKit
import SwiftUI

/// The full island.
///
/// It used to render Now Playing and nothing else: with no music, an expanded island showed an
/// empty box with dead transport buttons, while the calendar events and download progress it had
/// already fetched went unused. Now it picks the most useful thing it has.
struct ExpandedView: View {
    @ObservedObject var coordinator: IslandCoordinator

    private enum Content {
        case nowPlaying
        case agenda
        case downloads
        case empty
        case home
        case tray
        case clipboard
        case apps
        case windows
    }

    /// An explicitly chosen pane wins outright; `.auto` keeps the historic behaviour of showing
    /// the most useful thing the island already has.
    private var content: Content {
        switch coordinator.expandedPane {
        case .home: return .home
        case .tray: return .tray
        case .clipboard: return .clipboard
        case .apps: return .apps
        case .windows: return .windows
        case .auto: break
        }
        if let media = coordinator.media, media.hasTrack { return .nowPlaying }
        if let download = coordinator.download, download.count > 0 { return .downloads }
        if !coordinator.events.isEmpty { return .agenda }
        return .empty
    }

    var body: some View {
        VStack(spacing: 0) {
            // Clear the notch itself before any content starts.
            Color.clear.frame(height: coordinator.geometry.collapsedSize.height)

            Group {
                switch content {
                case .nowPlaying:
                    NowPlayingPanel(coordinator: coordinator)
                case .agenda:
                    CalendarPanel(events: coordinator.events)
                case .downloads:
                    DownloadsPanel(progress: coordinator.download)
                case .empty:
                    EmptyPanel()
                case .home:
                    HomePanel(coordinator: coordinator)
                case .tray:
                    ShelfPanel(store: coordinator.shelf)
                case .clipboard:
                    ClipboardPanel(store: coordinator.clipboard)
                case .apps:
                    LauncherPanel(droplet: DropletRegistry.launcher)
                case .windows:
                    WindowsPanel(droplet: DropletRegistry.windows)
                }
            }
            // Keyed on the pane so SwiftUI treats a switch as a replacement rather than trying to
            // diff two structurally unrelated trees — which is what made it snap.
            .id(coordinator.expandedPane)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .offset(y: 6)),
                removal: .opacity
            ))
            .animation(.easeOut(duration: 0.18), value: coordinator.expandedPane)
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer(minLength: 0)

            SectionBar(coordinator: coordinator)
                .padding(.bottom, 7)
        }
        .background {
            ZStack {
                if let media = coordinator.media, media.hasTrack {
                    RadialGradient(
                        colors: [media.accent.opacity(0.36), .clear],
                        center: UnitPoint(x: 0.12, y: 0.48),
                        startRadius: 0,
                        endRadius: 230
                    )
                    .animation(.easeInOut(duration: 0.4), value: media.artworkData)
                }

                LinearGradient(
                    colors: [.white.opacity(0.055), .clear],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.58)
                )
            }
        }
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [.clear, .white.opacity(0.18), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 0.5)
            .padding(.horizontal, 38)
            .offset(y: coordinator.geometry.collapsedSize.height)
        }
    }
}

/// Shown while downloads are in flight and nothing is playing.
struct DownloadsPanel: View {
    let progress: DownloadProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(progress?.count == 1 ? "Downloading" : "Downloading \(progress?.count ?? 0) files")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            if let fraction = progress?.fraction {
                ProgressView(value: fraction)
                    .tint(.white)
                Text("\(Int(fraction * 100))%")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(.white)
                Text(byteCount)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var byteCount: String {
        ByteCountFormatter.string(
            fromByteCount: progress?.receivedBytes ?? 0, countStyle: .file
        ) + " so far"
    }
}

/// Nothing to show. Says so, and says what the island can do — the gestures are otherwise
/// undiscoverable.
struct EmptyPanel: View {
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: "sparkles")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text(L("Nothing playing"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Text("Two fingers on the notch: swipe down to open, up to close,\nleft and right to change track.")
                .font(.system(size: 10))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}
