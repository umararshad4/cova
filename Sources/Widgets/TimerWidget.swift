import SwiftUI

/// The timer card: a scrubbable ruler to pick a duration, and the countdown once it is running.
struct TimerWidget: View {
    @ObservedObject var droplet: TimerDroplet

    /// Droppy's tick ruler, and it is the right control: a duration is a value on a line, and a
    /// stepper for "37 minutes" is eleven clicks.
    private static let step: TimeInterval = 60
    private static let visibleTicks = 25

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if droplet.engine.phase == .idle {
                ruler
            } else {
                running
            }
            controls
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Idle

    private var ruler: some View {
        VStack(alignment: .leading, spacing: 2) {
            Canvas { context, size in
                let centre = size.width / 2
                let spacing = size.width / CGFloat(Self.visibleTicks)
                let base = droplet.pendingDuration / Self.step
                for offset in -(Self.visibleTicks / 2)...(Self.visibleTicks / 2) {
                    let value = Int(base.rounded()) + offset
                    guard value >= 0 else { continue }
                    let x = centre + CGFloat(offset) * spacing
                    let major = value % 5 == 0
                    let height: CGFloat = major ? 13 : 7
                    let rect = CGRect(x: x - 0.75, y: size.height - height, width: 1.5, height: height)
                    context.fill(Path(rect), with: .color(.orange.opacity(major ? 0.95 : 0.45)))
                    if major {
                        // `Text.foregroundStyle` inside a Canvas is macOS 14; resolving the text
                        // and tinting the resolved symbol works on the 13.0 floor.
                        var label = context.resolve(
                            Text("\(value)")
                                .font(.system(size: 8, weight: .medium).monospacedDigit())
                        )
                        label.shading = .color(.orange.opacity(0.8))
                        context.draw(label, at: CGPoint(x: x, y: 5))
                    }
                }
            }
            .frame(height: 26)
            .overlay(alignment: .bottom) {
                Image(systemName: "triangle.fill")
                    .font(.system(size: 6))
                    .foregroundStyle(.orange)
                    .offset(y: 3)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let delta = -value.translation.width / 12
                        let minutes = (droplet.pendingDuration / Self.step) + delta * 0.5
                        droplet.pendingDuration = max(Self.step, (minutes.rounded()) * Self.step)
                    }
            )

            Text(durationLabel)
                .font(.system(size: 19, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.orange)
        }
    }

    private var durationLabel: String {
        let minutes = Int(droplet.pendingDuration / 60)
        return minutes >= 60
            ? String(format: "%d:%02d:00", minutes / 60, minutes % 60)
            : String(format: "%d:00", minutes)
    }

    // MARK: - Running

    private var running: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(droplet.engine.phase.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.orange.opacity(0.8))
                .textCase(.uppercase)
                .kerning(0.6)
            Text(droplet.engine.display)
                .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.orange)
            ProgressView(value: droplet.engine.fraction)
                .tint(.orange)
        }
    }

    // MARK: - Controls

    private var controls: some View {
        HStack(spacing: 6) {
            if droplet.engine.phase == .idle {
                pill(L("Start"), "play.fill") { droplet.startCountdown(droplet.pendingDuration) }
                pill(L("Pomodoro"), "brain.head.profile") { droplet.startPomodoro() }
            } else {
                pill(droplet.engine.phase == .paused ? L("Resume") : L("Pause"),
                     droplet.engine.phase == .paused ? "play.fill" : "pause.fill") {
                    droplet.togglePause()
                }
                pill(L("Reset"), "arrow.counterclockwise") { droplet.reset() }
            }
        }
    }

    private func pill(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(.orange.opacity(0.18)))
            .foregroundStyle(.orange)
        }
        .buttonStyle(.plain)
    }
}

/// The output picker: every connected output device, with the current one marked.
struct AudioOutputWidget: View {
    @ObservedObject var droplet: AudioOutputDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Output"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            if droplet.devices.isEmpty {
                Text("No output devices")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(droplet.devices) { device in
                            row(device)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ device: AudioOutputService.Device) -> some View {
        let selected = device.id == droplet.current
        return Button {
            droplet.select(device)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: device.symbol)
                    .font(.system(size: 11))
                    .frame(width: 16)
                Text(device.name)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(selected ? 0.09 : 0)))
            .foregroundStyle(.white.opacity(selected ? 0.95 : 0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Current conditions and today's range.
struct WeatherWidget: View {
    @ObservedObject var droplet: WeatherDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Weather"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
                .kerning(0.6)

            if let conditions = droplet.conditions {
                HStack(spacing: 8) {
                    Image(systemName: conditions.symbol)
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(temperature(conditions.temperature))
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(conditions.summary)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                }
                if let high = conditions.high, let low = conditions.low {
                    Text("H \(temperature(high))  L \(temperature(low))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.5))
                }
            } else {
                Text("Waiting for location…")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func temperature(_ value: Double) -> String {
        "\(Int(value.rounded()))°\(droplet.fahrenheit ? "F" : "C")"
    }
}
