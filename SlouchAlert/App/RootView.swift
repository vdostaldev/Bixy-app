import SwiftUI

enum AppTab: Hashable {
    case home, progress, settings
}

struct RootView: View {
    @EnvironmentObject private var controller: SessionController
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: AppTab = RootView.initialTab

    private static var initialTab: AppTab {
        #if DEBUG
        if DemoMode.isEnabled { return DemoMode.initialTab }
        #endif
        return .home
    }

    var body: some View {
        TabView(selection: $tab) {
            HomeView(isVisible: tab == .home && scenePhase == .active, openProgress: { tab = .progress })
                .tabItem { Label("Home", systemImage: "person.crop.circle") }
                .tag(AppTab.home)

            ProgressTabView()
                .tabItem { Label("Progress", systemImage: "chart.bar") }
                .tag(AppTab.progress)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            controller.setForeground(phase == .active)
            controller.setPreviewWanted(tab == .home && phase == .active)
        }
        .onChange(of: controller.calibrationPhase != nil) { _, calibrating in
            // Recalibrate from Settings: the guided steps are shown on Home.
            if calibrating { tab = .home }
        }
        .onReceive(NotificationCenter.default.publisher(for: StartRequest.notification)) { _ in
            handleStartRequest()
        }
        .onAppear { handleStartRequest() }
        .onChange(of: tab) { _, newTab in
            controller.setPreviewWanted(newTab == .home && scenePhase == .active)
        }
        .alert(
            "Slouch Alert",
            isPresented: Binding(
                get: { controller.message != nil },
                set: { if !$0 { controller.message = nil } }),
            actions: { Button("OK", role: .cancel) {} },
            message: { Text(controller.message ?? "") })
    }

    /// Shortcuts or an automation asked for a session.
    private func handleStartRequest() {
        guard StartRequest.pending else { return }
        StartRequest.pending = false
        tab = .home
        if !controller.isRunning { controller.start() }
    }
}
