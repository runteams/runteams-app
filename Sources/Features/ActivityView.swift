import SwiftUI

// MARK: - 复用组件

/// 统一的活动行：状态点 + 标题 + 岗位/状态 + 时间。
struct RTTaskRow: View {
    let tone: StatusTone
    let title: String
    let subtitle: String
    let trailing: String

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if tone == .running || tone == .waiting || tone == .failure {
                    Circle().fill(RTTheme.weak(for: tone)).frame(width: 14, height: 14)
                }
                Circle().fill(RTTheme.color(for: tone)).frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(RTTheme.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(RTTheme.sub)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(trailing)
                .font(RTFont.mono(12))
                .foregroundStyle(RTTheme.faint)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(RTTheme.line, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct RTSectionLabel: View {
    let text: String
    var tone: Color = RTTheme.faint
    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .tracking(0.7)
            .foregroundStyle(tone)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
            .padding(.top, 22)
            .padding(.bottom, 10)
    }
}

// MARK: - 活动流（合并 待你处理 / 进行中 / 已完成）

struct ActivityView: View {
    @EnvironmentObject private var model: AppModel
    var openEvent: String? = nil
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable {
        case all, attention, running, done

        var emptyTitle: String {
            switch self {
            case .all: return "暂无任务"
            case .attention: return "暂无待处理事项"
            case .running: return "暂无进行中的任务"
            case .done: return "暂无已结束的任务"
            }
        }
    }

    private var interventions: [Intervention] { model.snapshot?.interventions ?? [] }
    private var activeWorkflows: [WorkflowSummary] { model.snapshot?.activeWorkflows ?? [] }
    private var pausedRuns: [WorkflowSummary] { model.snapshot?.workflows.filter { $0.status == "paused" } ?? [] }
    private var doneRuns: [WorkflowSummary] { model.snapshot?.recentWorkflows ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            header
            chips
            ScrollView {
                LazyVStack(spacing: 9) {
                    if showAttention, !interventions.isEmpty {
                        if filter == .all { RTSectionLabel(text: "待你处理", tone: RTTheme.block) }
                        ForEach(interventions) { item in
                            NavigationLink(value: item) {
                                PendingTaskCard(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if showRunning, !activeWorkflows.isEmpty {
                        if filter == .all { RTSectionLabel(text: "进行中") }
                        runRows(activeWorkflows)
                    }
                    if filter == .all, !pausedRuns.isEmpty {
                        RTSectionLabel(text: "已暂停")
                        runRows(pausedRuns)
                    }
                    if showDone, !doneRuns.isEmpty {
                        if filter == .all { RTSectionLabel(text: "已结束") }
                        runRows(doneRuns)
                    }
                    if isEmpty {
                        emptyState
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 28)
            }
            .id(openEvent)
            .refreshable { await model.load() }
        }
        .background(RTTheme.page)
        .onChange(of: openEvent) { _, _ in filter = .all }
        .navigationTitle("任务")
        .navigationBarHidden(true)
        .navigationDestination(for: Intervention.self) { InterventionDetailView(intervention: $0) }
        .navigationDestination(for: WorkflowSummary.self) { RunDetailView(workflowID: $0.id) }
    }

    private func runRows(_ runs: [WorkflowSummary]) -> some View {
        ForEach(runs) { run in
            NavigationLink(value: run) {
                RTTaskRow(
                    tone: run.tone,
                    title: run.taskTitle,
                    subtitle: "\(run.employeeName) \(run.statusLabel)",
                    trailing: (run.finishedAt ?? run.startedAt).rtRelative
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var header: some View {
        HStack {
            BrandMark(size: 28)
            Text("任务")
                .font(.system(size: 26, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(RTTheme.ink)
            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("全部", .all, count: nil, dot: false)
                chip("待你处理", .attention, count: interventions.count, dot: true)
                chip("进行中", .running, count: activeWorkflows.count, dot: false)
                chip("已结束", .done, count: nil, dot: false)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 8)
        }
    }

    private func chip(_ label: String, _ value: Filter, count: Int?, dot: Bool) -> some View {
        let on = filter == value
        return Button {
            filter = value
        } label: {
            HStack(spacing: 6) {
                if dot, !on { Circle().fill(RTTheme.block).frame(width: 6, height: 6) }
                Text(label).font(.system(size: 13.5, weight: .medium))
                if let count, count > 0 {
                    Text("\(count)").font(RTFont.mono(11.5)).opacity(0.7)
                }
            }
            .foregroundStyle(on ? RTTheme.onInk : RTTheme.ink2)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(on ? RTTheme.ink : RTTheme.panel, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Color.clear : RTTheme.line2, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var showAttention: Bool { filter == .all || filter == .attention }
    private var showRunning: Bool { filter == .all || filter == .running }
    private var showDone: Bool { filter == .all || filter == .done }

    private var isEmpty: Bool {
        let a = showAttention && !interventions.isEmpty
        let r = showRunning && !activeWorkflows.isEmpty
        let d = showDone && !doneRuns.isEmpty
        return !(a || r || d || (filter == .all && !pausedRuns.isEmpty))
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            RTEmptyArtwork(illustration: .activity)
            Text(filter.emptyTitle)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(RTTheme.ink)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

}

private struct PendingTaskCard: View {
    let item: Intervention

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(RTTheme.block).frame(width: 3)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    HStack(spacing: 8) {
                        Circle().fill(RTTheme.block).frame(width: 8, height: 8)
                            .padding(4).background(Circle().fill(RTTheme.blockWeak))
                        Text("\(item.positionName) \(item.title)".uppercased())
                            .font(.caption2.weight(.semibold))
                            .tracking(0.5)
                            .foregroundStyle(RTTheme.block)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RTTheme.onInk)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(RTTheme.ink))
                }
                Text(item.taskTitle)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(RTTheme.ink)
                    .lineLimit(2)
                if !item.reason.isEmpty {
                    Text(item.reason)
                        .font(.system(size: 13.5))
                        .foregroundStyle(RTTheme.ink2)
                        .lineLimit(2)
                }
            }
            .padding(16)
        }
        .multilineTextAlignment(.leading)
        .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(RTTheme.block, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
