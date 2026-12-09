import SwiftData
import SwiftUI

@main
struct SlouchAlertApp: App {
    private let container: ModelContainer
    @StateObject private var controller: SessionController

    init() {
        UserDefaults.registerAppDefaults()
        let container: ModelContainer
        #if DEBUG
        let demo = DemoMode.isEnabled
        #else
        let demo = false
        #endif
        do {
            container = try ModelContainer(
                for: SessionRecord.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: demo))
        } catch {
            // Fall back to memory so the app still runs if the store is unreadable.
            container = try! ModelContainer(
                for: SessionRecord.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        self.container = container
        let controller = SessionController(context: container.mainContext)
        #if DEBUG
        if demo {
            DemoMode.seed(container.mainContext)
            controller.applyDemo(state: DemoMode.state)
        }
        #endif
        _controller = StateObject(wrappedValue: controller)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(controller)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
    }
}
