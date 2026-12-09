import AVFoundation
import Foundation
import UIKit

/// Short UI sounds (tools/make_sounds.py), all in the same glass style as the chime.
enum SoundEffect: String, CaseIterable {
    case tick = "sfx_tick"
    case calibrated = "sfx_calibrated"
    case sessionStart = "sfx_start"
    case sessionStop = "sfx_stop"
    case breakStart = "sfx_break_start"
    case breakEnd = "sfx_break_end"
}

/// Keeps the app alive in the background with a silent loop (mixed with any
/// other audio, so music keeps playing) and plays the alert chime and effects.
final class AudioController {
    /// Called on the main thread after an interruption ends or the route changes,
    /// so motion updates can be restarted too.
    var onResume: (() -> Void)?

    private var silentPlayer: AVAudioPlayer?
    private var chimePlayer: AVAudioPlayer?
    private var urgentPlayer: AVAudioPlayer?
    private var effectPlayers: [SoundEffect: AVAudioPlayer] = [:]
    private var isRunning = false
    private var observers: [NSObjectProtocol] = []
    /// Extra background time while the silent loop is interrupted, so the app
    /// is not suspended before it can start the loop again.
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func start() {
        guard !isRunning else { return }
        isRunning = true
        configureSession()
        preparePlayers()
        silentPlayer?.play()
        addObservers()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        endBackgroundTask()
        removeObservers()
        silentPlayer?.stop()
        chimePlayer?.stop()
        urgentPlayer?.stop()
        silentPlayer = nil
        // Let a stop sound finish before giving the audio session back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !self.isRunning else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// The alert chime; `urgent` is the brighter sound for repeated reminders.
    func playChime(volume: Float, urgent: Bool = false) {
        if chimePlayer == nil || urgentPlayer == nil { preparePlayers() }
        if !isRunning {
            // Preview from Settings without a running session.
            configureSession()
        }
        guard let player = urgent ? urgentPlayer : chimePlayer else { return }
        player.volume = max(0, min(1, volume))
        player.currentTime = 0
        player.play()
    }

    func playEffect(_ effect: SoundEffect, volume: Float) {
        if !isRunning { configureSession() }
        let player: AVAudioPlayer
        if let cached = effectPlayers[effect] {
            player = cached
        } else {
            guard let url = Bundle.main.url(forResource: effect.rawValue, withExtension: "wav"),
                  let made = try? AVAudioPlayer(contentsOf: url) else { return }
            made.prepareToPlay()
            effectPlayers[effect] = made
            player = made
        }
        player.volume = max(0, min(1, volume))
        player.currentTime = 0
        player.play()
    }

    /// Called about once a second during a session: if anything stopped the
    /// silent loop (a call, Siri, another app's audio), start it again before
    /// iOS suspends the app and tracking stops.
    func ensurePlaying() {
        guard isRunning else { return }
        if silentPlayer?.isPlaying == true {
            endBackgroundTask()
            return
        }
        beginBackgroundTask()
        configureSession()
        if silentPlayer == nil { preparePlayers() }
        if silentPlayer?.play() == true {
            endBackgroundTask()
            onResume?()
        }
    }

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "KeepTracking") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: Setup

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            NSLog("Audio session error: \(error.localizedDescription)")
        }
    }

    private func preparePlayers() {
        if silentPlayer == nil, let url = Bundle.main.url(forResource: "silence", withExtension: "wav") {
            silentPlayer = try? AVAudioPlayer(contentsOf: url)
            silentPlayer?.numberOfLoops = -1
            silentPlayer?.volume = 1.0 // the file itself is pure silence
            silentPlayer?.prepareToPlay()
        }
        if chimePlayer == nil, let url = Bundle.main.url(forResource: "chime", withExtension: "wav") {
            chimePlayer = try? AVAudioPlayer(contentsOf: url)
            chimePlayer?.prepareToPlay()
        }
        if urgentPlayer == nil, let url = Bundle.main.url(forResource: "chime_urgent", withExtension: "wav") {
            urgentPlayer = try? AVAudioPlayer(contentsOf: url)
            urgentPlayer?.prepareToPlay()
        }
    }

    // MARK: Interruptions and route changes

    private func addObservers() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] note in
            self?.handleInterruption(note)
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { [weak self] _ in
            self?.resumeIfNeeded()
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.silentPlayer = nil
            self.chimePlayer = nil
            self.urgentPlayer = nil
            self.configureSession()
            self.preparePlayers()
            self.resumeIfNeeded()
        })
    }

    private func removeObservers() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            // Keep running while the interruption lasts; ensurePlaying() retries.
            beginBackgroundTask()
        } else if type == .ended {
            // Resume even without .shouldResume: the silent loop must keep running.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.resumeIfNeeded()
            }
        }
    }

    private func resumeIfNeeded() {
        guard isRunning else { return }
        configureSession()
        if silentPlayer == nil { preparePlayers() }
        if silentPlayer?.isPlaying == false {
            silentPlayer?.play()
        }
        onResume?()
    }
}
