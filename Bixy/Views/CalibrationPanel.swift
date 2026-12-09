import SwiftUI

/// Shown on Home while the guided calibration runs: what to do, a ring that
/// fills during the 3 s hold, and Cancel.
struct CalibrationPanel: View {
    let phase: CalibrationPhase
    let onCancel: () -> Void

    private let holdSeconds = 3.0

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(Color(white: 0.2), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(PostureState.upright.color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: progress)
                center
            }
            .frame(width: 64, height: 64)

            VStack(spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .multilineTextAlignment(.center)
            .animation(.easeInOut(duration: 0.2), value: title)

            Button(action: onCancel) {
                Text("Cancel")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .contentShape(Capsule())
            }
            .buttonStyle(GlassWideButtonStyle())
            .padding(.top, 6)
        }
        .accessibilityElement(children: .contain)
    }

    private var progress: Double {
        if case .holding(let fraction) = phase { return fraction }
        return 0
    }

    @ViewBuilder
    private var center: some View {
        switch phase {
        case .waitingForAirPods:
            Image(systemName: "airpodspro")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.secondary)
        case .holdStill:
            Image(systemName: "figure.stand")
                .font(.system(size: 24, weight: .medium))
        case .holding:
            Text("\(secondsLeft)")
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
                .animation(.default, value: secondsLeft)
        }
    }

    private var secondsLeft: Int {
        max(1, Int((holdSeconds * (1 - progress)).rounded(.up)))
    }

    private var title: String {
        switch phase {
        case .waitingForAirPods: return "Put in your AirPods"
        case .holdStill, .holding: return "Sit tall, look straight ahead"
        }
    }

    private var subtitle: String {
        switch phase {
        case .waitingForAirPods: return "Waiting for head tracking"
        case .holdStill: return "Hold still to set your upright posture"
        case .holding: return "Hold it there"
        }
    }
}
