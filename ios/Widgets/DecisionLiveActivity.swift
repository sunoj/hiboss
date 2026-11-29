// Live Activity for a pending decision: lock-screen card + Dynamic Island.
// Exports: DecisionLiveActivity widget configuration.
// Dependencies: ActivityKit, WidgetKit, SwiftUI, shared attributes + intent.

import ActivityKit
import SwiftUI
import WidgetKit

struct DecisionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DecisionActivityAttributes.self) { context in
            DecisionActivityCard(attributes: context.attributes, state: context.state)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .activityBackgroundTint(Color.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(DecisionActivityRoute.url(for: context.attributes.messageID))
        } dynamicIsland: { context in
            let state = context.state
            let tint = DecisionActivityPriority.color(state.priority)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    DecisionActivityCard(attributes: context.attributes, state: state)
                        .padding(.horizontal, 8)
                }
            } compactLeading: {
                if #available(iOS 27, *) {
                    DecisionIslandRegion(state: state, leading: true)
                } else { HiBossBrandIcon(size: 18) }
            } compactTrailing: {
                if #available(iOS 27, *) {
                    DecisionIslandRegion(state: state, leading: false)
                } else { DecisionActivityCompactStatus(state: state) }
            } minimal: {
                if #available(iOS 27, *) {
                    DecisionIslandRegion(state: state, leading: true, minimal: true)
                } else { DecisionActivityMinimalStatus(state: state) }
            }
            .keylineTint(tint)
            .widgetURL(DecisionActivityRoute.url(for: context.attributes.messageID))
        }
    }
}

@available(iOSApplicationExtension 27, *)
private struct DecisionIslandRegion: View {
    let state: DecisionActivityAttributes.ContentState
    let leading: Bool
    var minimal = false
    @Environment(\.isDynamicIslandLimitedInWidth) private var limited

    var body: some View {
        if limited {
            if leading { DecisionActivityBadge(state: state) }
        } else if minimal {
            DecisionActivityMinimalStatus(state: state)
        } else if leading {
            HiBossBrandIcon(size: 18)
        } else {
            DecisionActivityCompactStatus(state: state)
        }
    }
}
