import SwiftData
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var controller: SessionController
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \SessionRecord.start, order: .reverse) private var records: [SessionRecord]
    let isVisible: Bool
    var openProgress: () -> Void = {}

    /// Top of the control panel and the full screen height, in global points.
    @State private var panelTop: CGFloat = 0
    @State private var screenHeight: CGFloat = 0

    private var openFraction: CGFloat {
        guard screenHeight > 0, panelTop > 0 else { return 0.62 }
        return min(max(panelTop / screenHeight, 0.3), 0.95)
    }

    var body: some View {
        ZStack {
            // Full screen: the head sits in the middle of the open area above
            // the controls; the chest continues behind the blurred panel.
            // In the background the 3D view and model are released (the view's
            // render buffers alone are large) and rebuilt on return.
            Group {
                if scenePhase != .background {
                    HeadSceneView(pose: controller.pose, isActive: isVisible, openFraction: openFraction)
                } else {
                    Color(uiColor: HeadRig.background)
                }
            }
                .ignoresSafeArea()
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { screenHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { _, h in screenHeight = h }
                    }
                    .ignoresSafeArea()
                }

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
                .background {
                    GeometryReader { proxy in
                        let top = proxy.frame(in: .global).minY
                        Color.clear
                            .onAppear { panelTop = top }
                            .onChange(of: top) { _, t in panelTop = t }
                    }
                }
            }
        }
        .background(Color(uiColor: HeadRig.background).ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                HeadRig.shared.unloadModel()
            } else {
                HeadRig.shared.loadModel()
            }
        }
        .alert(
            "AirPods connected",
            isPresented: Binding(
                get: { controller.offerStart && isVisible },
                set: { if !$0 { controller.offerStart = false } }),
            actions: {
                Button("Start session") { controller.start() }
                Button("Not now", role: .cancel) {}
            },
            message: { Text("Start tracking your posture?") })
    }

    private var statusAndControls: some View {
        VStack(spacing: 14) {
            StatusPill()
            TodaySummary(stats: Stats.today(records), action: openProgress)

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

/// "Today ◯ 86% · 8 slouches ›": small, and a shortcut to the Progress tab.
/// The ring fills with today's upright share.
private struct TodaySummary: View {
    let stats: DayStat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("Today")
                    .foregroundStyle(.secondary)
                if let percent = stats.uprightPercent {
                    ProgressRing(fraction: Double(percent) / 100)
                        .frame(width: 13, height: 13)
                    Text("\(percent)%")
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                    Text("·").foregroundStyle(.tertiary)
                    Text(stats.slouchCount == 1 ? "1 slouch" : "\(stats.slouchCount) slouches")
                        .foregroundStyle(.secondary)
                } else {
                    Text("· no sessions yet")
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .font(.footnote)
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens Progress")
    }

    private var accessibilityText: String {
        guard let percent = stats.uprightPercent else { return "Today, no sessions yet" }
        return "Today, \(percent) percent upright, \(stats.slouchCount) slouches"
    }
}

private struct ProgressRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: 2.2)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(PostureState.upright.color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.easeOut(duration: 0.4), value: fraction)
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
