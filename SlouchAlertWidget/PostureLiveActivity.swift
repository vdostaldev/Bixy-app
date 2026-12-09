import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SlouchAlertWidgetBundle: WidgetBundle {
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
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(state.title)
                    } icon: {
                        Image(systemName: state.symbol).foregroundStyle(state.color)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.sessionStart, style: .timer)
                        .font(.subheadline.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 70, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(slouchText(context.state.slouchCount))
                        Spacer()
                        if let ends = context.state.breakEnds, state == .onBreak {
                            HStack(spacing: 4) {
                                Text("Break ends in")
                                Text(ends, style: .timer).monospacedDigit()
                            }
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: state.symbol)
                    .foregroundStyle(state.color)
            } compactTrailing: {
                Text(context.attributes.sessionStart, style: .timer)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 46)
            } minimal: {
                Image(systemName: state.symbol)
                    .foregroundStyle(state.color)
            }
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<PostureActivityAttributes>

    var body: some View {
        let state = context.state.state
        HStack(spacing: 14) {
            Image(systemName: state.symbol)
                .font(.system(size: 30))
                .foregroundStyle(state.color)

            VStack(alignment: .leading, spacing: 3) {
                Text(state.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Group {
                    if let ends = context.state.breakEnds, state == .onBreak {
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

private func slouchText(_ count: Int) -> String {
    count == 1 ? "1 slouch" : "\(count) slouches"
}
