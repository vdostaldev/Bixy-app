import SwiftData
import SwiftUI

@main
struct SlouchAlertApp: App {
    private let container: ModelContainer
    @StateObject private var controller: SessionController

    init() {
        UserDefaults.registerAppDefaults()
        let container: ModelContainer
        do {
            container = try ModelContainer(for: SessionRecord.self)
        } catch {
            // Fall back to memory so the app still runs if the store is unreadable.
            container = try! ModelContainer(
                for: SessionRecord.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        self.container = container
        _controller = StateObject(wrappedValue: SessionController(context: container.mainContext))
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
