import SwiftUI

/// Switches which face the open island is showing.
///
/// Two capsule groups with a gap, echoing Droppy's detached bar. It renders inside the island
/// rather than in its own window: a third always-present panel is another thing that can get stuck
/// over the menu bar, and this app already has exactly one of those to worry about.
struct SectionBar: View {
    @ObservedObject var coordinator: IslandCoordinator
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        let isSelected = coordinator.expandedPane == pane
        return Button {
            withAnimation(motion) { coordinator.expandedPane = pane }
        } label: {
            Image(systemName: pane.symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 24, height: 18)
                .background {
                    // One pill, moved between buttons, rather than one per button fading in and
                    // out — the difference between the selection sliding and it blinking.
                    if isSelected {
                        Capsule()
                            .fill(.white.opacity(0.16))
                            .matchedGeometryEffect(id: "sectionPill", in: selection)
                    }
                }
                .foregroundStyle(.white.opacity(isSelected ? 0.95 : 0.5))
                .scaleEffect(isSelected ? 1 : 0.94)
        }
        .buttonStyle(.plain)
        .help(pane.title)
    }

    private var motion: Animation {
        reduceMotion
            ? .easeOut(duration: 0.12)
            : .spring(response: 0.34, dampingFraction: 0.78)
    }
}
