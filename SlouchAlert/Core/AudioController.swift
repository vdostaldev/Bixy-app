import AVFoundation
import Foundation

/// Keeps the app alive in the background with a silent loop (mixed with any
/// other audio, so music keeps playing) and plays the alert chime.
final class AudioController {
    /// Called on the main thread after an interruption ends or the route changes,
    /// so motion updates can be restarted too.
    var onResume: (() -> Void)?

    private var silentPlayer: AVAudioPlayer?
    private var chimePlayer: AVAudioPlayer?
    private var isRunning = false
    private var observers: [NSObjectProtocol] = []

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
        removeObservers()
        silentPlayer?.stop()
        chimePlayer?.stop()
        silentPlayer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func playChime(volume: Float) {
        if chimePlayer == nil { preparePlayers() }
        if !isRunning {
            // Preview from Settings without a running session.
            configureSession()
        }
        guard let player = chimePlayer else { return }
        player.volume = max(0, min(1, volume))
        player.currentTime = 0
        player.play()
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
        if type == .ended {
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
