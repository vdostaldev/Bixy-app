import CoreMotion
import Foundation
import simd

/// Owns CMHeadphoneMotionManager and all per-sample work.
/// Everything below runs on one serial background queue; results reach the
/// main thread only when something changes (state, counters, throttled tilt).
final class MotionEngine: NSObject, CMHeadphoneMotionManagerDelegate {
    enum Mode {
        case idle      // no motion updates
        case preview   // updates for the 3D head only
        case session   // updates + slouch detection
    }

    struct Snapshot: Equatable {
        var state: PostureState = .upright
        var connected = false
        var calibrated = false
        var slouchCount = 0
        var uprightSeconds: Double = 0
        var slouchSeconds: Double = 0
        var breakEnds: Date?

        /// Fields that matter for the Live Activity and the status pill.
        func sameStructure(as other: Snapshot) -> Bool {
            state == other.state && connected == other.connected && calibrated == other.calibrated
                && slouchCount == other.slouchCount && breakEnds == other.breakEnds
        }
    }

    /// Progress of a guided calibration (see beginCalibration()).
    enum CalibrationProgress: Equatable {
        case waitingForData     // no head-tracking samples yet
        case waitingForStill    // samples arrive but the head is moving
        case holding(Double)    // still; fraction of the hold done (0...1)
        case done
        case failed
    }

    // Callbacks, always invoked on the main thread.
    var onCalibration: ((CalibrationProgress) -> Void)?
    var onSnapshot: ((Snapshot) -> Void)?
    var onAlert: (() -> Void)?
    var onAutoStop: (() -> Void)?
    var onTilt: ((Double?) -> Void)?

    let pose = HeadPoseStore()

    private let queue = DispatchQueue(label: "slouchalert.motion", qos: .userInitiated)
    private let operationQueue = OperationQueue()
    private let manager = CMHeadphoneMotionManager()

    // State below is only touched on `queue`.
    private var mode: Mode = .idle
    private var updatesRunning = false
    private lazy var detector = PostureDetector(config: .current)
    private var baseQuat: simd_quatd?
    private var lastSampleTime: TimeInterval = 0
    /// Wall-clock (system uptime) time the last sample arrived. Connection state
    /// is derived from this, not from the delegate alone: the delegate can report
    /// a disconnect and reconnect whenever the stream restarts.
    private var lastReceive: TimeInterval = 0
    private var updatesStartedAt: TimeInterval = 0
    private var lastRestart: TimeInterval = 0
    private var watchdog: DispatchSourceTimer?
    private var breakUntil: Date?
    private var uiActive = true
    private var lastTiltPublish: TimeInterval = 0
    private var lastStatsPublish: TimeInterval = 0
    private var autoStopTimer: DispatchSourceTimer?
    private var breakTimer: DispatchSourceTimer?
    private var snapshot = Snapshot()
    private var lastEmitted: Snapshot?

    private let yawRecenterTime: Double = 20 // seconds; absorbs car turns slowly
    private let dataTimeout: Double = 2.5      // no samples this long = disconnected

    // Guided calibration: the head must stay within `calibrationStillDegrees`
    // (pitch and roll; yaw is ignored so a car turning doesn't reset it) with low
    // rotation for `calibrationHold` seconds. The baseline is the average over
    // that hold, not a single sample.
    private struct Calibration {
        let startedAt: TimeInterval
        var anchorPitch: Double?
        var anchorRoll: Double?
        var stillSince: TimeInterval?
        var quatSum = SIMD4<Double>(repeating: 0)
        var pitchSum: Double = 0
        var count = 0
        var smoothedRate: Double = 0
        var lastReport: CalibrationProgress?
        var lastReportTime: TimeInterval = 0
    }
    private var calibration: Calibration?
    private let calibrationHold: Double = 3
    private let calibrationStillDegrees: Double = 3
    private let calibrationStillRate: Double = 0.4 // rad/s, smoothed
    private let calibrationSettle: Double = 1.0     // calm before the countdown
    private let calibrationHoldDegrees: Double = 4.5
    private let calibrationHoldRate: Double = 0.6
    private let calibrationTimeout: Double = 60

    override init() {
        super.init()
        operationQueue.maxConcurrentOperationCount = 1
        operationQueue.underlyingQueue = queue
        manager.delegate = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(defaultsChanged),
            name: UserDefaults.didChangeNotification, object: nil)
    }

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    /// False only if the user turned off Motion & Fitness access for the app.
    var isAuthorized: Bool {
        let status = CMHeadphoneMotionManager.authorizationStatus()
        return status != .denied && status != .restricted
    }

    // MARK: Public API (thread safe)

    func setMode(_ newMode: Mode) {
        queue.async { self.applyMode(newMode) }
    }

    func setUIActive(_ active: Bool) {
        queue.async { self.uiActive = active }
    }

    /// After an audio interruption or route change: restart motion updates, but
    /// only if samples have actually stopped (a needless restart makes CoreMotion
    /// report a disconnect).
    func restartUpdates() {
        queue.async {
            guard self.mode != .idle else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard !self.updatesRunning || now - self.lastReceive > 1.0 else { return }
            self.stopUpdates()
            self.startUpdates()
        }
    }

    /// Starts a guided calibration. Progress arrives through `onCalibration`,
    /// ending with `.done` (baseline saved) or `.failed` (timed out).
    func beginCalibration() {
        queue.async {
            let now = ProcessInfo.processInfo.systemUptime
            self.calibration = Calibration(startedAt: now)
            let hasData = now - self.lastReceive < 1.0
            self.reportCalibration(hasData ? .waitingForStill : .waitingForData, force: true)
        }
    }

    func cancelCalibration() {
        queue.async { self.calibration = nil }
    }

    private func processCalibration(time: TimeInterval, quat q: simd_quatd, pitch: Double, roll: Double, rate: Double) {
        guard var c = calibration else { return }
        c.smoothedRate = c.smoothedRate * 0.85 + rate * 0.15

        // Once the countdown has begun, allow a little more wobble so a
        // breath or a small bump does not restart it.
        let counting = c.stillSince.map { time - $0 >= calibrationSettle } ?? false
        let limit = (counting ? calibrationHoldDegrees : calibrationStillDegrees) * .pi / 180
        let rateLimit = counting ? calibrationHoldRate : calibrationStillRate
        let still: Bool
        if let p0 = c.anchorPitch, let r0 = c.anchorRoll {
            still = abs(pitch - p0) < limit && abs(roll - r0) < limit && c.smoothedRate < rateLimit
        } else {
            still = false
        }

        if still {
            if c.stillSince == nil { c.stillSince = time }
            let stillFor = time - (c.stillSince ?? time)
            // Settle first: the countdown starts only after a second of calm.
            if stillFor < calibrationSettle {
                calibration = c
                reportCalibration(.waitingForStill, force: false)
                return
            }
            var v = q.vector
            if c.count > 0, simd_dot(v, c.quatSum) < 0 { v = -v }
            c.quatSum += v
            c.pitchSum += pitch
            c.count += 1
            let held = stillFor - calibrationSettle
            if held >= calibrationHold, c.count > 0 {
                calibration = nil
                finishCalibration(quat: simd_quatd(vector: simd_normalize(c.quatSum)), pitch: c.pitchSum / Double(c.count))
                return
            }
            calibration = c
            reportCalibration(.holding(min(1, held / calibrationHold)), force: false)
        } else {
            // Moving (or first sample): start over from the current pose.
            c.anchorPitch = pitch
            c.anchorRoll = roll
            c.stillSince = nil
            c.quatSum = SIMD4<Double>(repeating: 0)
            c.pitchSum = 0
            c.count = 0
            calibration = c
            reportCalibration(.waitingForStill, force: false)
        }
    }

    private func finishCalibration(quat: simd_quatd, pitch: Double) {
        baseQuat = quat
        detector.calibrate(pitch: pitch)
        snapshot.calibrated = true
        if mode == .session, breakUntil == nil {
            snapshot.state = .upright
        }
        emit(force: true)
        reportCalibration(.done, force: true)
    }

    /// State changes go out at once; hold progress at most 10 times a second.
    private func reportCalibration(_ progress: CalibrationProgress, force: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if var c = calibration {
            if !force, let last = c.lastReport {
                if case .holding = last, case .holding = progress {
                    if now - c.lastReportTime < 0.1 { return }
                } else if last == progress {
                    return
                }
            }
            c.lastReport = progress
            c.lastReportTime = now
            calibration = c
        }
        DispatchQueue.main.async { self.onCalibration?(progress) }
    }

    private func checkCalibrationTimeout(now: TimeInterval) {
        guard let c = calibration else { return }
        if now - c.startedAt > calibrationTimeout {
            calibration = nil
            reportCalibration(.failed, force: true)
        } else if now - lastReceive > dataTimeout {
            reportCalibration(.waitingForData, force: false)
        }
    }

    func startBreak(until date: Date) {
        queue.async {
            guard self.mode == .session else { return }
            self.breakUntil = date
            self.snapshot.breakEnds = date
            self.snapshot.state = self.snapshot.connected ? .onBreak : .disconnected
            self.scheduleBreakTimer(at: date)
            self.emit(force: true)
        }
    }

    func endBreak() {
        queue.async { self.finishBreak() }
    }

    // MARK: Mode handling

    private func applyMode(_ newMode: Mode) {
        let old = mode
        mode = newMode
        if newMode == .session && old != .session {
            snapshot.slouchCount = 0
            snapshot.uprightSeconds = 0
            snapshot.slouchSeconds = 0
            snapshot.breakEnds = nil
            snapshot.state = .upright
            breakUntil = nil
            detector.reset()
            detector.resetCooldown()
        }
        if newMode != .session {
            cancelTimers()
            breakUntil = nil
            snapshot.breakEnds = nil
        }
        if newMode == .idle {
            stopUpdates()
            DispatchQueue.main.async { self.onTilt?(nil) }
        } else {
            startUpdates()
        }
        emit(force: true)
    }

    private func startUpdates() {
        guard !updatesRunning, manager.isDeviceMotionAvailable else { return }
        updatesRunning = true
        updatesStartedAt = ProcessInfo.processInfo.systemUptime
        manager.startDeviceMotionUpdates(to: operationQueue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.handle(motion)
        }
        startWatchdog()
    }

    private func stopUpdates() {
        guard updatesRunning else { return }
        updatesRunning = false
        manager.stopDeviceMotionUpdates()
        watchdog?.cancel()
        watchdog = nil
    }

    /// Once a second: marks the AirPods disconnected when samples stop, and
    /// restarts a stream that never delivered (at most every 10 s).
    private func startWatchdog() {
        watchdog?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.checkStream() }
        timer.resume()
        watchdog = timer
    }

    private func checkStream() {
        guard updatesRunning else { return }
        let now = ProcessInfo.processInfo.systemUptime
        checkCalibrationTimeout(now: now)
        let silentFor = now - max(lastReceive, updatesStartedAt)
        if snapshot.connected && now - lastReceive > dataTimeout {
            setConnected(false)
        }
        if silentFor > 5, now - lastRestart > 10 {
            lastRestart = now
            manager.stopDeviceMotionUpdates()
            updatesStartedAt = now
            manager.startDeviceMotionUpdates(to: operationQueue) { [weak self] motion, _ in
                guard let self, let motion else { return }
                self.handle(motion)
            }
        }
    }

    // MARK: Per-sample processing (motion queue)

    private func handle(_ motion: CMDeviceMotion) {
        let now = motion.timestamp
        let dt = lastSampleTime > 0 ? min(max(now - lastSampleTime, 0), 0.5) : 0
        lastSampleTime = now
        lastReceive = ProcessInfo.processInfo.systemUptime

        if !snapshot.connected {
            setConnected(true)
        }

        let cq = motion.attitude.quaternion
        let q = simd_quatd(ix: cq.x, iy: cq.y, iz: cq.z, r: cq.w)

        let r = motion.rotationRate
        let rate = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()

        updatePose(q: q, rate: rate, dt: dt)

        if calibration != nil {
            processCalibration(time: now, quat: q, pitch: motion.attitude.pitch, roll: motion.attitude.roll, rate: rate)
        }

        guard mode == .session else {
            publishTilt(now: now, tilt: detector.rawTilt(pitch: motion.attitude.pitch))
            return
        }

        if let end = breakUntil, Date() >= end {
            finishBreak()
        }
        let onBreak = breakUntil != nil

        let events = detector.process(
            time: now, pitch: motion.attitude.pitch, rotationRate: rate,
            alertsAllowed: !onBreak && calibration == nil)

        if detector.isCalibrated && !onBreak {
            if detector.isSlouching {
                snapshot.slouchSeconds += dt
            } else {
                snapshot.uprightSeconds += dt
            }
        }

        for event in events {
            switch event {
            case .becameSlouching:
                if !onBreak { snapshot.slouchCount += 1 }
            case .alert:
                DispatchQueue.main.async { self.onAlert?() }
            case .becameUpright:
                break
            }
        }

        snapshot.state = onBreak ? .onBreak : (detector.showsSlouch ? .slouching : .upright)

        let statsInterval: TimeInterval = uiActive ? 5 : 30
        if now - lastStatsPublish >= statsInterval {
            lastStatsPublish = now
            emit(force: true)
        } else {
            emit(force: false)
        }
        publishTilt(now: now, tilt: detector.isCalibrated ? detector.tiltDegrees : nil)
    }

    /// Head orientation relative to the baseline, mapped into SceneKit space.
    private func updatePose(q: simd_quatd, rate: Double, dt: Double) {
        // The 3D head stays still, facing forward, until the first calibration.
        guard detector.isCalibrated, var base = baseQuat else {
            pose.set(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
            return
        }

        // Slowly follow yaw (rotation around the vertical) so that the car
        // turning or a slowly drifting heading recentres the view. Pitch and
        // roll are untouched.
        if rate < 1.0 && dt > 0 {
            let forward = SIMD3<Double>(0, 1, 0)
            let fc = q.act(forward)
            let fb = base.act(forward)
            var delta = atan2(-fc.x, fc.y) - atan2(-fb.x, fb.y)
            if delta > .pi { delta -= 2 * .pi }
            if delta < -.pi { delta += 2 * .pi }
            let step = delta * min(1, dt / yawRecenterTime)
            base = simd_quatd(angle: step, axis: SIMD3<Double>(0, 0, 1)) * base
            baseQuat = base
        }

        let rel = base.inverse * q
        // CoreMotion headphone frame: x = right, y = forward, z = up.
        // SceneKit: x = right on screen, y = up, z = toward the viewer.
        // The model faces the viewer and moves like a mirror image.
        let v = rel.imag
        pose.set(simd_quatf(ix: Float(-v.x), iy: Float(-v.z), iz: Float(-v.y), r: Float(rel.real)))
    }

    private func publishTilt(now: TimeInterval, tilt: Double?) {
        guard uiActive, now - lastTiltPublish >= 0.2 else { return }
        lastTiltPublish = now
        DispatchQueue.main.async { self.onTilt?(tilt) }
    }

    // MARK: Connection

    private func setConnected(_ connected: Bool) {
        guard connected != snapshot.connected else { return }
        snapshot.connected = connected
        detector.reset()
        if connected {
            autoStopTimer?.cancel()
            autoStopTimer = nil
            if mode == .session {
                snapshot.state = breakUntil != nil ? .onBreak : .upright
            }
        } else {
            lastSampleTime = 0
            if mode == .session {
                snapshot.state = .disconnected
                scheduleAutoStop()
            }
        }
        emit(force: true)
    }

    // The delegate only nudges things. "Connected" means samples are arriving
    // (set in handle(_:), cleared by the watchdog). Restarting the stream here
    // would make CoreMotion report disconnect/connect again, in a loop.
    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        queue.async {
            if self.mode != .idle { self.startUpdates() }
        }
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        queue.async {
            // Trust it only if the samples have actually stopped.
            if ProcessInfo.processInfo.systemUptime - self.lastReceive > 0.5 {
                self.setConnected(false)
            }
        }
    }

    // MARK: Timers

    private func scheduleAutoStop() {
        autoStopTimer?.cancel()
        let minutes = max(1, UserDefaults.standard.double(forKey: SettingsKey.autoStopMinutes))
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + minutes * 60)
        timer.setEventHandler { [weak self] in
            guard let self, self.mode == .session, !self.snapshot.connected else { return }
            DispatchQueue.main.async { self.onAutoStop?() }
        }
        timer.resume()
        autoStopTimer = timer
    }

    private func scheduleBreakTimer(at date: Date) {
        breakTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + max(0, date.timeIntervalSinceNow))
        timer.setEventHandler { [weak self] in self?.finishBreak() }
        timer.resume()
        breakTimer = timer
    }

    private func finishBreak() {
        breakTimer?.cancel()
        breakTimer = nil
        guard breakUntil != nil else { return }
        breakUntil = nil
        snapshot.breakEnds = nil
        detector.reset()
        snapshot.state = snapshot.connected ? .upright : .disconnected
        emit(force: true)
    }

    private func cancelTimers() {
        autoStopTimer?.cancel()
        autoStopTimer = nil
        breakTimer?.cancel()
        breakTimer = nil
    }

    // MARK: Output

    private func emit(force: Bool) {
        let snap = snapshot
        if !force, let last = lastEmitted, last.sameStructure(as: snap) { return }
        lastEmitted = snap
        DispatchQueue.main.async { self.onSnapshot?(snap) }
    }

    @objc private func defaultsChanged() {
        queue.async {
            let config = DetectorConfig.current
            if config != self.detector.config {
                self.detector.config = config
            }
        }
    }
}
