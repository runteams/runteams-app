import SwiftUI

// MARK: - 复用组件

struct RTTaskRow: View {
    let state: TaskListState?
    let title: String
    var isTaskList = false
    var avatar: TaskAvatarReference?
    var pipeline = ""
    var project = ""
    var position = ""
    var timestamp = ""
    var summary = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if isTaskList {
                RTAvatarHeader(avatar: avatar) {
                    VStack(alignment: .leading, spacing: 4) {
                        titleLine
                        descriptionLine
                    }
                }
            } else {
                titleLine
                if !summary.isEmpty { descriptionLine }
            }
            if !pipeline.isEmpty || !project.isEmpty || !position.isEmpty {
                RTTaskTags(pipeline: pipeline, project: project, position: position, compact: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(RTTheme.card, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(RTTheme.line))
        .contentShape(RoundedRectangle(cornerRadius: 11))
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RTTheme.ink)
                .lineLimit(isTaskList ? 1 : (typeSize.isAccessibilitySize ? nil : 2))
            if let state {
                RTTaskStatusIcon(state: state)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                    .layoutPriority(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.map { "\(title)，\($0.title)" } ?? title)
    }

    private var descriptionLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(summary.isEmpty ? timestamp : summary)
                .font(.caption)
                .foregroundStyle(RTTheme.ink2)
                .lineLimit(1, reservesSpace: true)
            if !summary.isEmpty && !timestamp.isEmpty {
                Spacer(minLength: 0)
                Text(timestamp)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(RTTheme.ink2)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

}

// MARK: - 活动流（合并 待你处理 / 进行中 / 已完成）

struct ActivityView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    var openEvent: String? = nil
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable {
        case all, attention, running, done

        var title: String {
            switch self {
            case .all: return MobileLocalization.text("tasks.filter.l012", "全部")
            case .attention: return MobileLocalization.text("tasks.filter.l013", "待处理")
            case .running: return MobileLocalization.text("tasks.filter.l014", "进行中")
            case .done: return MobileLocalization.text("tasks.filter.l015", "已完成")
            }
        }

        var emptyTitle: String {
            switch self {
            case .all: return MobileLocalization.text("tasks.filter.l016", "暂无任务")
            case .attention: return MobileLocalization.text("tasks.filter.l017", "暂无待处理任务")
            case .running: return MobileLocalization.text("tasks.filter.l018", "暂无进行中的任务")
            case .done: return MobileLocalization.text("tasks.filter.l019", "暂无已完成的任务")
            }
        }
    }

    private var workflows: [WorkflowSummary] { model.snapshot?.workflows ?? [] }

    private func shows(_ state: TaskListState?) -> Bool {
        switch filter {
        case .all: return true
        case .attention: return state == .attention
        case .running: return state == .running || state == .ready
        case .done: return state == .completed
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            chips
            Group {
                if isEmpty {
                    RTCenteredState { emptyState }
                } else {
                    taskList
                }
            }
            .id(openEvent)
            .refreshable { await model.load() }
        }
        .background(RTTheme.page)
        .onChange(of: openEvent) { _, _ in filter = .all }
    }

    private var taskList: some View {
        ScrollView {
            LazyVStack(spacing: 9) {
                ForEach(TaskListState.allCases.filter { shows($0) }, id: \.self) { state in
                    runRows(workflows.filter { $0.listState == state }, state: state)
                }
                if filter == .all {
                    runRows(workflows.filter { $0.listState == nil }, state: nil)
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 28)
        }
    }

    private func runRows(_ runs: [WorkflowSummary], state: TaskListState?) -> some View {
        ForEach(runs) { run in
            RunDetailLink(workflowID: run.id) {
                RTTaskRow(
                    state: state,
                    title: run.taskTitle,
                    isTaskList: true,
                    avatar: run.primaryAvatar,
                    pipeline: run.pipelineName,
                    position: run.positionName,
                    timestamp: (run.updatedAt ?? run.finishedAt ?? run.startedAt).rtRelative,
                    summary: run.objective ?? ""
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var chips: some View {
        Group {
            if typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) { chip(.all); chip(.attention) }
                        HStack(spacing: 8) { chip(.running); chip(.done) }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Filter.allCases, id: \.self) { chip($0) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Filter.allCases, id: \.self) { chip($0) }
                    }
                    .padding(.horizontal, 22)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func chip(_ value: Filter) -> some View {
        let on = filter == value
        let count = value == .attention ? model.snapshot?.tasksNeedingAttention ?? 0
            : value == .running ? workflows.count(where: { $0.listState == .running || $0.listState == .ready }) : 0
        return Button {
            filter = value
        } label: {
            HStack(spacing: 6) {
                Text(value.title).font(.subheadline.weight(.medium))
                if count > 0 {
                    Text(count, format: .number).font(.caption2.monospacedDigit()).opacity(on ? 0.7 : 0.85)
                }
            }
            .foregroundStyle(on ? RTTheme.onInk : RTTheme.ink2)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background(on ? RTTheme.ink : RTTheme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Color.clear : RTTheme.line, lineWidth: 1))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var isEmpty: Bool { !workflows.contains { shows($0.listState) } }

    private var emptyState: some View {
        VStack(spacing: 14) {
            RTEmptyArtwork(illustration: .activity)
            Text(filter.emptyTitle)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(RTTheme.ink)
        }
    }

}
