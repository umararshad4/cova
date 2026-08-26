import SwiftUI

/// Switches which face the open island is showing.
///
/// Two capsule groups with a gap, echoing Droppy's detached bar. It renders inside the island
/// rather than in its own window: a third always-present panel is another thing that can get stuck
/// over the menu bar, and this app already has exactly one of those to worry about.
struct SectionBar: View {
    @ObservedObject var coordinator: IslandCoordinator

    /// Grouped the way the panes group conceptually: content on the left, tools on the right.
    private static let groups: [[IslandCoordinator.Pane]] = [
        [.auto, .home, .tray, .apps],
        [.clipboard, .windows],
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(Self.groups.enumerated()), id: \.offset) { _, group in
                HStack(spacing: 2) {
                    ForEach(group, id: \.self) { pane in
                        button(pane)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
                .background(Capsule().fill(.white.opacity(0.07)))
            }
        }
    }

    private func button(_ pane: IslandCoordinator.Pane) -> some View {
        let selected = coordinator.expandedPane == pane
        return Button {
            coordinator.expandedPane = pane
        } label: {
            Image(systemName: pane.symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 24, height: 18)
                .background(Capsule().fill(.white.opacity(selected ? 0.14 : 0)))
                .foregroundStyle(.white.opacity(selected ? 0.95 : 0.5))
        }
        .buttonStyle(.plain)
        .help(pane.title)
    }
}
