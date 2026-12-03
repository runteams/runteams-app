import SwiftUI

struct PipelineBoardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedPipelineID: String?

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
                VStack(alignment: .leading, spacing: 0) {
                    boardHeader(pipeline).padding(.horizontal, 20)
                    if let notice = model.connectionNotice {
                        Label(notice, systemImage: "wifi.exclamationmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RTTheme.run)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(RTTheme.runWeak, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .padding(.horizontal, 20)
                            .padding(.bottom, 6)
                    }
                    if horizontalSizeClass == .regular {
                        horizontalBoard(pipeline)
                    } else {
                        verticalSpine(pipeline)
                    }
                }
                .background(RTTheme.page)
            } else {
                RTUnavailableState(
                    title: "还没有可查看的智能体团队",
                    message: "桌面端同步智能体团队后，会显示在这里。",
                    illustration: .teams
                )
            }
        }
        .navigationTitle("智能体团队")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ScreenToolbar() }
        .onAppear { selectFirstPipelineIfNeeded() }
        .onChange(of: pipelines.map(\.id)) { _, _ in selectFirstPipelineIfNeeded() }
        .refreshable { await model.load() }
    }

    private func boardHeader(_ pipeline: PipelineBoard) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Menu {
                Picker("智能体团队", selection: pipelineSelectionBinding) {
                    ForEach(pipelines) { item in
                        Text(item.name).tag(Optional(item.id))
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Text(pipeline.name)
                            .font(.system(size: 26, weight: .semibold))
                            .tracking(-0.5)
                            .foregroundStyle(RTTheme.ink)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(RTTheme.faint)
                    }
                    HStack(spacing: 8) {
                        Text(pipeline.revision).font(RTFont.mono(12)).foregroundStyle(RTTheme.ink2)
                        Circle().fill(RTTheme.faint).frame(width: 3, height: 3)
                        Text("\(pipeline.positions.count) 个岗位").font(.caption).foregroundStyle(RTTheme.sub)
                        Circle().fill(RTTheme.faint).frame(width: 3, height: 3)
                        Text("\(pipeline.taskCount) 项任务").font(.caption).foregroundStyle(RTTheme.sub)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 8)
            Image(systemName: "lock.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(RTTheme.ink2)
                .frame(width: 32, height: 32)
                .background(RTTheme.field, in: Circle())
                .accessibilityLabel("只读")
        }
        .padding(.top, 6)
        .padding(.bottom, 16)
    }

    private var pipelineSelectionBinding: Binding<String?> {
        Binding(
            get: { selectedPipeline?.id },
            set: { selectedPipelineID = $0 }
        )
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
                        pipeline: pipeline,
                        column: column,
                        isLast: column.id == pipeline.positions.last?.id
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
    }

    // iPad：横向多列看板
    private func horizontalBoard(_ pipeline: PipelineBoard) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(pipeline.positions) { column in
                    iPadColumn(pipeline, column)
                }
            }
            .padding(20)
        }
    }

    private func iPadColumn(_ pipeline: PipelineBoard, _ column: PipelinePosition) -> some View {
        let state = columnState(column)
        let fill: Color
        let stroke: Color
        switch state {
        case .needs: fill = RTTheme.block; stroke = RTTheme.block
        case .active: fill = RTTheme.run; stroke = RTTheme.run
        case .done: fill = RTTheme.ok; stroke = RTTheme.ok
        case .idle: fill = RTTheme.page; stroke = RTTheme.line2
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Circle().fill(fill).frame(width: 11, height: 11)
                    .overlay(Circle().strokeBorder(stroke, lineWidth: 2))
                Text(column.name)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(RTTheme.ink).lineLimit(1)
                if !column.employeeName.isEmpty {
                    Text(column.employeeName)
                        .font(.system(size: 12)).foregroundStyle(RTTheme.sub).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text("\(column.tasks.count)")
                    .font(RTFont.mono(11)).foregroundStyle(RTTheme.sub)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(RTTheme.field, in: Capsule())
                    .overlay(Capsule().strokeBorder(RTTheme.line, lineWidth: 1))
            }
            .padding(.horizontal, 2)
            if column.tasks.isEmpty {
                Text("空闲")
                    .font(.system(size: 12.5)).foregroundStyle(RTTheme.faint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            } else {
                ForEach(column.tasks) { card in
                    NavigationLink {
                        WorkflowTaskDetailView(pipelineID: pipeline.id, cardID: card.id)
                    } label: {
                        iPadCard(card)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(width: 290, alignment: .top)
    }

    private func iPadCard(_ card: WorkflowTask) -> some View {
        let needs = ["failed", "blocked", "needs_input", "waiting"].contains(card.status)
        return VStack(alignment: .leading, spacing: 10) {
            Text(card.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(RTTheme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Circle().fill(RTTheme.color(for: card.tone)).frame(width: 7, height: 7)
                if needs {
                    Text("需要你").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(RTTheme.block)
                } else {
                    Text(card.statusLabel).font(.system(size: 11.5)).foregroundStyle(RTTheme.sub)
                }
                Spacer(minLength: 4)
                Text(card.updatedAt.rtRelative).font(RTFont.mono(11)).foregroundStyle(RTTheme.faint)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(needs ? RTTheme.block : RTTheme.line, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func columnState(_ column: PipelinePosition) -> StageNodeState {
        if column.tasks.contains(where: { $0.tone == .failure }) { return .needs }
        if column.tasks.contains(where: { $0.tone == .running || $0.tone == .waiting }) { return .active }
        if !column.tasks.isEmpty && column.tasks.allSatisfy({ $0.tone == .success }) { return .done }
        return .idle
    }
}

// MARK: - 竖向阶段脊

private enum StageNodeState { case idle, active, needs, done }

private struct StageItemView: View {
    let pipeline: PipelineBoard
    let column: PipelinePosition
    let isLast: Bool

    private var nodeState: StageNodeState {
        if column.tasks.contains(where: { $0.tone == .failure }) { return .needs }
        if column.tasks.contains(where: { $0.tone == .running || $0.tone == .waiting }) { return .active }
        if !column.tasks.isEmpty && column.tasks.allSatisfy({ $0.tone == .success }) { return .done }
        return .idle
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            gutter
            VStack(alignment: .leading, spacing: 8) {
                stageHead
                if column.tasks.isEmpty {
                    Text("空闲")
                        .font(.system(size: 12.5))
                        .foregroundStyle(RTTheme.faint)
                        .padding(.vertical, 2)
                } else {
                    ForEach(column.tasks) { card in
                        NavigationLink {
                            WorkflowTaskDetailView(pipelineID: pipeline.id, cardID: card.id)
                        } label: {
                            stageCard(card)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.bottom, 16)
        }
    }

    private var gutter: some View {
        ZStack(alignment: .top) {
            if !isLast {
                RoundedRectangle(cornerRadius: 1)
                    .fill(RTTheme.line2)
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
            node.padding(.top, 5)
        }
        .frame(width: 16)
    }

    private var node: some View {
        let (fill, stroke, halo): (Color, Color, Color) = {
            switch nodeState {
            case .needs: return (RTTheme.block, RTTheme.block, RTTheme.blockWeak)
            case .active: return (RTTheme.run, RTTheme.run, RTTheme.runWeak)
            case .done: return (RTTheme.ok, RTTheme.ok, .clear)
            case .idle: return (RTTheme.page, RTTheme.line2, .clear)
            }
        }()
        return Circle()
            .fill(fill)
            .frame(width: 14, height: 14)
            .overlay(Circle().strokeBorder(stroke, lineWidth: 2))
            .background(Circle().fill(halo).frame(width: 24, height: 24))
    }

    private var stageHead: some View {
        HStack(spacing: 9) {
            Text(column.name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(RTTheme.ink)
                .lineLimit(1)
            if !column.employeeName.isEmpty {
                Text(column.employeeName)
                    .font(.system(size: 12.5))
                    .foregroundStyle(RTTheme.sub)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text("\(column.tasks.count)")
                .font(RTFont.mono(11))
                .foregroundStyle(RTTheme.sub)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(RTTheme.field, in: Capsule())
                .overlay(Capsule().strokeBorder(RTTheme.line, lineWidth: 1))
        }
        .frame(height: 26)
    }

    private func stageCard(_ card: WorkflowTask) -> some View {
        let needs = ["failed", "blocked", "needs_input", "waiting"].contains(card.status)
        return HStack(spacing: 10) {
            Circle().fill(RTTheme.color(for: card.tone)).frame(width: 7, height: 7)
            Text(card.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(RTTheme.ink)
                .lineLimit(1)
            Spacer(minLength: 6)
            if needs {
                Text("需要你")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(RTTheme.block)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RTTheme.blockWeak, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Text(card.statusLabel)
                    .font(RTFont.mono(11))
                    .foregroundStyle(RTTheme.faint)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(needs ? RTTheme.block : RTTheme.line, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct WorkflowTaskDetailView: View {
    @EnvironmentObject private var model: AppModel
    let pipelineID: String
    let cardID: String
    @State private var openedDocument: TaskDocument?

    private var location: CardLocation? {
        guard let pipeline = model.snapshot?.pipelines.first(where: { $0.id == pipelineID }) else {
            return nil
        }
        for column in pipeline.positions {
            if let card = column.tasks.first(where: { $0.id == cardID }) {
                return CardLocation(pipelineName: pipeline.name, column: column, card: card)
            }
        }
        return nil
    }

    var body: some View {
        if model.isDemoMode {
            cardDetail
        } else {
            RunDetailView(workflowID: cardID)
        }
    }

    private var cardDetail: some View {
        Group {
            if let location {
                detail(location)
            } else {
                RTUnavailableState(
                    title: "卡片已不可用",
                    message: "卡片可能已在桌面端删除或超出移动快照范围。",
                    illustration: .missingAsset
                )
            }
        }
        .background(RTTheme.page)
        .navigationTitle("卡片记录")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $openedDocument) { document in
            DocumentReaderView(document: document)
                .environmentObject(model)
        }
    }

    private func detail(_ location: CardLocation) -> some View {
        let pipelineName = location.pipelineName
        let column = location.column
        let card = location.card
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(card.title)
                    .font(.system(size: 26, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(RTTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .padding(.bottom, 12)

                HStack(spacing: 8) {
                    detailPill(column.employeeName, tone: nil)
                    detailPill(card.statusLabel, tone: card.tone)
                    detailPill(pipelineName, tone: nil)
                }

                if !card.summary.isEmpty {
                    Text(card.summary)
                        .font(.system(size: 14.5))
                        .foregroundStyle(RTTheme.sub)
                        .lineSpacing(2)
                        .padding(.top, 16)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let documents = card.documents, !documents.isEmpty {
                    TaskDocumentSection(documents: documents, opened: $openedDocument)
                } else if card.artifactCount > 0 {
                    RTSectionLabel(text: "交付产物 \(card.artifactCount)")
                    HStack(spacing: 12) {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 18, weight: .regular))
                            .foregroundStyle(RTTheme.ink2)
                            .frame(width: 38, height: 38)
                            .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(card.artifactCount) 个交付产物")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(RTTheme.ink)
                            Text("在桌面端查看完整内容")
                                .font(RTFont.mono(11.5))
                                .foregroundStyle(RTTheme.sub)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 13)
                    .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(RTTheme.line, lineWidth: 1))
                }

                if !card.records.isEmpty {
                    RTSectionLabel(text: "工作记录")
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(card.records) { record in
                            WorkRecordRow(record: record, isLast: record.id == card.records.last?.id)
                        }
                    }
                }

                HStack(spacing: 7) {
                    Image(systemName: "lock.shield").font(.system(size: 12))
                    Text("移动端仅同步脱敏记录，不可编辑。").font(.caption2)
                }
                .foregroundStyle(RTTheme.faint)
                .padding(.top, 22)
            }
            .frame(maxWidth: 780, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
    }

    private func detailPill(_ text: String, tone: StatusTone?) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(tone != nil ? RTTheme.color(for: tone!) : RTTheme.ink2)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(tone != nil ? RTTheme.weak(for: tone!) : RTTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(tone != nil ? Color.clear : RTTheme.line, lineWidth: 1))
    }
}

private struct CardLocation {
    let pipelineName: String
    let column: PipelinePosition
    let card: WorkflowTask
}

private struct WorkRecordRow: View {
    let record: EmployeeWorkRecord
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            ZStack(alignment: .top) {
                if !isLast {
                    Rectangle().fill(RTTheme.line).frame(width: 2).frame(maxHeight: .infinity)
                }
                Circle()
                    .fill(nodeColor.0)
                    .frame(width: 11, height: 11)
                    .overlay(Circle().strokeBorder(nodeColor.1, lineWidth: 2))
                    .padding(.top, 2)
            }
            .frame(width: 11)

            VStack(alignment: .leading, spacing: 3) {
                Text(record.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(RTTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                (Text(record.detail.isEmpty ? "\(record.positionName) \(record.employeeName)" : record.detail)
                    + Text(" ") .foregroundColor(RTTheme.faint)
                    + Text(record.timestamp.rtRelative).font(RTFont.mono(12)))
                    .font(.system(size: 12))
                    .foregroundStyle(RTTheme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
        }
        .padding(.bottom, 18)
    }

    private var nodeColor: (Color, Color) {
        switch record.kind {
        case "delivery": return (RTTheme.ok, RTTheme.ok)
        case "warning": return (RTTheme.run, RTTheme.run)
        case "decision": return (RTTheme.ink2, RTTheme.ink2)
        default: return (RTTheme.panel, RTTheme.line2)
        }
    }
}
