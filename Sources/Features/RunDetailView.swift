import SwiftUI

extension EnvironmentValues {
    @Entry var pushRunDetail: ((String) -> Void)? = nil
}

struct RunDetailLink<Label: View>: View {
    @Environment(\.pushRunDetail) private var pushRunDetail
    let workflowID: String
    @ViewBuilder let label: () -> Label

    var body: some View {
        if let pushRunDetail {
            Button { pushRunDetail(workflowID) } label: { label() }
        } else {
            NavigationLink(value: workflowID, label: label)
        }
    }
}

struct RunDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var typeSize
    let workflowID: String
    @State private var showingAllEvents = false
    @State private var openedDocument: TaskDocument?
    @State private var requestedControl: DesktopTaskControl?
    @State private var controlNotice: String?
    @State private var taskPanel: MobileTaskPanel?
    @State private var earlierExecutions: [TaskExecutionSummary] = []
    @State private var hasEarlierExecutions = false
    @State private var showingEarlierExecutions = false
    @State private var loadingHistory = false
    @State private var historyError: String?

    private var run: WorkflowSummary? {
        model.snapshot?.workflows.first(where: { $0.id == workflowID })
    }

    private func currentResult(_ run: WorkflowSummary) -> String? {
        if let result = taskPanel?.currentResult { return result }
        guard run.taskPanelAvailable == true, let decision = run.decision,
              decision.kind == "respond", !decision.context.isEmpty else { return nil }
        return decision.context
    }

    var body: some View {
        Group {
            if let run {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        runHeader(run)
                        if run.decision == nil, run.status == "blocked", run.taskControl?.action == nil || !model.canAnswerDesktop {
                            Label("请在电脑上处理", systemImage: "lock")
                                .font(.footnote)
                                .foregroundStyle(RTTheme.sub)
                        }
                        if let decision = run.decision {
                            DesktopDecisionForm(
                                workflow: run.id,
                                form: decision,
                                presentedResult: currentResult(run)
                            )
                            .id(decision.token)
                        }
                        if let documents = run.documents, !documents.isEmpty {
                            TaskDrawerSection("交付物", count: max(run.artifactCount, documents.count)) {
                                TaskDocumentList(documents: documents, count: run.artifactCount, workflow: run.id, opened: $openedDocument)
                            }
                        }
                        if run.taskPanelAvailable == true {
                            if let taskPanel, !taskPanel.history.isEmpty {
                                executionHistory(taskPanel.history + earlierExecutions, supportsDetails: true)
                            } else if let historyError, taskPanel == nil {
                                Button("重新读取任务详情") { Task { await refreshTaskPanel() } }
                                    .font(.footnote).tint(RTTheme.ink2)
                                    .accessibilityHint(historyError)
                            }
                        } else if let executions = run.executions {
                            if !executions.isEmpty { executionHistory(executions, supportsDetails: false) }
                        } else if !run.events.isEmpty {
                            timeline(run.events)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(RTTheme.page)
                .task(id: run.updatedAt) {
                    if run.taskPanelAvailable == true { await refreshTaskPanel() }
                }
            } else {
                RTUnavailableState(title: "任务记录已不可用", illustration: .run)
                    .background(RTTheme.page)
            }
        }
        .sheet(item: $openedDocument) { DocumentReaderView(document: $0).environmentObject(model) }
        .navigationTitle("任务详情")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(false)
        .toolbarBackground(RTTheme.page, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .onChange(of: run?.taskControl) { _, _ in requestedControl = nil }
    }

    private func runHeader(_ run: WorkflowSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TaskDetailHeader(
                title: run.taskTitle, avatar: run.primaryAvatar
            )
            if let objective = run.objective, !objective.isEmpty, objective != run.taskTitle {
                taskProse(objective)
            }
            if let progress = run.progress {
                ProgressView(value: progress) {
                    Text("任务进度")
                } currentValueLabel: {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                }
                .font(.footnote)
                .tint(RTTheme.color(for: run.tone))
                .padding(.top, 4)
            }
            if let text = taskPanel?.stopReason {
                Text(text).font(.subheadline).foregroundStyle(RTTheme.ink2).textSelection(.enabled)
            }
            if let result = currentResult(run) {
                executionResult(result, execution: taskPanel?.currentExecution)
            }
            statusFooter(run)
            if let controlNotice {
                Text(controlNotice).font(.footnote).foregroundStyle(RTTheme.block)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RTTheme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(RTTheme.line))
    }

    @ViewBuilder
    private func executionResult(_ result: String, execution: TaskExecutionSummary?) -> some View {
        if let execution {
            Button { openedDocument = execution.document(workflow: workflowID) } label: {
                resultText(result)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("打开执行详情")
        } else {
            resultText(result).textSelection(.enabled)
        }
    }

    private func resultText(_ result: String) -> some View {
        taskProse(result)
            .padding(.leading, 10)
            .overlay(alignment: .leading) { Rectangle().fill(RTTheme.line2).frame(width: 2) }
    }

    private func taskProse(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                MarkdownBlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusFooter(_ run: WorkflowSummary) -> some View {
        let tags = RTTaskTags(status: run.status, statusLabel: run.statusLabel,
                             project: run.projectName ?? "", position: run.positionName,
                             employeeAvatar: run.pipelineAvatar == nil ? nil : run.employeeAvatar?.onWorkflow(run.id),
                             showsStatus: false)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                tags.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                if showsTaskStatus(run) { taskControl(run).fixedSize(horizontal: true, vertical: false) }
            }
            VStack(alignment: .leading, spacing: 2) {
                tags
                if showsTaskStatus(run) { taskControl(run).frame(maxWidth: .infinity, alignment: .trailing) }
            }
        }
    }

    private func showsTaskStatus(_ run: WorkflowSummary) -> Bool {
        if run.isDiscardedPipelineTask { return false }
        if requestedControl != nil || run.taskControl?.phase != nil || run.taskControl?.action != nil { return true }
        if let hidden = taskPanel?.hidePassiveStatus { return !hidden }
        return run.taskPanelAvailable != true || run.decision?.kind != "respond"
    }

    @ViewBuilder
    private func taskControl(_ run: WorkflowSummary) -> some View {
        let status = run.taskControl?.action == .continueExecution && run.status == "needs_input"
            ? "interrupted" : run.status
        let label = status == run.status ? run.statusLabel : WorkflowSummary.label(for: status)
        if let requestedControl, let action = requestedControl.action {
            RTTaskStatusBadge(status: "transition", label: action.progressTitle, isPending: true)
                .frame(minHeight: 44)
        } else if let phase = run.taskControl?.phase {
            RTTaskStatusBadge(status: "transition", label: phase.title, isPending: true)
                .frame(minHeight: 44)
        } else if model.canAnswerDesktop, let control = run.taskControl, let action = control.action,
                  control.token != nil {
            Button {
                guard requestedControl == nil else { return }
                requestedControl = control
                controlNotice = nil
                Task { await submitControl(action, for: run) }
            } label: {
                RTTaskStatusBadge(status: status, label: label, actionIcon: action.icon)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(action.title + "任务")
            .accessibilityValue(label)
        } else {
            RTTaskStatusBadge(status: status, label: label)
                .frame(minHeight: 44)
        }
    }

    private func submitControl(_ action: DesktopTaskControl.Action, for run: WorkflowSummary) async {
        do {
            try await model.controlTask(action, run: run)
        } catch is CancellationError {
            requestedControl = nil
        } catch {
            requestedControl = nil
            controlNotice = error.localizedDescription
        }
    }

    private var localCalendar: Calendar {
        var result = calendar
        result.timeZone = timeZone
        return result
    }

    private func executionHistory(_ executions: [TaskExecutionSummary], supportsDetails: Bool) -> some View {
        let visible = showingEarlierExecutions ? executions : Array(executions.prefix(3))
        return TaskDrawerSection("执行记录") {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(visible) { execution in
                        if execution.id != visible.first?.id { Divider() }
                        if supportsDetails {
                            Button { openedDocument = execution.document(workflow: workflowID) } label: {
                                executionRow(execution).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            executionRow(execution)
                        }
                    }
                }
                .padding(12)
                .background(RTTheme.card, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(RTTheme.line))
                if executions.count > 3 || hasEarlierExecutions {
                    Button(showingEarlierExecutions ? "收起" : "查看全部") {
                        withAnimation(.easeInOut(duration: 0.2)) { showingEarlierExecutions.toggle() }
                    }
                    .font(.footnote.weight(.medium)).tint(RTTheme.ink2)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if showingEarlierExecutions && hasEarlierExecutions {
                    Button("加载更多") { Task { await loadEarlierExecutions(before: executions.last?.id) } }
                        .font(.footnote).tint(RTTheme.ink2).disabled(loadingHistory)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if let historyError {
                    Text(historyError).font(.footnote).foregroundStyle(RTTheme.sub)
                }
            }
        }
    }

    private func executionRow(_ execution: TaskExecutionSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(execution.title ?? execution.positionName ?? "任务执行")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                RTTaskStatusBadge(status: execution.status, label: execution.statusLabel, compact: true)
            }
            HStack(spacing: 8) {
                if let position = execution.positionName, execution.title != nil, position != execution.title {
                    Text(position)
                }
                Text(execution.updatedAt, format: .dateTime.month().day().hour().minute()).monospacedDigit()
            }
            .font(.caption).foregroundStyle(RTTheme.ink2)
            if let summary = execution.summary {
                Text(summary).font(.subheadline).foregroundStyle(RTTheme.ink2).lineLimit(2)
            }
        }
    }

    private func refreshTaskPanel() async {
        do {
            let panel = try await model.readTaskPanel(workflow: workflowID)
            guard !Task.isCancelled else { return }
            if taskPanel?.history.map(\.id) != panel.history.map(\.id) { earlierExecutions = [] }
            taskPanel = panel
            if earlierExecutions.isEmpty { hasEarlierExecutions = panel.hasMore }
            historyError = nil
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { historyError = error.localizedDescription }
        }
    }

    private func loadEarlierExecutions(before: String?) async {
        guard let before, !loadingHistory else { return }
        loadingHistory = true
        defer { loadingHistory = false }
        do {
            let page = try await model.readTaskPanel(workflow: workflowID, before: before)
            guard before == (earlierExecutions.last ?? taskPanel?.history.last)?.id else { return }
            earlierExecutions.append(contentsOf: page.history)
            hasEarlierExecutions = page.hasMore
            historyError = nil
        } catch {
            historyError = error.localizedDescription
        }
    }

    private func timeline(_ events: [WorkflowEvent]) -> some View {
        let visible = showingAllEvents ? events : Array(events.prefix(3))
        let days = WorkflowEventDay.group(visible, calendar: localCalendar)
        let records = VStack(alignment: .leading, spacing: 10) {
            ForEach(days) { day in
                Text(day.date, format: .dateTime.month().day())
                    .font(.caption).foregroundStyle(RTTheme.sub)
                    .accessibilityAddTraits(.isHeader)
                ForEach(day.events) { event in
                    timelineRow(event)
                }
            }
            if events.count > 3 {
                Button(showingAllEvents ? "收起较早活动" : "查看全部活动") {
                    showingAllEvents.toggle()
                }
                .font(.footnote.weight(.medium)).foregroundStyle(RTTheme.ink2)
                .frame(minHeight: 44)
            }
        }
        return TaskDrawerSection("历史活动", count: events.count) {
            records
                .padding(12)
                .background(RTTheme.card, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(RTTheme.line))
        }
    }

    private func timelineRow(_ event: WorkflowEvent) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return VStack(alignment: .leading, spacing: 4) {
            layout {
                Text(event.title).font(.subheadline.weight(.medium))
                    .foregroundStyle(RTTheme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(event.timestamp, format: .dateTime.hour().minute())
                    .font(.caption.monospacedDigit()).foregroundStyle(RTTheme.sub)
            }
            if !event.detail.isEmpty {
                Text(event.detail).font(.footnote).foregroundStyle(RTTheme.ink2)
            }
        }
    }

}

private struct TaskDetailHeader: View {
    let title: String
    let avatar: TaskAvatarReference?

    var body: some View {
        HStack(spacing: 10) {
            RTTaskAvatar(reference: avatar, fallbackSymbol: "square.2.layers.3d.fill", size: 38)
            Text(title)
                .font(.title3.weight(.semibold)).foregroundStyle(RTTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TaskDrawerSection<Content: View>: View {
    let title: String
    let count: Int?
    let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var arrowSize: CGFloat = 16
    @State private var expanded = true

    init(_ title: String, count: Int? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Text(title).font(.subheadline.weight(.semibold))
                    if let count {
                        Text(count, format: .number).font(.caption.monospacedDigit()).foregroundStyle(RTTheme.ink2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.medium)).foregroundStyle(RTTheme.ink2)
                        .frame(width: arrowSize, height: arrowSize)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(RTTheme.sectionHeader, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain).foregroundStyle(RTTheme.ink)
            .accessibilityLabel(Text(title))
            .accessibilityValue((expanded ? "已展开" : "已收起") + (count.map { "，\($0)项" } ?? ""))
            .accessibilityAddTraits(.isHeader)
            TaskSectionReveal(progress: expanded ? 1 : 0) {
                content.padding(.top, 8)
            }
            .clipped()
            .contentShape(Rectangle())
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
        }
    }
}

private struct TaskSectionReveal: Layout {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let size = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: size.height * progress)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

private struct DesktopDecisionForm: View {
    @EnvironmentObject private var model: AppModel
    let workflow: String
    let form: DesktopDecision
    let presentedResult: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice = ""
    @State private var topic = ""
    @State private var response = ""
    @State private var fields: [String: DecisionValue] = [:]
    @State private var notice = ""
    @State private var sending = false
    @State private var pending = false
    @State private var confirmed = false
    private var approval: Bool { form.kind == "decide" }
    private var selected: DesktopDecision.Option? { form.options.first { $0.label == choice } }
    private var requiresChoice: Bool { form.options.contains { $0.inputMode != nil } }
    private var requiresOptionText: Bool {
        ["text", "fields_and_text"].contains(selected?.inputMode ?? "")
    }
    private var showsTextField: Bool {
        form.kind != "resume_setup" && (approval || !requiresChoice || requiresOptionText)
    }
    private var visibleFields: [DesktopDecision.Field] {
        let keys = form.requiredFields + (selected?.configurationFields ?? [])
        return form.fields.filter { keys.contains($0.key) }
    }
    private var submitTitle: String {
        if let label = form.submitLabel { return label }
        if form.options.isEmpty { return "回复并继续" }
        if requiresChoice {
            if requiresOptionText || !visibleFields.isEmpty { return "补充后继续" }
        } else if form.configurationBefore == true {
            return "补充后继续"
        }
        return "确认并继续"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                if !form.question.isEmpty, form.question != presentedResult {
                    Text(form.question).font(.body.weight(.semibold)).lineSpacing(3)
                        .foregroundStyle(RTTheme.ink).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                if presentedResult == nil, !form.context.isEmpty, form.context != form.question {
                    contextText
                }
            }

            if !model.canAnswerDesktop || form.disabledReason != nil {
                Label(form.disabledReason ?? (approval ? "请在电脑上审批" : "请在电脑上处理"), systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(RTTheme.sub)
            } else if pending {
                Label("电脑尚未确认这次提交。", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(RTTheme.run)
                Button("检查处理结果") { submit("") }
                    .buttonStyle(DecisionButtonStyle(primary: false))
                    .disabled(sending)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else if !confirmed {
                decisionInputs
                    .disabled(sending)
            }
            if sending {
                ProgressView("等待电脑确认").font(.footnote)
            } else if !notice.isEmpty, !pending {
                Text(notice).font(.footnote).foregroundStyle(confirmed ? RTTheme.sub : RTTheme.block)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RTTheme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(RTTheme.line))
        .task { pending = await model.hasPendingAnswer(form.token) }
    }

    private var decisionInputs: some View {
        Group {
            let choices = approval ? form.topics : form.options
            if !choices.isEmpty {
                VStack(spacing: 8) {
                    ForEach(choices, id: \.label) { option in
                        choiceRow(option)
                    }
                }
            }
            ForEach(visibleFields, id: \.key) { field in fieldEditor(field) }
            if showsTextField {
                responseField
            }
            if approval {
                approvalButtons
            } else {
                Button {
                    submit(choice)
                } label: {
                    Text(submitTitle)
                }
                .buttonStyle(DecisionButtonStyle(primary: true))
                .disabled(!canSubmitDecision)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var responseField: some View {
        let prompt = selected?.responsePrompt ?? ""
        let label: String
        if approval {
            label = form.topics.isEmpty ? "决定说明" : "退回说明（选填）"
        } else if requiresOptionText {
            label = "填写说明"
        } else if form.options.isEmpty {
            label = "补充信息"
        } else {
            label = choice.isEmpty ? "输入自定义回答" : "补充说明（可选）"
        }
        return VStack(alignment: .leading, spacing: 6) {
            if !prompt.isEmpty {
                Text(prompt)
                    .font(.footnote)
                    .foregroundStyle(RTTheme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            TextField(label, text: $response, axis: .vertical)
                .lineLimit(2...8)
                .padding(12)
                .background(RTTheme.page, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(RTTheme.line2))
        }
    }

    private var approvalButtons: some View {
        let compact = form.options.count == 2 && !typeSize.isAccessibilitySize &&
            form.options.allSatisfy { $0.label.count <= 8 && ($0.description ?? "").isEmpty && $0.recommended != true }
        let layout = compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 8))
        return layout {
            ForEach(form.options, id: \.label) { option in
                Button { submit(option.decision ?? "") } label: {
                    optionText(option).frame(maxWidth: .infinity)
                }
                .buttonStyle(DecisionButtonStyle(primary: option.decision == "approved"))
                .disabled(option.decision == "approved" && !form.topics.isEmpty && topic.isEmpty)
            }
        }
    }

    private var canSubmitDecision: Bool {
        guard !requiresChoice || selected != nil else { return false }
        let hasText = !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if requiresOptionText && !hasText { return false }
        return form.kind == "resume_setup" || hasText || !choice.isEmpty || !visibleFields.isEmpty
    }

    private var contextText: some View {
        Text(form.context).font(.subheadline).lineSpacing(3)
            .foregroundStyle(RTTheme.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }

    private func choiceRow(_ option: DesktopDecision.Option) -> some View {
        let isSelected = approval ? topic == option.decision : choice == option.label
        return Button {
            if approval { topic = option.decision ?? "" } else { choice = option.label }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? RTTheme.ink : RTTheme.sub)
                    .accessibilityHidden(true)
                optionText(option)
            }
            .foregroundStyle(RTTheme.ink)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 44)
            .background(isSelected ? RTTheme.card : RTTheme.page, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isSelected ? RTTheme.ink2 : RTTheme.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func optionText(_ option: DesktopDecision.Option) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(option.label).font(.subheadline.weight(.medium))
                if option.recommended == true {
                    Text("推荐")
                        .font(.caption2.weight(.semibold))
                        .opacity(0.72)
                        .fixedSize()
                }
            }
            if let note = option.description, !note.isEmpty {
                Text(note).font(.footnote).opacity(0.85)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func fieldEditor(_ field: DesktopDecision.Field) -> some View {
        let current = fields[field.key] ?? field.value
        let label = field.label ?? field.key
        VStack(alignment:.leading, spacing:4) {
            Text(label).font(.subheadline.weight(.medium))
            if let hint = field.note { Text(hint).font(.footnote).foregroundStyle(.secondary) }
            switch field.type {
            case "checkbox":
                Toggle(label, isOn:Binding(get:{current == .flag(true)},set:{fields[field.key] = .flag($0)})).labelsHidden()
            case "multiselect", "checklist":
                ForEach(field.options ?? [], id: \.self) { name in
                    let values: [String] = { if case .list(let a) = current { return a }; return [] }()
                    Toggle(name,isOn:Binding(get:{values.contains(name)},set:{on in
                        fields[field.key] = .list(on ? values + [name] : values.filter{$0 != name})
                    }))
                }
            case "select":
                Picker(label,selection:Binding(get:{if case .text(let s) = current {return s};return ""},
                                               set:{fields[field.key] = .text($0)})) {
                    Text("请选择").tag("")
                    ForEach(field.options ?? [],id: \.self) { Text($0).tag($0) }
                }
            default:
                TextField(label,text:Binding(get:{
                    if case .text(let s) = current { return s }
                    if case .number(let n) = current { return String(n) }
                    return ""
                },set:{fields[field.key] = .text($0)}),axis:.vertical).textFieldStyle(.roundedBorder)
            }
        }
    }

    private func submit(_ selection: String) {
        guard !sending else { return }
        var edits: [String: DecisionValue] = [:]
        for field in (pending ? [] : visibleFields) {
            if let value = fields[field.key] {
                if field.type == "number", case .text(let text) = value {
                    guard let number = Double(text), number.isFinite else { notice = "请输入有效数字。"; return }
                    edits[field.key] = .number(number)
                } else { edits[field.key] = value }
            }
        }
        let text = approval && selection == "approved" && !form.topics.isEmpty ? topic : showsTextField ? response : ""
        sending = true
        Task {
            defer { sending = false }
            do {
                try await model.answerDesktop(DesktopAnswer(workflow:workflow,token:form.token,choice:selection,response:text,fields:edits))
                confirmed = true
                pending = false
                notice = "电脑已处理。"
            } catch {
                pending = await model.hasPendingAnswer(form.token)
                notice = error.localizedDescription
            }
        }
    }
}

private struct DecisionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        configuration.label
            .font(.body.weight(.semibold))
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .foregroundStyle(isEnabled ? (primary ? RTTheme.onInk : RTTheme.ink) : RTTheme.sub)
            .background(isEnabled && primary ? RTTheme.ink : RTTheme.field, in: shape)
            .overlay(shape.strokeBorder(primary && isEnabled ? Color.clear : RTTheme.line2))
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
