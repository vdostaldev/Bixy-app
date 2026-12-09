import ActivityKit
import Foundation

/// Starts, updates and ends the session's Live Activity. Updates are sent only
/// when the displayed content changes, never per motion sample. Updates run one
/// at a time and the newest state always wins, so a quick slouch-then-sit-up
/// can never leave the older state on screen. Called on the main thread.
final class LiveActivityController {
    typealias State = PostureActivityAttributes.ContentState

    private var activity: Activity<PostureActivityAttributes>?
    private var wanted: State?
    private var sending = false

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
        } catch {
            NSLog("Live Activity could not start: \(error.localizedDescription)")
        }
    }

    /// Shows `state`. Also re-sends it if the system still shows something else
    /// (a dropped or throttled update), so the activity heals on the next call.
    func update(_ state: State) {
        guard let activity, activity.activityState != .ended, activity.activityState != .dismissed else { return }
        if state == wanted && (sending || activity.content.state == state) { return }
        wanted = state
        send()
    }

    private func send() {
        guard !sending, let activity, let state = wanted else { return }
        sending = true
        Task { @MainActor [weak self] in
            await activity.update(ActivityContent(state: state, staleDate: nil))
            guard let self else { return }
            self.sending = false
            // A newer state (or a new activity) arrived while this one was in flight.
            if self.wanted != state || self.activity !== activity { self.send() }
        }
    }

    func end() {
        guard let current = activity else { return }
        activity = nil
        wanted = nil
        Task {
            await current.end(nil, dismissalPolicy: .immediate)
        }
    }
}
