import Foundation

/// Pure slouch-detection logic. Not thread safe: used only on the motion queue.
///
/// Pipeline per sample:
/// 1. Samples taken while the head rotates fast (bumps, sharp turns, quick looks)
///    are ignored, plus a short hold-off after each spike.
/// 2. Forward tilt relative to the calibrated pitch is low-pass filtered.
/// 3. A slouch is confirmed only after the filtered tilt stays above the
///    threshold continuously for the full delay. It clears with hysteresis.
/// 4. Alerts repeat while slouching, at most once per cooldown.
final class PostureDetector {
    enum Event {
        case becameSlouching
        case becameUpright
        case alert
    }

    var config: DetectorConfig

    private(set) var baselinePitch: Double?
    private(set) var isSlouching = false
    private(set) var tiltDegrees: Double = 0

    private var filtered: Double?
    private var lastTime: TimeInterval?
    private var spikeUntil: TimeInterval = 0
    private var aboveSince: TimeInterval?
    private var lastAlert: TimeInterval = -.greatestFiniteMagnitude

    // Tuning
    private let filterTimeConstant: TimeInterval = 0.8
    private let spikeRate: Double = 1.5          // rad/s
    private let spikeHoldOff: TimeInterval = 0.4
    private let hysteresisDegrees: Double = 3

    init(config: DetectorConfig) {
        self.config = config
    }

    var isCalibrated: Bool { baselinePitch != nil }

    func calibrate(pitch: Double) {
        baselinePitch = pitch
        reset()
    }

    /// Clears the filter and timers but keeps the baseline.
    func reset() {
        filtered = nil
        lastTime = nil
        aboveSince = nil
        spikeUntil = 0
        isSlouching = false
        tiltDegrees = 0
    }

    /// Resets the alert cooldown, e.g. at the start of a session.
    func resetCooldown() {
        lastAlert = -.greatestFiniteMagnitude
    }

    func rawTilt(pitch: Double) -> Double? {
        guard let base = baselinePitch else { return nil }
        // CoreMotion pitch decreases when the head tilts forward.
        let degrees = (base - pitch) * 180 / .pi
        return config.invertTilt ? -degrees : degrees
    }

    func process(time: TimeInterval, pitch: Double, rotationRate: Double, alertsAllowed: Bool) -> [Event] {
        guard let raw = rawTilt(pitch: pitch) else { return [] }

        let dt: TimeInterval
        if let last = lastTime { dt = min(max(time - last, 0), 0.5) } else { dt = 0 }
        lastTime = time

        if rotationRate > spikeRate {
            spikeUntil = time + spikeHoldOff
        }
        if time < spikeUntil {
            // Ignore this sample entirely; continuing slouch timers are kept.
            return []
        }

        if let f = filtered {
            let alpha = dt / (filterTimeConstant + dt)
            filtered = f + (raw - f) * alpha
        } else {
            filtered = raw
        }
        let tilt = filtered ?? raw
        tiltDegrees = tilt

        var events: [Event] = []

        if tilt >= config.thresholdDegrees {
            if aboveSince == nil { aboveSince = time }
            if !isSlouching, let since = aboveSince, time - since >= config.delay {
                isSlouching = true
                events.append(.becameSlouching)
            }
        } else if tilt < config.thresholdDegrees - hysteresisDegrees {
            aboveSince = nil
            if isSlouching {
                isSlouching = false
                events.append(.becameUpright)
            }
        }

        if isSlouching && alertsAllowed && time - lastAlert >= config.cooldown {
            lastAlert = time
            events.append(.alert)
        }
        return events
    }
}
