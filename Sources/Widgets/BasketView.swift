import SwiftUI

/// The floating basket's face.
struct BasketView: View {
    /// A tiny observable rather than a rebuilt root view: the panel mutates this from AppKit
    /// callbacks that fire several times a second while a drag hovers.
    @MainActor
    final class State: ObservableObject {
        @Published var isTargeted = false
        @Published var caught = false
    }

    @ObservedObject var state: State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(.black.opacity(0.78))
            Circle()
                .strokeBorder(
                    state.isTargeted ? Color.accentColor : Color.white.opacity(0.2),
                    lineWidth: state.isTargeted ? 2 : 1
                )
            VStack(spacing: 5) {
                Image(systemName: state.caught ? "checkmark" : "tray.and.arrow.down.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(state.isTargeted || state.caught
                                     ? Color.accentColor : .white.opacity(0.75))
                Text(state.caught ? "Caught" : "Drop here")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(6)
        .scaleEffect(scale)
        .animation(appearAnimation, value: state.isTargeted)
        .animation(appearAnimation, value: state.caught)
    }

    private var scale: CGFloat {
        if state.caught { return 0.92 }
        return state.isTargeted ? 1.04 : 1
    }

    private var appearAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.3, dampingFraction: 0.7)
    }
}
