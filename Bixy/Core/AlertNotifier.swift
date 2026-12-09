import Foundation
import UIKit
import UserNotifications

/// Local notifications only (no push entitlement needed).
final class AlertNotifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let identifier = "slouch-alert"

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAuthorizationIfNeeded() {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            self.center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    /// Posts a notification when the app is not on screen. The chime is played
    /// separately in the AirPods, so the notification is silent unless
    /// `playsSound` (the urgent chime, used when the in-app chime is off).
    func postSlouchAlert(escalated: Bool = false, playsSound: Bool = false) {
        guard UserDefaults.standard.bool(forKey: SettingsKey.notificationsEnabled) else { return }
        guard UIApplication.shared.applicationState != .active else { return }

        let content = UNMutableNotificationContent()
        if escalated {
            content.title = "Sit up now"
            content.body = "Still leaning forward after two reminders."
            content.sound = playsSound ? UNNotificationSound(named: UNNotificationSoundName("chime_urgent.wav")) : nil
        } else {
            content.title = "Sit up tall"
            content.body = "You have been leaning forward for a while."
            content.sound = nil
        }
        content.interruptionLevel = .active

        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        center.add(request)
    }

    func clearDelivered() {
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([])
    }
}
