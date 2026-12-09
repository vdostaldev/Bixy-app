import ActivityKit
import Foundation

/// Starts, updates and ends the session's Live Activity. Updates are sent only
/// when the displayed content changes, never per motion sample.
final class LiveActivityController {
    private var activity: Activity<PostureActivityAttributes>?
    private var lastState: PostureActivityAttributes.ContentState?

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
            lastState = state
        } catch {
            NSLog("Live Activity could not start: \(error.localizedDescription)")
        }
    }

    func update(_ state: PostureActivityAttributes.ContentState) {
        guard let activity, state != lastState else { return }
        lastState = state
        Task {
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    func end() {
        guard let current = activity else { return }
        activity = nil
        lastState = nil
        Task {
            await current.end(nil, dismissalPolicy: .immediate)
        }
    }
}
