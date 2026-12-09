import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var controller: SessionController

    @AppStorage(SettingsKey.threshold) private var threshold = SettingsDefault.threshold
    @AppStorage(SettingsKey.delay) private var delay = SettingsDefault.delay
    @AppStorage(SettingsKey.cooldown) private var cooldown = SettingsDefault.cooldown
    @AppStorage(SettingsKey.chimeEnabled) private var chimeEnabled = SettingsDefault.chimeEnabled
    @AppStorage(SettingsKey.chimeVolume) private var chimeVolume = SettingsDefault.chimeVolume
    @AppStorage(SettingsKey.notificationsEnabled) private var notificationsEnabled = SettingsDefault.notificationsEnabled
    @AppStorage(SettingsKey.hapticsEnabled) private var hapticsEnabled = SettingsDefault.hapticsEnabled
    @AppStorage(SettingsKey.soundEffectsEnabled) private var soundEffectsEnabled = SettingsDefault.soundEffectsEnabled
    @AppStorage(SettingsKey.autoStopMinutes) private var autoStopMinutes = SettingsDefault.autoStopMinutes
    @AppStorage(SettingsKey.invertTilt) private var invertTilt = SettingsDefault.invertTilt
    @AppStorage(SettingsKey.askOnConnect) private var askOnConnect = SettingsDefault.askOnConnect

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    sliderRow("Tilt threshold", value: $threshold, range: 5...30, step: 1,
                              text: "\(Int(threshold))°")
                    sliderRow("Alert after", value: $delay, range: 3...30, step: 1,
                              text: "\(Int(delay)) s")
                    sliderRow("Time between alerts", value: $cooldown, range: 15...300, step: 15,
                              text: durationText(cooldown))
                    LiveTiltRow(tilt: controller.liveTilt)
                } header: {
                    Text("Detection")
                } footer: {
                    Text("An alert fires when your head stays tilted forward past the threshold for the full delay. Quick glances and bumps in the road are ignored.")
                }

                Section("Alerts") {
                    Toggle("Chime", isOn: $chimeEnabled)
                    if chimeEnabled {
                        HStack(spacing: 12) {
                            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                            Slider(value: $chimeVolume, in: 0.1...1)
                            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                        }
                        Button("Play chime") { controller.previewChime() }
                    }
                    Toggle("Notifications", isOn: $notificationsEnabled)
                    Toggle("Sound effects", isOn: $soundEffectsEnabled)
                    Toggle("Haptics", isOn: $hapticsEnabled)
                }

                Section {
                    Button("Recalibrate") { controller.calibrate() }
                    Stepper(value: $autoStopMinutes, in: 1...60, step: 1) {
                        HStack {
                            Text("Auto-stop after")
                            Spacer()
                            Text("\(Int(autoStopMinutes)) min")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } header: {
                    Text("Session")
                } footer: {
                    Text("Recalibrate opens Home: sit tall and hold still for 3 seconds. The session stops by itself when your AirPods have been disconnected this long.")
                }

                Section {
                    Toggle("Ask when AirPods connect", isOn: $askOnConnect)
                } header: {
                    Text("Auto start")
                } footer: {
                    Text("With the app open, putting in your AirPods asks you to start a session. To be asked even when the app is closed: in the Shortcuts app, open Automation, tap +, choose Bluetooth, pick your AirPods and \"Is Connected\", then add the \"Start Slouch Session\" action. Choose \"Run After Confirmation\" to get a prompt each time.")
                }

                Section {
                    Toggle("Reverse tilt direction", isOn: $invertTilt)
                } header: {
                    Text("Advanced")
                } footer: {
                    Text("Turn this on only if leaning back is counted as slouching.")
                }

                Section("About") {
                    Label("All data stays on this iPhone.", systemImage: "lock")
                    Label("Body model: Human Base Meshes by Blender Studio, CC0.", systemImage: "cube")
                    Label("AirPods model: \"AirPods Pro 3\" by apple-user, Sketchfab Free Standard licence.", systemImage: "airpodspro")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .navigationTitle("Settings")
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                           step: Double, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(text)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
        }
        .padding(.vertical, 2)
    }

    private func durationText(_ seconds: Double) -> String {
        let s = Int(seconds)
        if s < 60 { return "\(s) s" }
        if s % 60 == 0 { return "\(s / 60) min" }
        return "\(s / 60) min \(s % 60) s"
    }
}

private struct LiveTiltRow: View {
    @ObservedObject var tilt: LiveTilt

    var body: some View {
        HStack {
            Text("Current tilt")
            Spacer()
            Text(tilt.degrees.map { String(format: "%.0f°", $0) } ?? "Not calibrated")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}
