import SwiftUI

/// What the drop zone draws while a drag is in flight.
///
/// Deliberately quiet: it fades in over 0.14s with no scale and no motion, because it appears while
/// the user is already carrying something and must not pull their eye off it.
struct ShelfDropOverlay: View {
    var isTargeted: Bool

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.black.opacity(isTargeted ? 0.82 : 0.62))

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isTargeted ? Color.accentColor.opacity(0.9) : Color.white.opacity(0.18),
                        style: StrokeStyle(lineWidth: isTargeted ? 1.6 : 1, dash: [5, 4])
                    )

                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(isTargeted ? Color.accentColor : .white.opacity(0.7))
                    Text("Drop to shelf")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(isTargeted ? 0.95 : 0.6))
                }
            }
            .frame(width: 260, height: 92)
            .animation(.easeOut(duration: 0.14), value: isTargeted)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 34)
    }
}
