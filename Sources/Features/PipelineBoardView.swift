import SwiftUI
import UIKit

struct PipelineBoardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.pushRunDetail) private var pushRunDetail
    @State private var selectedPipelineID: String?
    @State private var showsPipelinePicker = false

    private var pipelines: [PipelineBoard] {
        model.snapshot?.pipelines ?? []
    }

    private var selectedPipeline: PipelineBoard? {
        if let selectedPipelineID,
           let pipeline = pipelines.first(where: { $0.id == selectedPipelineID }) {
            return pipeline
        }
        return pipelines.first
    }

    var body: some View {
        Group {
            if let pipeline = selectedPipeline {
                GeometryReader { geometry in
                    VStack(alignment: .leading, spacing: 0) {
                        boardHeader(pipeline, availableSize: geometry.size).padding(.horizontal, 20)
                        if pipeline.positions.isEmpty {
                            RTUnavailableState(title: MobileLocalization.text("board.l047", "暂无任务"), illustration: .activity)
                        } else if horizontalSizeClass == .regular {
                            horizontalBoard(pipeline)
                        } else {
                            verticalSpine(pipeline)
                        }
                    }
                }
            } else {
                RTUnavailableState(
                    title: MobileLocalization.text("board.l048", "暂无可查看的团队"),
                    illustration: .teams
                )
            }
        }
        .background(RTTheme.page)
        .toolbar {
            if pushRunDetail == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(MobileLocalization.text("board.l049", "刷新"), systemImage: "arrow.clockwise") {
                        Task { await model.load() }
                    }
                    .labelStyle(.iconOnly)
                    .disabled(model.isLoading || !model.hasMobileAppAccess)
                }
            }
        }
        .onAppear { selectFirstPipelineIfNeeded() }
        .onChange(of: pipelines.map(\.id)) { _, _ in selectFirstPipelineIfNeeded() }
        .refreshable { await model.load() }
    }

    private func boardHeader(_ pipeline: PipelineBoard, availableSize: CGSize) -> some View {
        Button {
            showsPipelinePicker = true
        } label: {
            HStack(spacing: 9) {
                RTTaskAvatar(reference: pipeline.avatar, fallbackSymbol: "square.2.layers.3d", size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(pipeline.name)
                            .font(.title2.weight(.semibold))
                            .tracking(-0.5)
                            .foregroundStyle(RTTheme.ink)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(RTTheme.sub)
                    }
                    employeeSummary(pipeline)
                }
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(MobileLocalization.text("board.l050", "切换团队"))
        .popover(isPresented: $showsPipelinePicker, arrowEdge: .top) {
            PipelinePicker(pipelines: pipelines, selectedID: pipeline.id, availableSize: availableSize) { id in
                selectedPipelineID = id
                showsPipelinePicker = false
            }
            .presentationCompactAdaptation(.popover)
        }
        .padding(.top, 6)
        .padding(.bottom, 16)
    }

    private func employeeSummary(_ pipeline: PipelineBoard) -> some View {
        let employees = pipeline.employees
        return HStack(spacing: 6) {
            if !employees.isEmpty {
                HStack(spacing: -10) {
                    ForEach(Array(employees.prefix(3).enumerated()), id: \.element.id) { index, employee in
                        RTTaskAvatar(reference: employee.avatar, fallbackSymbol: "person.fill", size: 16)
                            .padding(1)
                            .background(RTTheme.page, in: Circle())
                            .zIndex(-Double(index))
                    }
                }
                .accessibilityHidden(true)
            }
            Text(MobileLocalization.text("board.l051", "%lld 名员工，%lld 项任务", employees.count, pipeline.taskCount))
                .font(.caption)
                .foregroundStyle(RTTheme.sub)
                .lineLimit(1)
        }
    }

    private func selectFirstPipelineIfNeeded() {
        guard !pipelines.isEmpty else {
            selectedPipelineID = nil
            return
        }
        if !pipelines.contains(where: { $0.id == selectedPipelineID }) {
            selectedPipelineID = pipelines[0].id
        }
    }

    // 手机：竖向阶段脊
    private func verticalSpine(_ pipeline: PipelineBoard) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(pipeline.positions) { column in
                    StageItemView(
                        position: column,
                        isLast: column.id == pipeline.positions.last?.id
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
    }

    private func horizontalBoard(_ pipeline: PipelineBoard) -> some View {
        ScrollView([.horizontal, .vertical]) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(pipeline.positions) { position in
                    VStack(alignment: .leading, spacing: 8) {
                        BoardPositionTitle(position: position)
                        BoardPositionCards(position: position)
                    }
                    .frame(width: 214, alignment: .leading)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }
}

private struct PipelinePicker: View {
    let pipelines: [PipelineBoard]
    let selectedID: String
    let availableSize: CGSize
    let onSelect: (String) -> Void

    private let horizontalInset: CGFloat = 14
    private let checkWidth: CGFloat = 15
    private let rowSpacing: CGFloat = 9

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }
        }
        .frame(width: menuWidth)
        .frame(maxHeight: availableSize.height * 0.65)
    }

    private var menuWidth: CGFloat {
        let font = UIFont.preferredFont(forTextStyle: .body)
        let labelWidth = pipelines.map {
            ($0.name as NSString).size(withAttributes: [.font: font]).width
        }.max() ?? 0
        let idealWidth = ceil(labelWidth) + 2 * horizontalInset + checkWidth + rowSpacing
        return min(idealWidth, 420, max(0, availableSize.width - 32))
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(pipelines) { pipeline in
                let selected = pipeline.id == selectedID
                Button {
                    onSelect(pipeline.id)
                } label: {
                    HStack(spacing: rowSpacing) {
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: checkWidth)
                            .opacity(selected ? 1 : 0)
                            .accessibilityHidden(true)
                        Text(pipeline.name)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .foregroundStyle(RTTheme.ink)
                    .padding(.horizontal, horizontalInset)
                    .padding(.vertical, 8)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                if pipeline.id != pipelines.last?.id {
                    Divider()
                }
            }
        }
        .padding(.vertical, 5)
    }
}

private struct StageItemView: View {
    let position: PipelinePosition
    let isLast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BoardPositionTitle(position: position)
            BoardPositionCards(position: position)
                .padding(.leading, 20)
        }
        .padding(.bottom, isLast ? 0 : 16)
        .background(alignment: .topLeading) {
            if !isLast {
                GeometryReader { geometry in
                    Rectangle()
                        .fill(RTTheme.line2)
                        .frame(width: 1, height: geometry.size.height)
                        .offset(x: 5.5, y: 14)
                }
            }
        }
    }
}

private struct BoardPositionTitle: View {
    let position: PipelinePosition

    private var status: StatusTone {
        if position.tasks.contains(where: { $0.tone == .failure }) { return .failure }
        if position.tasks.contains(where: { $0.tone == .running || $0.tone == .waiting }) { return .running }
        if !position.tasks.isEmpty && position.tasks.allSatisfy({ $0.tone == .success }) { return .success }
        return .neutral
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(status == .neutral ? RTTheme.faint : RTTheme.color(for: status))
                .frame(width: 9, height: 9)
                .frame(width: 12, height: 28)
                .accessibilityHidden(true)
            RTTaskAvatar(reference: position.avatar, fallbackSymbol: "person.fill", size: 26)
            Text(position.displayName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RTTheme.ink)
                .frame(minHeight: 28, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct BoardPositionCards: View {
    @EnvironmentObject private var model: AppModel
    let position: PipelinePosition

    var body: some View {
        if position.tasks.isEmpty {
            Text(MobileLocalization.text("board.l052", "暂无任务"))
                .font(.caption)
                .foregroundStyle(RTTheme.sub)
                .padding(.leading, 4)
        } else {
            ForEach(position.tasks) { card in
                let state = card.status == "cancelled" ? nil : (
                    model.snapshot?.workflows.first { $0.id == card.id }?.listState ?? TaskListState(status: card.status)
                )
                RunDetailLink(workflowID: card.id) {
                    RTTaskRow(state: state, title: card.title,
                              project: card.projectName ?? "", summary: card.summary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
