import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RunTeamsLiveActivityBundle: WidgetBundle {
    var body: some Widget { RunTeamsLiveActivityWidget() }
}

struct RunTeamsLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunTeamsActivityAttributes.self) { context in
            RunTeamsLiveActivityLockScreenView(
                state: context.state,
                displayItems: items(context)
            )
                .activityBackgroundTint(Color(red: 0.07, green: 0.08, blue: 0.10))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(context.attributes.deepLink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RunTeamsSymbol()
                        .frame(width: 26, height: 26)
                        .foregroundStyle(.cyan)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RunTeamsLiveActivityStatusIcon(state: context.state).font(.title3)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(positionLabel(context))
                        .font(.headline)
                        .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(positions(context).prefix(2))) { position in
                            RunTeamsLiveActivityCompactRow(position: position)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                RunTeamsSymbol()
                    .frame(width: 22, height: 22)
                    .foregroundStyle(.cyan)
            } compactTrailing: {
                HStack(spacing: 3) {
                    RunTeamsLiveActivityStatusIcon(state: context.state)
                    Text("\(max(1, positions(context).count))")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                }
            } minimal: {
                RunTeamsLiveActivityStatusIcon(state: context.state)
            }
            .widgetURL(context.attributes.deepLink)
            .keylineTint(.cyan)
        }
    }

    private func items(
        _ context: ActivityViewContext<RunTeamsActivityAttributes>
    ) -> [RunTeamsActivityDisplayItem] {
        context.state.displayItems(hostId: context.attributes.hostId)
    }

    private func positions(
        _ context: ActivityViewContext<RunTeamsActivityAttributes>
    ) -> [RunTeamsLiveActivityPosition] {
        RunTeamsLiveActivityPosition.aggregate(items(context))
    }

    private func positionLabel(
        _ context: ActivityViewContext<RunTeamsActivityAttributes>
    ) -> String {
        let values = positions(context)
        let taskCount = values.reduce(0) { $0 + $1.taskCount }
        if values.isEmpty && !context.state.items.isEmpty { return MobileLocalization.text("live.island.l020", "岗位详情待同步") }
        return values.isEmpty ? MobileLocalization.text("live.island.l021", "暂无岗位工作中") : MobileLocalization.text("live.island.l022", "%lld 项 %lld 个岗位", taskCount, values.count)
    }

}
