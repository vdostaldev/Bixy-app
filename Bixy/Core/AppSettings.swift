import Foundation

/// UserDefaults keys and defaults. Views use @AppStorage with the same keys.
enum SettingsKey {
    static let threshold = "thresholdDegrees"
    static let delay = "slouchDelaySeconds"
    static let cooldown = "alertCooldownSeconds"
    static let chimeEnabled = "chimeEnabled"
    static let chimeVolume = "chimeVolume"
    static let notificationsEnabled = "notificationsEnabled"
    static let hapticsEnabled = "hapticsEnabled"
    static let soundEffectsEnabled = "soundEffectsEnabled"
    static let autoStopMinutes = "autoStopMinutes"
    static let invertTilt = "invertTilt"
    static let askOnConnect = "askToStartOnConnect"
}

enum SettingsDefault {
    static let threshold = 15.0
    static let delay = 8.0
    static let cooldown = 60.0
    static let chimeEnabled = true
    static let chimeVolume = 0.6
    static let notificationsEnabled = true
    static let hapticsEnabled = true
    static let soundEffectsEnabled = true
    static let autoStopMinutes = 10.0
    static let invertTilt = false
    static let askOnConnect = true
}

struct DetectorConfig: Equatable {
    var thresholdDegrees: Double
    var delay: TimeInterval
    var cooldown: TimeInterval
    var invertTilt: Bool

    static var current: DetectorConfig {
        let d = UserDefaults.standard
        return DetectorConfig(
            thresholdDegrees: d.double(forKey: SettingsKey.threshold),
            delay: d.double(forKey: SettingsKey.delay),
            cooldown: d.double(forKey: SettingsKey.cooldown),
            invertTilt: d.bool(forKey: SettingsKey.invertTilt)
        )
    }
}

extension UserDefaults {
    static func registerAppDefaults() {
        standard.register(defaults: [
            SettingsKey.threshold: SettingsDefault.threshold,
            SettingsKey.delay: SettingsDefault.delay,
            SettingsKey.cooldown: SettingsDefault.cooldown,
            SettingsKey.chimeEnabled: SettingsDefault.chimeEnabled,
            SettingsKey.askOnConnect: SettingsDefault.askOnConnect,
            SettingsKey.chimeVolume: SettingsDefault.chimeVolume,
            SettingsKey.notificationsEnabled: SettingsDefault.notificationsEnabled,
            SettingsKey.hapticsEnabled: SettingsDefault.hapticsEnabled,
            SettingsKey.soundEffectsEnabled: SettingsDefault.soundEffectsEnabled,
            SettingsKey.autoStopMinutes: SettingsDefault.autoStopMinutes,
            SettingsKey.invertTilt: SettingsDefault.invertTilt,
        ])
    }
}
