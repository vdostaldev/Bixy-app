import SwiftUI

struct StatusPill: View {
    @EnvironmentObject private var controller: SessionController

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            Text(text)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(white: 0.14), in: Capsule())
        .animation(.easeInOut(duration: 0.2), value: text)
    }

    private var displayState: PostureState? {
        guard controller.isRunning else { return nil }
        return controller.connected ? controller.state : .disconnected
    }

    private var text: String {
        guard let state = displayState else {
            return controller.connected ? "Ready · not tracking" : "Put in your AirPods"
        }
        switch state {
        case .upright: return "Tracking · sitting tall"
        case .slouching: return "Slouching"
        case .onBreak: return "On break"
        case .disconnected: return "AirPods disconnected"
        }
    }

    private var dotColor: Color {
        guard let state = displayState else { return Color(white: 0.5) }
        return state.color
    }
}
