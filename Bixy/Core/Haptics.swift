import CoreHaptics
import UIKit

/// Custom Core Haptics patterns for the app's key moments. Falls back to the
/// standard UIKit feedback generators on devices without Core Haptics.
/// iOS only plays haptics while the app is in the foreground, so these are
/// extras on top of the sound and the notification, never the only signal.
final class Haptics {
    static let shared = Haptics()

    private var engine: CHHapticEngine?
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private init() {
        guard supported else { return }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = true
            engine.resetHandler = { [weak engine] in try? engine?.start() }
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    // MARK: Moments

    /// One light tick per second of the calibration hold.
    func calibrationTick() {
        play([transient(at: 0, intensity: 0.45, sharpness: 0.55)],
             fallback: { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6) })
    }

    /// Baseline saved: a short rising swell that resolves into a firm tap.
    func calibrationDone() {
        play([
            continuous(at: 0, duration: 0.18, intensity: 0.25, sharpness: 0.2, rampTo: 0.6),
            transient(at: 0.2, intensity: 0.9, sharpness: 0.65),
            transient(at: 0.32, intensity: 0.5, sharpness: 0.9),
        ], fallback: { UINotificationFeedbackGenerator().notificationOccurred(.success) })
    }

    /// Session started: two taps going up.
    func sessionStart() {
        play([
            transient(at: 0, intensity: 0.55, sharpness: 0.35),
            transient(at: 0.11, intensity: 0.85, sharpness: 0.6),
        ], fallback: { UIImpactFeedbackGenerator(style: .medium).impactOccurred() })
    }

    /// Session stopped: two taps going down.
    func sessionStop() {
        play([
            transient(at: 0, intensity: 0.8, sharpness: 0.55),
            transient(at: 0.12, intensity: 0.45, sharpness: 0.3),
        ], fallback: { UIImpactFeedbackGenerator(style: .soft).impactOccurred() })
    }

    /// Slouch alert while the app is open: a soft heartbeat.
    func slouchAlert() {
        play([
            transient(at: 0, intensity: 0.7, sharpness: 0.3),
            transient(at: 0.14, intensity: 0.45, sharpness: 0.25),
            transient(at: 0.55, intensity: 0.7, sharpness: 0.3),
            transient(at: 0.69, intensity: 0.45, sharpness: 0.25),
        ], fallback: { UINotificationFeedbackGenerator().notificationOccurred(.warning) })
    }

    /// Back upright after a slouch: one gentle confirm.
    func backUpright() {
        play([transient(at: 0, intensity: 0.4, sharpness: 0.5)],
             fallback: { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.5) })
    }

    /// Break started: one slow, soft thud.
    func breakStart() {
        play([continuous(at: 0, duration: 0.22, intensity: 0.5, sharpness: 0.1, rampTo: 0)],
             fallback: { UIImpactFeedbackGenerator(style: .soft).impactOccurred() })
    }

    /// Break over: two light taps.
    func breakEnd() {
        play([
            transient(at: 0, intensity: 0.5, sharpness: 0.5),
            transient(at: 0.1, intensity: 0.5, sharpness: 0.5),
        ], fallback: { UIImpactFeedbackGenerator(style: .light).impactOccurred() })
    }

    // MARK: Building blocks

    private func transient(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time)
    }

    /// A continuous buzz; `rampTo` sets the intensity it fades to by the end.
    private func continuous(at time: TimeInterval, duration: TimeInterval, intensity: Float,
                            sharpness: Float, rampTo: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: max(intensity, rampTo)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                CHHapticEventParameter(parameterID: .attackTime, value: rampTo > intensity ? Float(duration) : 0.01),
                CHHapticEventParameter(parameterID: .releaseTime, value: rampTo < intensity ? Float(duration) : 0.05),
            ],
            relativeTime: time,
            duration: duration)
    }

    private func play(_ events: [CHHapticEvent], fallback: () -> Void) {
        guard UIApplication.shared.applicationState == .active,
              UserDefaults.standard.bool(forKey: SettingsKey.hapticsEnabled) else { return }
        guard let engine else { fallback(); return }
        do {
            try engine.start()
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            fallback()
        }
    }
}
