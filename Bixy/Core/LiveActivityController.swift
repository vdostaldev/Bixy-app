import ActivityKit
import Foundation

/// Starts, updates and ends the session's Live Activity. Updates are sent only
/// when the displayed content changes, never per motion sample. Updates never
/// wait for each other (in the background iOS can take a long time to confirm
/// one), and after each one, and on every `heal()`, the newest state is sent
/// again if the system still shows something else. Called on the main thread.
final class LiveActivityController {
    typealias State = PostureActivityAttributes.ContentState

    private var activity: Activity<PostureActivityAttributes>?
    private var wanted: State?
    private var lastSent: State?
    private var lastSendTime = Date.distantPast

    /// Ends activities left over from a previous run (for example after the app was closed).
    func endStaleActivities() {
        let leftovers = Activity<PostureActivityAttributes>.activities
        guard !leftovers.isEmpty else { return }
        Task {
            for item in leftovers {
                await item.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func start(sessionStart: Date, state: PostureActivityAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        end()
        do {
            activity = try Activity.request(
                attributes: PostureActivityAttributes(sessionStart: sessionStart),
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil)
            wanted = state
            lastSent = state
        } catch {
            NSLog("Live Activity could not start: \(error.localizedDescription)")
        }
    }

    /// Shows `state`.
    func update(_ state: State) {
        guard isLive else { return }
        wanted = state
        if state != lastSent { send(state) }
    }

    /// Re-sends the wanted state if the system still shows an older one.
    /// Called every few seconds while a session runs.
    func heal() {
        guard isLive, let activity, let state = wanted else { return }
        if activity.content.state != state, Date().timeIntervalSince(lastSendTime) > 2 {
            send(state)
        }
    }

    private var isLive: Bool {
        guard let activity else { return false }
        return activity.activityState != .ended && activity.activityState != .dismissed
    }

    private func send(_ state: State) {
        guard let activity else { return }
        lastSent = state
        lastSendTime = Date()
        Task { @MainActor [weak self] in
            await activity.update(ActivityContent(state: state, staleDate: nil))
            // An older update may finish after a newer one: make sure the
            // newest state is the last one the system gets.
            guard let self, self.activity === activity, let latest = self.wanted, latest != state else { return }
            self.send(latest)
        }
    }

    func end() {
        guard let current = activity else { return }
        activity = nil
        wanted = nil
        lastSent = nil
        Task {
            await current.end(nil, dismissalPolicy: .immediate)
        }
    }
}
