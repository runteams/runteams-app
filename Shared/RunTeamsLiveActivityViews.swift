import SwiftUI

struct RunTeamsLiveActivityPosition: Identifiable, Hashable {
    let id: String
    let name: String
    let pipeline: String
    var taskCount: Int
    var status: String
}

struct RunTeamsLiveActivityLockScreenView: View {
    let state: RunTeamsActivityAttributes.ContentState
    let displayItems: [RunTeamsActivityDisplayItem]

    var body: some View {
        let positions = RunTeamsLiveActivityPosition.aggregate(displayItems)
        let detailsUnavailable = displayItems.isEmpty && !state.items.isEmpty
        ViewThatFits(in: .vertical) {
            layout(positions: positions, limit: 6, detailsUnavailable: detailsUnavailable)
            layout(positions: positions, limit: 4, detailsUnavailable: detailsUnavailable)
            layout(positions: positions, limit: 2, detailsUnavailable: detailsUnavailable)
            layout(positions: positions, limit: 1, detailsUnavailable: detailsUnavailable)
        }
        .frame(maxHeight: 160, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(MobileLocalization.live("live.accessibility.header", "RunTeams，%@", headerLabel(positions, detailsUnavailable: detailsUnavailable)))
    }

    private func layout(
        positions: [RunTeamsLiveActivityPosition],
        limit: Int,
        detailsUnavailable: Bool
    ) -> some View {
        let visiblePositions = Array(positions.prefix(limit))
        let visibleHeader = headerLabel(
            visiblePositions, detailsUnavailable: detailsUnavailable
        )
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RunTeamsSymbol()
                    .foregroundStyle(RunTeamsLiveActivityStyle.ink)
                    .frame(width: 26, height: 26)
                    .background(RunTeamsLiveActivityStyle.paper, in: RoundedRectangle(cornerRadius: 8))
                Text(MobileLocalization.live("live.overview.title", "RunTeams %@", visibleHeader))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RunTeamsLiveActivityStyle.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                Spacer(minLength: 4)
                if let status = visiblePositions.first?.status {
                    Image(systemName: RunTeamsLiveActivityStyle.itemIcon(status))
                        .font(.headline)
                        .foregroundStyle(RunTeamsLiveActivityStyle.tint(status))
                }
            }

            if visiblePositions.isEmpty {
                Text(detailsUnavailable ? MobileLocalization.live("live.overview.l007", "打开 App 完成加密同步") : MobileLocalization.live("live.overview.l008", "等待任务进入执行岗位"))
                    .font(.caption)
                    .foregroundStyle(RunTeamsLiveActivityStyle.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 6)],
                    alignment: .leading,
                    spacing: 6
                ) {
                    ForEach(visiblePositions) { position in
                        RunTeamsLiveActivityPositionCard(
                            position: position,
                            showsPipeline: visiblePositions.filter {
                                $0.name == position.name
                            }.count > 1
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func headerLabel(
        _ positions: [RunTeamsLiveActivityPosition],
        detailsUnavailable: Bool = false
    ) -> String {
        if detailsUnavailable { return MobileLocalization.live("live.overview.l009", "岗位详情待同步") }
        guard !positions.isEmpty else { return MobileLocalization.live("live.overview.l010", "暂无岗位工作中") }
        let taskCount = positions.reduce(0) { $0 + $1.taskCount }
        return MobileLocalization.live("live.overview.l011", "%lld 项 %lld 个岗位工作中", taskCount, positions.count)
    }
}

struct RunTeamsLiveActivityPositionCard: View {
    let position: RunTeamsLiveActivityPosition
    let showsPipeline: Bool

    var body: some View {
        let alert = RunTeamsLiveActivityStyle.isAlert(position.status)
        let tint = RunTeamsLiveActivityStyle.tint(position.status)
        return HStack(spacing: 9) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(position.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RunTeamsLiveActivityStyle.paper)
                    .lineLimit(1)
                if showsPipeline {
                    Text(position.pipeline)
                        .font(.caption2)
                        .foregroundStyle(RunTeamsLiveActivityStyle.sub)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(position.taskCount)")
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(alert ? RunTeamsLiveActivityStyle.ink : RunTeamsLiveActivityStyle.paper)
                .padding(.horizontal, 6)
                .frame(minWidth: 20, minHeight: 18)
                .background(alert ? tint : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(
            (alert ? tint.opacity(0.16) : Color.white.opacity(0.06)),
            in: RoundedRectangle(cornerRadius: 11)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(alert ? tint.opacity(0.4) : Color.white.opacity(0.06), lineWidth: 1)
        )
    }
}

struct RunTeamsLiveActivityCompactRow: View {
    let position: RunTeamsLiveActivityPosition

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: RunTeamsLiveActivityStyle.itemIcon(position.status))
                .foregroundStyle(RunTeamsLiveActivityStyle.tint(position.status))
            Text(position.name).lineLimit(1)
            Spacer(minLength: 4)
            Text("\(position.taskCount)")
                .monospacedDigit()
                .foregroundStyle(RunTeamsLiveActivityStyle.sub)
        }
        .font(.caption)
        .foregroundStyle(RunTeamsLiveActivityStyle.paper)
    }
}

struct RunTeamsLiveActivityStatusIcon: View {
    let state: RunTeamsActivityAttributes.ContentState

    var body: some View {
        Image(systemName: state.systemImage)
            .symbolEffect(.pulse, options: .repeating, isActive: state.status == "running")
            .foregroundStyle(RunTeamsLiveActivityStyle.tint(state.status))
    }
}

/// 暖编辑室系统的暗色变体（Live Activity 在锁屏深底上，与主 App 的 rt.css tokens 对齐）。
enum RunTeamsLiveActivityStyle {
    static let paper = Color(red: 0.953, green: 0.937, blue: 0.914)   // #F3EFE9 暖off-white
    static let ink = Color(red: 0.157, green: 0.145, blue: 0.129)     // #282623 暖墨（画在浅块上）
    static let sub = Color(red: 0.725, green: 0.698, blue: 0.655)     // 次要文字
    static let run = Color(red: 0.851, green: 0.627, blue: 0.290)     // #D9A04A 琥珀
    static let ok = Color(red: 0.294, green: 0.765, blue: 0.514)      // #4BC383 绿
    static let block = Color(red: 0.925, green: 0.478, blue: 0.439)   // #EC7A70 红

    static func itemIcon(_ status: String) -> String {
        switch status {
        case "completed": return "checkmark.circle.fill"
        case "failed", "cancelled": return "xmark.circle.fill"
        case "paused": return "pause.circle.fill"
        case "attention": return "exclamationmark.triangle.fill"
        default: return "circle.fill"
        }
    }

    static func tint(_ status: String) -> Color {
        switch status {
        case "paused", "attention": return run
        case "completed", "succeeded": return ok
        case "failed", "cancelled": return block
        default: return run
        }
    }

    static func isAlert(_ status: String) -> Bool {
        status == "attention" || status == "failed" || status == "cancelled"
    }
}

extension RunTeamsLiveActivityPosition {
    private static let workingStatuses = Set(["running", "pausing", "cancelling"])

    static func aggregate(
        _ items: [RunTeamsActivityDisplayItem]
    ) -> [RunTeamsLiveActivityPosition] {
        var positions: [RunTeamsLiveActivityPosition] = []
        var indexByKey: [String: Int] = [:]
        for item in items where workingStatuses.contains(item.status) {
            let isPosition = item.kind == "position"
            let key = isPosition ? item.id : "\(item.pipeline)\u{1f}\(item.stage)"
            if let index = indexByKey[key] {
                positions[index].taskCount += isPosition ? item.count : 1
                positions[index].status = preferredStatus(positions[index].status, item.status)
            } else {
                indexByKey[key] = positions.count
                positions.append(RunTeamsLiveActivityPosition(
                    id: key,
                    name: item.stage,
                    pipeline: item.pipeline,
                    taskCount: isPosition ? item.count : 1,
                    status: item.status
                ))
            }
        }
        return positions
    }

    private static func preferredStatus(_ first: String, _ second: String) -> String {
        let priority = ["cancelling": 0, "pausing": 1, "running": 2]
        return (priority[second] ?? 9) < (priority[first] ?? 9) ? second : first
    }
}
