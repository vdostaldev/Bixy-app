import Combine
import Foundation
import SwiftData
import UIKit

/// Live tilt readout, kept separate so that only the view showing it re-renders.
final class LiveTilt: ObservableObject {
    @Published var degrees: Double?
}

/// What the guided calibration panel shows.
enum CalibrationPhase: Equatable {
    case waitingForAirPods
    case holdStill
    case holding(Double) // 0...1
}

/// Coordinates motion, audio, notifications, the Live Activity and storage.
/// Used from the main thread only.
final class SessionController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var state: PostureState = .upright
    @Published private(set) var connected = false
    @Published private(set) var calibrated = false
    @Published private(set) var sessionStart: Date?
    @Published private(set) var breakEnds: Date?
    @Published private(set) var slouchCount = 0
    @Published private(set) var calibrationPhase: CalibrationPhase?
    @Published var message: String?
    /// AirPods just connected while idle with the app open: offer a session.
    @Published var offerStart = false

    let liveTilt = LiveTilt()
    var pose: HeadPoseStore { engine.pose }
    var motionAvailable: Bool { engine.isAvailable }

    private let engine = MotionEngine()
    private let audio = AudioController()
    private let notifier = AlertNotifier()
    private let liveActivity = LiveActivityController()
    private let context: ModelContext
    private var currentRecord: SessionRecord?
    private var lastSave = Date.distantPast
    private var isForeground = true
    private var previewWanted = false
    private var demo = false
    private var startAfterCalibration = false
    private var lastTickSecond: Int?
    private var lastOffer = Date.distantPast
    /// Once a second during a session: keeps the background audio alive and
    /// re-sends the Live Activity state if the lock screen shows an old one.
    private var keepAlive: Timer?
    private var keepAliveTicks = 0
    /// Reminders in the current slouch; from the 3rd on they get louder.
    private var alertStreak = 0

    init(context: ModelContext) {
        self.context = context

        engine.onSnapshot = { [weak self] in self?.apply($0) }
        engine.onAlert = { [weak self] in self?.alert() }
        engine.onAutoStop = { [weak self] in
            self?.stop()
            self?.message = "Session stopped: AirPods were disconnected for too long."
        }
        engine.onTilt = { [weak self] in self?.liveTilt.degrees = $0 }
        engine.onCalibration = { [weak self] in self?.handleCalibration($0) }
        audio.onResume = { [weak self] in self?.engine.restartUpdates() }

        liveActivity.endStaleActivities()
    }

    // MARK: Session

    /// Guided calibration first; the session begins once the baseline is saved.
    func start() {
        offerStart = false
        guard !isRunning else { return }
        beginCalibration(thenStart: true)
    }

    private func beginSession() {
        let now = Date()
        isRunning = true
        calibrated = true
        sessionStart = now
        slouchCount = 0
        breakEnds = nil
        state = .upright

        let record = SessionRecord(start: now)
        context.insert(record)
        currentRecord = record
        save(force: true)

        notifier.requestAuthorizationIfNeeded()
        audio.start()
        engine.setMode(.session)
        liveActivity.start(sessionStart: now, state: activityState())
        startKeepAlive()
    }

    func stop() {
        guard isRunning else { return }
        cancelCalibration()
        Haptics.shared.sessionStop()
        playEffect(.sessionStop)
        isRunning = false
        keepAlive?.invalidate()
        keepAlive = nil
        engine.setMode(previewWanted && isForeground ? .preview : .idle)
        audio.stop()
        liveActivity.end()
        notifier.clearDelivered()

        if let record = currentRecord {
            record.end = Date()
            if record.trackedSeconds < 30 {
                context.delete(record)
            }
        }
        save(force: true)
        currentRecord = nil
        sessionStart = nil
        breakEnds = nil
        state = .upright
    }

    private func startKeepAlive() {
        keepAlive?.invalidate()
        keepAliveTicks = 0
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.isRunning else { return }
            self.audio.ensurePlaying()
            self.keepAliveTicks += 1
            if self.keepAliveTicks % 3 == 0 {
                self.liveActivity.update(self.activityState())
                self.liveActivity.heal()
            }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        keepAlive = timer
    }

    /// Recalibrate (idle or during a session).
    func calibrate() {
        beginCalibration(thenStart: false)
    }

    func cancelCalibration() {
        guard calibrationPhase != nil else { return }
        engine.cancelCalibration()
        calibrationPhase = nil
        startAfterCalibration = false
        updateEngineMode()
    }

    private func beginCalibration(thenStart: Bool) {
        guard calibrationPhase == nil else { return }
        guard engine.isAvailable else {
            message = "Head tracking is not available on this device."
            return
        }
        guard engine.isAuthorized else {
            message = "Allow Motion & Fitness for Bixy in the Settings app (Privacy & Security), then try again."
            return
        }
        startAfterCalibration = thenStart
        calibrationPhase = connected ? .holdStill : .waitingForAirPods
        updateEngineMode()
        engine.beginCalibration()
    }

    private func handleCalibration(_ progress: MotionEngine.CalibrationProgress) {
        guard calibrationPhase != nil else { return } // cancelled meanwhile
        switch progress {
        case .waitingForData:
            calibrationPhase = .waitingForAirPods
        case .waitingForStill:
            calibrationPhase = .holdStill
            lastTickSecond = nil
        case .holding(let fraction):
            calibrationPhase = .holding(fraction)
            let secondsLeft = Int((3 * (1 - fraction)).rounded(.up))
            if secondsLeft != lastTickSecond {
                lastTickSecond = secondsLeft
                Haptics.shared.calibrationTick()
                playEffect(.tick)
            }
        case .done:
            calibrationPhase = nil
            calibrated = true
            lastTickSecond = nil
            Haptics.shared.calibrationDone()
            if startAfterCalibration {
                startAfterCalibration = false
                beginSession()
                playEffect(.sessionStart)
            } else {
                playEffect(.calibrated)
            }
            updateEngineMode()
        case .failed:
            calibrationPhase = nil
            startAfterCalibration = false
            message = "Couldn't calibrate. Put in your AirPods, sit tall and hold still for 3 seconds."
            updateEngineMode()
        }
    }

    func takeBreak(minutes: Int) {
        guard isRunning else { return }
        engine.startBreak(until: Date().addingTimeInterval(TimeInterval(minutes * 60)))
    }

    func endBreak() {
        engine.endBreak()
    }

    /// UI sound at the chime volume, if sound effects are on.
    private func playEffect(_ effect: SoundEffect) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: SettingsKey.soundEffectsEnabled) else { return }
        audio.playEffect(effect, volume: Float(defaults.double(forKey: SettingsKey.chimeVolume)))
    }

    func previewChime() {
        let volume = Float(UserDefaults.standard.double(forKey: SettingsKey.chimeVolume))
        audio.playChime(volume: volume)
    }

    #if DEBUG
    /// Screenshot mode only (see DemoMode). Fakes a session without AirPods.
    func applyDemo(state demoState: String) {
        demo = true
        engine.setMode(.idle)
        pose.set(DemoMode.pose)
        connected = true
        calibrated = true
        if demoState == "calibrating" {
            calibrationPhase = .holding(0.6)
            return
        }
        guard demoState != "idle" else { return }
        isRunning = true
        sessionStart = Date().addingTimeInterval(-23 * 60)
        slouchCount = 2
        switch demoState {
        case "slouching": state = .slouching
        case "break":
            state = .onBreak
            breakEnds = Date().addingTimeInterval(4 * 60 + 32)
        default: state = .upright
        }
    }
    #endif

    // MARK: Lifecycle

    /// Called from the scene phase. Background: no UI work, preview motion stops.
    func setForeground(_ foreground: Bool) {
        isForeground = foreground
        engine.setUIActive(foreground)
        updateEngineMode()
        if foreground {
            notifier.clearDelivered()
            save(force: false)
        } else {
            save(force: true)
        }
    }

    /// The Home tab shows the live head even before a session starts.
    func setPreviewWanted(_ wanted: Bool) {
        previewWanted = wanted
        updateEngineMode()
    }

    private func updateEngineMode() {
        if demo { return }
        if isRunning {
            engine.setMode(.session)
        } else if calibrationPhase != nil {
            engine.setMode(.preview)
        } else {
            engine.setMode(previewWanted && isForeground ? .preview : .idle)
        }
    }

    // MARK: Engine output

    private func apply(_ snap: MotionEngine.Snapshot) {
        if demo { return }
        let wasConnected = connected
        connected = snap.connected
        if !snap.connected {
            offerStart = false
        } else if !wasConnected, !isRunning, calibrationPhase == nil, isForeground,
                  UserDefaults.standard.bool(forKey: SettingsKey.askOnConnect),
                  Date().timeIntervalSince(lastOffer) > 600 {
            // At most every 10 minutes, so tab switches or a brief dropout
            // don't ask again.
            lastOffer = Date()
            offerStart = true
        }
        if snap.calibrated { calibrated = true }
        guard isRunning else { return }

        let oldState = state
        let wasOnBreak = breakEnds != nil
        state = snap.state
        slouchCount = snap.slouchCount
        breakEnds = snap.breakEnds

        if !wasOnBreak && breakEnds != nil {
            Haptics.shared.breakStart()
            playEffect(.breakStart)
        } else if wasOnBreak && breakEnds == nil {
            Haptics.shared.breakEnd()
            playEffect(.breakEnd)
        }
        if state != .slouching { alertStreak = 0 }
        if oldState == .slouching && state == .upright && wasOnBreak == (breakEnds != nil) {
            Haptics.shared.backUpright()
        }

        if let record = currentRecord {
            record.uprightSeconds = snap.uprightSeconds
            record.slouchSeconds = snap.slouchSeconds
            record.slouchCount = snap.slouchCount
            record.end = Date()
        }
        save(force: false)
        liveActivity.update(activityState())
    }

    private func activityState() -> PostureActivityAttributes.ContentState {
        PostureActivityAttributes.ContentState(state: state, slouchCount: slouchCount, breakEnds: breakEnds)
    }

    private func alert() {
        guard isRunning else { return }
        alertStreak += 1
        // Still slouching after two reminders: the urgent chime at full volume.
        let escalated = alertStreak >= 3
        let defaults = UserDefaults.standard
        let chimeOn = defaults.bool(forKey: SettingsKey.chimeEnabled)
        if chimeOn {
            let volume = escalated ? 1.0 : defaults.double(forKey: SettingsKey.chimeVolume)
            audio.playChime(volume: Float(volume), urgent: escalated)
        }
        // The notification only plays the urgent sound itself when the chime is
        // off, so you never hear it twice.
        notifier.postSlouchAlert(escalated: escalated, playsSound: escalated && !chimeOn)
        Haptics.shared.slouchAlert()
    }

    private func save(force: Bool) {
        guard force || Date().timeIntervalSince(lastSave) > 60 else { return }
        lastSave = Date()
        do {
            try context.save()
        } catch {
            NSLog("Save failed: \(error.localizedDescription)")
        }
    }
}
