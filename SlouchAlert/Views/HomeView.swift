import SwiftData
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var controller: SessionController
    @Query(sort: \SessionRecord.start, order: .reverse) private var records: [SessionRecord]
    let isVisible: Bool

    var body: some View {
        ZStack {
            // Full screen: the bust's head and shoulders sit in the open area,
            // the chest continues behind the blurred control panel.
            HeadSceneView(pose: controller.pose, isActive: isVisible)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if controller.isRunning && controller.calibrationPhase == nil {
                        Button {
                            controller.calibrate()
                        } label: {
                            Image(systemName: "scope")
                                .font(.system(size: 17, weight: .medium))
                                .frame(width: 40, height: 40)
                                .glassSurface(in: Circle(), interactive: true)
                        }
                        .foregroundStyle(.white)
                        .accessibilityLabel("Recalibrate")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                Spacer(minLength: 0)

                Group {
                    if let phase = controller.calibrationPhase {
                        CalibrationPanel(phase: phase) { controller.cancelCalibration() }
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                            .padding(.bottom, 20)
                    } else {
                        statusAndControls
                    }
                }
                .background(alignment: .top) { PanelBlur() }
            }
        }
        .background(Color(uiColor: HeadRig.background).ignoresSafeArea())
    }

    private var statusAndControls: some View {
        VStack(spacing: 14) {
            StatusPill()
            Text(todayLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            if !controller.isRunning {
                Text("Tap Start, then sit tall and hold still for 3 seconds. That posture becomes your baseline.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            controls
                .padding(.horizontal, 20)
                .padding(.top, 6)
        }
        .padding(.top, 12)
        .padding(.bottom, 20)
    }

    private var todayLine: String {
        let today = Stats.today(records)
        guard let percent = today.uprightPercent else { return "Today: no sessions yet" }
        let slouches = today.slouchCount == 1 ? "1 slouch" : "\(today.slouchCount) slouches"
        return "Today: \(percent)% upright · \(slouches)"
    }

    @ViewBuilder
    private var controls: some View {
        HStack(spacing: 12) {
            if controller.isRunning {
                if let ends = controller.breakEnds {
                    Button {
                        controller.endBreak()
                    } label: {
                        HStack(spacing: 6) {
                            Text("End break")
                            Text(timerInterval: Date()...max(Date(), ends), countsDown: true)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .wideButtonLabel()
                    }
                    .buttonStyle(GlassWideButtonStyle())
                } else {
                    Menu {
                        ForEach([5, 10, 15], id: \.self) { minutes in
                            Button("\(minutes) minutes") { controller.takeBreak(minutes: minutes) }
                        }
                    } label: {
                        Label("Take a break", systemImage: "cup.and.saucer")
                            .wideButtonLabel()
                            .foregroundStyle(.white)
                            .glassSurface(in: Capsule(), interactive: true)
                    }
                }

                Button {
                    controller.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 56, height: 56)
                        .glassSurface(in: Circle(), interactive: true)
                        .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.38))
                }
                .accessibilityLabel("Stop session")
            } else {
                Button {
                    controller.start()
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .wideButtonLabel()
                }
                .buttonStyle(WideButtonStyle(fill: Color(white: 0.92), foreground: .black))

                Button {
                    controller.calibrate()
                } label: {
                    Image(systemName: "scope")
                        .font(.system(size: 20, weight: .medium))
                        .frame(width: 56, height: 56)
                        .glassSurface(in: Circle(), interactive: true)
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("Calibrate")
            }
        }
    }
}

/// Blur behind the controls: fades in over the chest, then stays solid down
/// to the bottom edge (behind the tab bar too).
private struct PanelBlur: View {
    private let fade: CGFloat = 70

    var body: some View {
        Rectangle()
            .fill(.regularMaterial)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: fade)
                    Color.black
                }
            }
            .padding(.top, -fade)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
    }
}

private extension View {
    func wideButtonLabel() -> some View {
        self
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .contentShape(Capsule())
    }
}

/// Secondary wide button: glass on iOS 26, dark fill before.
struct GlassWideButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .glassSurface(in: Capsule(), interactive: true)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Primary wide button (Start): solid light fill on every iOS version.
struct WideButtonStyle: ButtonStyle {
    let fill: Color
    let foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .background(fill.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
    }
}
