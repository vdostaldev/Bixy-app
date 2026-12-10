import ActivityKit
import SwiftUI
import WidgetKit

@main
struct BixyWidgetBundle: WidgetBundle {
    var body: some Widget {
        PostureLiveActivity()
    }
}

struct PostureLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PostureActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color(white: 0.08))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state.state
            let stale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(stale ? "Paused" : state.title)
                    } icon: {
                        Image(systemName: stale ? pausedSymbol : state.symbol)
                            .foregroundStyle(stale ? pausedColor : state.color)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(slouchText(context.state.slouchCount))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if stale {
                        Text("Open Bixy to resume tracking")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else if let ends = context.state.breakEnds, state == .onBreak {
                        HStack(spacing: 4) {
                            Text("Break ends in")
                            Text(ends, style: .timer).monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: "airpodspro")
                    .foregroundStyle(Color(white: 0.85))
            } compactTrailing: {
                // Sitting tall or slouching at a glance, no clock.
                Image(systemName: stale ? pausedSymbol : state.symbol)
                    .foregroundStyle(stale ? pausedColor : state.color)
                    .contentTransition(.symbolEffect(.replace))
            } minimal: {
                Image(systemName: stale ? pausedSymbol : state.symbol)
                    .foregroundStyle(stale ? pausedColor : state.color)
            }
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<PostureActivityAttributes>

    var body: some View {
        let state = context.state.state
        let stale = context.isStale
        HStack(spacing: 14) {
            Image(systemName: stale ? pausedSymbol : state.symbol)
                .font(.system(size: 30))
                .foregroundStyle(stale ? pausedColor : state.color)

            VStack(alignment: .leading, spacing: 3) {
                Text(stale ? "Tracking paused" : state.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Group {
                    if stale {
                        Text("Open Bixy to resume")
                    } else if let ends = context.state.breakEnds, state == .onBreak {
                        HStack(spacing: 4) {
                            Text("Back on in")
                            Text(ends, style: .timer).monospacedDigit()
                        }
                    } else {
                        Text(slouchText(context.state.slouchCount))
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Color(white: 0.65))
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(context.attributes.sessionStart, style: .timer)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                Text("Session")
                    .font(.caption)
                    .foregroundStyle(Color(white: 0.65))
            }
        }
        .padding(16)
    }
}

/// Shown when the app has not updated the activity for a while (it was
/// probably ended by iOS in the background).
private let pausedSymbol = "pause.circle.fill"
private let pausedColor = Color(white: 0.6)

private func slouchText(_ count: Int) -> String {
    count == 1 ? "1 slouch" : "\(count) slouches"
}
