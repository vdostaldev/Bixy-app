import AppIntents
import Foundation

/// A "start a session" request from outside the UI (Shortcuts, Siri, an
/// automation). The app picks it up when its window is ready.
enum StartRequest {
    static let notification = Notification.Name("SlouchAlertStartRequested")
    @MainActor static var pending = false

    @MainActor static func post() {
        pending = true
        NotificationCenter.default.post(name: notification, object: nil)
    }
}

/// Shortcuts action. Pair it with a Shortcuts automation ("When AirPods
/// connect") to be asked to start a session every time you put them in.
struct StartSessionIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Slouch Session"
    static var description = IntentDescription(
        "Opens Slouch Alert and starts a session. You sit tall and hold still for a moment to calibrate first.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        StartRequest.post()
        return .result()
    }
}

struct SlouchAlertShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSessionIntent(),
            phrases: [
                "Start a session in \(.applicationName)",
                "Start \(.applicationName)",
            ],
            shortTitle: "Start Session",
            systemImageName: "airpodspro")
    }
}
