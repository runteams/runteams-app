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
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var typeSize
    let workflowID: String
    private enum Conversation: String, Identifiable {
        case assistance, work
        var id: String { rawValue }
    }

    @State private var conversation: Conversation?
    @State private var openedDocument: TaskDocument?
    @State private var requestedControl: DesktopTaskControl?
    @State private var controlNotice: Error?
    @State private var taskPanel: MobileTaskPanel?
    @State private var earlierExecutions: [TaskExecutionSummary] = []
    @State private var hasEarlierExecutions = false
    @State private var showingEarlierExecutions = false
    @State private var loadingHistory = false
    @State private var historyError: Error?

    private var run: WorkflowSummary? {
        model.snapshot?.workflows.first(where: { $0.id == workflowID })
    }

    private func currentResult(_ run: WorkflowSummary) -> String? {
        if let result = taskPanel?.currentResult { return result }
        guard let decision = run.decision,
              decision.kind == "respond", !decision.context.isEmpty else { return nil }
        return decision.context
    }

    var body: some View {
        Group {
            if let run {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        runHeader(run)
                        if let configuration = run.taskConfiguration,
                           run.decision?.kind != "respond" || run.decision?.fields.isEmpty != false {
                            TaskDrawerSection(MobileLocalization.text("task.configuration.title", "任务配置"), initiallyExpanded: false) {
                                TaskDecisionForm(workflow: run.id, form: configuration, presentedResult: nil,
                                                 tags: RTTaskTags(project: "", position: "", compact: true),
                                                 assist: nil, openExecution: { _ in })
                                    .id(configuration.identity)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 6)
                            }
                        }
                        if run.decision == nil, !model.canAnswerDesktop,
                           run.taskControl?.token != nil || run.detailStatus() == nil &&
                           (run.repairAvailable == true || run.workConversationAvailable == true) {
                            Label(MobileLocalization.text("task.detail.l163", "请在电脑上处理"), systemImage: "lock")
                                .font(.footnote)
                                .foregroundStyle(RTTheme.sub)
                        }
                        if let documents = run.documents, !documents.isEmpty {
                            TaskDrawerSection(MobileLocalization.text("task.detail.l164", "成果"), count: max(run.artifactCount, documents.count)) {
                                TaskDocumentList(documents: documents, count: run.artifactCount, workflow: run.id, opened: $openedDocument)
                            }
                        }
                        if let taskPanel, !taskPanel.history.isEmpty {
                            executionHistory(taskPanel.history + earlierExecutions)
                        } else {
                            executionPlaceholder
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
                .task(id: run) { await refreshTaskPanel() }
            } else {
                RTUnavailableState(title: MobileLocalization.text("task.detail.l166", "任务记录已不可用"), illustration: .run)
                    .background(RTTheme.page)
            }
        }
        .sheet(item: $openedDocument) { DocumentReaderView(document: $0).environmentObject(model) }
        .sheet(item: $conversation) { mode in
            TaskAssistanceView(workflow: workflowID, problem: run.flatMap(currentResult) ?? taskPanel?.stopReason,
                               original: mode == .work)
                .environmentObject(model)
        }
        .navigationTitle(AppSection.taskDetailTitle)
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
                    Text(MobileLocalization.text("task.detail.l167", "任务进度"))
                } currentValueLabel: {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                }
                .font(.footnote)
                .tint(RTTheme.color(for: run.tone))
                .padding(.top, 4)
            }
            if let text = taskPanel?.stopReason {
                Text(text).font(.subheadline).foregroundStyle(RTTheme.ink2).textSelection(.enabled)
            } else if run.status == "paused", run.detailStatus(requested: requestedControl?.action) == nil {
                taskProse(MobileLocalization.text("task.detail.paused", "这项任务已暂停。"))
            }
            let result = currentResult(run)
            if let result {
                executionResult(result, execution: taskPanel?.currentExecution)
            } else if run.isLaunchFailure {
                taskProse(MobileLocalization.text("task.detail.notStarted", "员工还没开始处理这一步。"))
            } else if taskPanel?.stopReason == nil && run.decision == nil &&
                        run.taskControl?.token == nil && run.workConversationAvailable != true &&
                        ["blocked", "needs_input", "interrupted", "failed"].contains(run.status) {
                taskProse(MobileLocalization.text("task.detail.cannotContinue", "这项任务当前无法继续。"))
            }
            let tags = RTTaskTags(project: run.projectName ?? "", position: "", compact: true, showsProjectIcon: true)
            if let decision = run.decision,
               run.detailStatus(requested: requestedControl?.action) == nil {
                TaskDecisionForm(workflow: run.id, form: decision, presentedResult: result, tags: tags,
                                 assist: canAssist(run) ? { conversation = .assistance } : nil) { id in
                    openedDocument = TaskDocument(id: "\(run.id)/execution-\(id)",
                                                  name: MobileLocalization.text("task.form.previous", "查看上一步的运行记录"), kind: "markdown",
                                                  readable: true, size: 0, positionName: "", employeeName: "",
                                                  revision: nil, revisedByHuman: nil, createdAt: nil)
                }
                .id(decision.identity)
            } else {
                RTTaskFooter(tags: tags) { taskControls(run) }
            }
            if let controlNotice {
                Text(controlNotice.localizedDescription).font(.footnote).foregroundStyle(RTTheme.block)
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
            .accessibilityHint(MobileLocalization.text("task.detail.l168", "打开运行详情"))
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

    private func canAssist(_ run: WorkflowSummary) -> Bool {
        model.canAnswerDesktop && run.repairAvailable == true
    }

    @ViewBuilder
    private func taskControls(_ run: WorkflowSummary) -> some View {
        let state = run.detailStatus(requested: requestedControl?.action)
        let offered = requestedControl == nil && run.taskControl?.phase == nil
            && model.canAnswerDesktop ? run.taskControl : nil
        HStack(spacing: 6) {
            if state == nil && canAssist(run) {
                TaskAction(MobileLocalization.text("task.form.assist", "AI协助"), icon: "ellipsis.message", primary: offered?.action == nil && run.workConversationAvailable != true) {
                    conversation = .assistance
                }
            }
            if let control = offered, let action = control.action, control.token != nil,
               (action == .pause && state == .running || action != .pause && state == nil) {
                TaskAction(action.title, icon: action.icon, primary: action != .pause) {
                    guard requestedControl == nil else { return }
                    requestedControl = control
                    controlNotice = nil
                    Task { await submitControl(action, for: run) }
                }
            }
            if state == nil, model.canAnswerDesktop, run.workConversationAvailable == true {
                TaskAction(MobileLocalization.text("task.detail.openWorkConversation", "打开工作对话"), icon: "bubble") {
                    conversation = .work
                }
            }
            if let state {
                RTTaskStatusBadge(status: state == .completed ? "succeeded" : "running",
                                  label: state.title, showsActivity: state.showsActivity)
            }
        }
    }

    private func submitControl(_ action: DesktopTaskControl.Action, for run: WorkflowSummary) async {
        do {
            try await model.controlTask(action, run: run)
        } catch is CancellationError {
            requestedControl = nil
        } catch {
            requestedControl = nil
            controlNotice = error
        }
    }

    private var localCalendar: Calendar {
        var result = calendar
        result.timeZone = timeZone
        return result
    }

    private func executionHistory(_ executions: [TaskExecutionSummary]) -> some View {
        let visible = showingEarlierExecutions ? executions : Array(executions.prefix(3))
        let now = Date.now
        return TaskDrawerSection(MobileLocalization.text("task.history.l169", "运行记录"), workRecordHeader: true) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, execution in
                        let previous = index > 0 ? visible[index - 1].updatedAt : nil
                        let row = TaskExecutionRow(
                            execution: execution,
                            title: execution.displayTitle,
                            summary: execution.displaySummary,
                            time: executionTime(execution.updatedAt, after: previous, now: now)
                        )
                        Button { openedDocument = execution.document(workflow: workflowID) } label: { row }
                            .buttonStyle(TaskExecutionButtonStyle())
                    }
                }
                if executions.count > 3 || hasEarlierExecutions {
                    Button(showingEarlierExecutions ? MobileLocalization.text("task.history.l170", "收起") : MobileLocalization.text("task.history.l171", "查看全部")) {
                        withAnimation(.easeInOut(duration: 0.2)) { showingEarlierExecutions.toggle() }
                    }
                    .font(.footnote.weight(.medium)).tint(RTTheme.ink2)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if showingEarlierExecutions && hasEarlierExecutions {
                    Button(MobileLocalization.text("task.history.l172", "加载更多")) { Task { await loadEarlierExecutions(before: executions.last?.id) } }
                        .font(.footnote).tint(RTTheme.ink2).disabled(loadingHistory)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if let historyError {
                    Text(historyError.localizedDescription).font(.footnote).foregroundStyle(RTTheme.sub)
                }
            }
        }
    }

    private var executionPlaceholder: some View {
        TaskDrawerSection(MobileLocalization.text("task.history.l169", "运行记录"), workRecordHeader: true) {
            VStack(spacing: 10) {
                if let historyError {
                    RTLoadFailure(title: MobileLocalization.text("task.detail.readFailed", "无法读取运行记录")) {
                        await refreshTaskPanel()
                    }
                    .accessibilityHint(historyError.localizedDescription)
                } else if taskPanel == nil {
                    ProgressView(MobileLocalization.text("task.detail.readingHistory", "正在读取运行记录")).font(.footnote)
                } else {
                    RTEmptyArtwork(illustration: .activity, width: 154)
                    Text(MobileLocalization.text("task.detail.emptyHistory", "尚无运行记录。"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(RTTheme.ink)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
    }

    private func executionTime(_ date: Date, after previous: Date?, now: Date) -> String {
        let calendar = localCalendar
        let format = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
        let isChinese = locale.language.languageCode?.identifier == "zh"
        let clock = isChinese ? format.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits) : format.hour().minute(.twoDigits)
        let time = date.formatted(clock)
        if calendar.isDate(date, inSameDayAs: now) ||
            previous.map({ calendar.isDate(date, inSameDayAs: $0) }) == true {
            return time
        }
        let day = format.month(.abbreviated).day()
        let dayFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? day : day.year()
        return date.formatted(dayFormat) + (isChinese ? " " : ", ") + time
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
            if !Task.isCancelled { historyError = error }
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
            historyError = error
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

private struct TaskExecutionRow: View {
    let execution: TaskExecutionSummary
    let title: String
    let summary: String?
    let time: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var maxRoleWidth = 118

    var body: some View {
        let summary = summary?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        let timestamp = Text(time)
            .font(.caption2)
            .foregroundStyle(RTTheme.workRecordMetadata)
            .monospacedDigit()
            .fixedSize(horizontal: true, vertical: false)
        let status = RTTaskStatusBadge(status: execution.status, label: execution.statusLabel, compact: true)
        return VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? 4 : 2) {
            if typeSize.isAccessibilitySize {
                identity
                timestamp
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    identity.frame(maxWidth: .infinity, alignment: .leading)
                    timestamp
                }
            }

            if typeSize.isAccessibilitySize {
                if !summary.isEmpty { summaryText(summary) }
                status
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if summary.isEmpty {
                        Spacer(minLength: 0)
                    } else {
                        summaryText(summary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    status.fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var identity: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
        return layout {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(RTTheme.ink)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .layoutPriority(1)
            if let position = execution.positionName, !position.isEmpty, position != title {
                Text(position)
                    .font(.caption2)
                    .foregroundStyle(RTTheme.workRecordMetadata)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(RTTheme.workRecordBadge, in: RoundedRectangle(cornerRadius: 5))
                    .frame(maxWidth: typeSize.isAccessibilitySize ? nil : maxRoleWidth, alignment: .leading)
            }
        }
    }

    private func summaryText(_ summary: String) -> some View {
        Text(summary).font(.caption2).foregroundStyle(RTTheme.workRecordMetadata)
    }
}

private struct TaskExecutionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(
            configuration.isPressed ? RTTheme.workRecordHighlight : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
    }
}

private struct TaskDrawerSection<Content: View>: View {
    let title: String
    let count: Int?
    let workRecordHeader: Bool
    let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var arrowSize: CGFloat = 16
    @State private var expanded = true

    init(_ title: String, count: Int? = nil, workRecordHeader: Bool = false,
         initiallyExpanded: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.workRecordHeader = workRecordHeader
        _expanded = State(initialValue: initiallyExpanded)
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
                    Text(title).font((workRecordHeader ? Font.footnote : .subheadline).weight(.semibold))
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
                .background(
                    workRecordHeader ? RTTheme.workRecordBadge : RTTheme.sectionHeader,
                    in: RoundedRectangle(cornerRadius: workRecordHeader ? 6 : 10)
                )
            }
            .buttonStyle(.plain)
            .foregroundStyle(workRecordHeader ? RTTheme.workRecordMetadata : RTTheme.ink)
            .accessibilityLabel(Text(title))
            .accessibilityValue((expanded ? MobileLocalization.text("task.history.l177", "已展开") : MobileLocalization.text("task.history.l178", "已收起")) + (count.map { MobileLocalization.text("task.history.l179", "，%lld项", $0) } ?? ""))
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

private struct RTTaskFooter<Actions: View>: View {
    let tags: RTTaskTags
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 8) {
            tags
            Spacer(minLength: 0)
            actions().layoutPriority(1)
        }
    }
}

private struct TaskDecisionForm: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    let workflow: String
    let form: DesktopDecision
    let presentedResult: String?
    let tags: RTTaskTags
    let assist: (() -> Void)?
    let openExecution: (String) -> Void

    @State private var choice = ""
    @State private var response = ""
    @State private var fields: [String: DecisionValue] = [:]
    @State private var originalValues: [String: DecisionValue] = [:]
    @State private var notice: Error?
    @State private var sending = false
    @State private var pendingAnswer: DesktopAnswer?
    @State private var confirmed = false
    @State private var savedConfiguration: DesktopAnswer?
    @State private var fieldErrors: [String: String] = [:]
    @State private var applications: [TaskApplicationGroup]?
    @State private var applicationError: Error?
    @State private var configuringApplication = false
    @State private var awaitingAuthorization = false

    private struct Choice: Identifiable {
        let id: String
        let option: DesktopDecision.Option
        let topic: DesktopDecision.Option?
    }

    private var choices: [Choice] {
        form.options.flatMap { option -> [Choice] in
            let action = option.decision ?? option.label
            if form.kind == "decide", action == "approved", !form.topics.isEmpty {
                return form.topics.compactMap { topic in
                    guard let note = topic.decision else { return nil }
                    return Choice(id: "approved:" + note, option: option, topic: topic)
                }
            }
            return [Choice(id: action, option: option, topic: nil)]
        }
    }

    private var selected: Choice? { choices.first { $0.id == choice } }
    private var locked: Bool { sending || pendingAnswer != nil || confirmed }
    private var editingConnection: Bool { form.kind == "connection" }
    private var editingConfiguration: Bool { form.kind == "configuration" }
    private var textRequired: Bool {
        guard form.kind == "respond" else { return false }
        if choices.isEmpty { return visibleFields.isEmpty }
        return ["text", "fields_and_text"].contains(selected?.option.inputMode ?? "")
    }
    private var showsTextField: Bool {
        if form.kind == "decide" { return selected != nil && selected?.topic == nil }
        return form.kind == "recheck" || textRequired
    }
    private var visibleFields: [DesktopDecision.Field] {
        guard form.kind == "respond" else { return form.fields }
        let keys = form.requiredFields + (selected?.option.configurationFields ?? [])
        return form.fields.filter { keys.contains($0.key) }
    }
    private var canSubmit: Bool {
        if pendingAnswer != nil { return true }
        if editingConfiguration && fields.isEmpty { return false }
        if !choices.isEmpty && selected == nil { return false }
        if editingConnection, applications?.allSatisfy(\.ready) != true { return false }
        return (!textRequired || !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && visibleFields.allSatisfy { !required($0) || value($0)?.isFilled == true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !form.question.isEmpty, form.question != presentedResult {
                Text(form.question).font(.body.weight(.semibold))
                    .foregroundStyle(RTTheme.ink).textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
            }
            if presentedResult == nil, !form.context.isEmpty, form.context != form.question {
                Text(form.context).font(.subheadline).foregroundStyle(RTTheme.ink2).textSelection(.enabled)
            }
            if let execution = form.previousExecution {
                Button { openExecution(execution) } label: {
                    Label(MobileLocalization.text("task.form.previous", "查看上一步的运行记录"), systemImage: "doc.text")
                }
                .font(.subheadline).tint(RTTheme.ink2)
            }
            if !model.canAnswerDesktop || form.disabledReason != nil {
                Label(form.disabledReason ?? MobileLocalization.text("task.form.desktop", "请在电脑上处理"), systemImage: "lock")
                    .font(.footnote).foregroundStyle(RTTheme.sub)
                RTTaskFooter(tags: tags) {
                    if let assist { TaskAction(MobileLocalization.text("task.form.assist", "AI协助"), icon: "ellipsis.message", action: assist) }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(choices) { item in choiceRow(item) }
                    ForEach(visibleFields, id: \.key) { field in fieldEditor(field) }
                    if showsTextField { responseField }
                    if editingConnection { applicationConfiguration }
                }
                .disabled(locked)
                RTTaskFooter(tags: tags) {
                    HStack(spacing: 6) {
                        if choices.isEmpty, let assist {
                            TaskAction(MobileLocalization.text("task.form.assist", "AI协助"), icon: "ellipsis.message", primary: false, action: assist)
                                .disabled(sending)
                        }
                        TaskAction(editingConfiguration ? MobileLocalization.text("task.configuration.save", "保存配置") : MobileLocalization.text("task.form.confirm", "确认并继续"), icon: "checkmark", action: submit)
                            .disabled(sending || confirmed || configuringApplication || !canSubmit)
                    }
                }
            }
            if sending {
                ProgressView(editingConfiguration ? MobileLocalization.text("task.configuration.saving", "正在保存配置") : MobileLocalization.text("task.form.submitting", "正在确认")).font(.footnote)
            } else if confirmed {
                Text(MobileLocalization.text("task.form.refreshing", "已确认，正在更新任务。")).font(.footnote).foregroundStyle(RTTheme.sub)
            } else if pendingAnswer != nil {
                Text(MobileLocalization.text("task.form.pending", "电脑尚未确认。请用同一个按钮核对。"))
                    .font(.footnote).foregroundStyle(RTTheme.sub)
            } else if let notice {
                Text(notice.localizedDescription).font(.footnote).foregroundStyle(RTTheme.block)
            } else if editingConfiguration && savedConfiguration != nil && fields.isEmpty {
                Text(MobileLocalization.text("task.configuration.saved", "配置已保存。")).font(.footnote).foregroundStyle(RTTheme.sub)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: form.token) {
            if pendingAnswer == nil, let saved = await model.pendingTaskAnswer(form.token) {
                pendingAnswer = saved
                choice = choices.first {
                    ($0.option.decision ?? $0.option.label) == saved.choice
                        && ($0.topic == nil || $0.topic?.decision == saved.response)
                }?.id ?? saved.choice
                response = saved.response
                fields = saved.fields
            }
            if editingConnection { await refreshApplications() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && editingConnection && awaitingAuthorization {
                Task { await refreshApplications() }
            }
        }
    }

    private var responseField: some View {
        let title: String
        if form.kind == "decide" {
            title = form.topics.isEmpty ? MobileLocalization.text("task.form.note", "决定说明") : MobileLocalization.text("task.form.returnNote", "退回说明（选填）")
        } else if form.kind == "recheck" {
            title = MobileLocalization.text("task.form.instructions", "给员工的指示（选填）")
        } else {
            title = selected?.option.responsePrompt ?? MobileLocalization.text("task.form.supplement", "补充信息")
        }
        return VStack(alignment: .leading, spacing: 6) {
            fieldTitle(title, required: textRequired)
            TextField(title, text: $response, prompt: Text(""), axis: .vertical)
                .lineLimit(3...8)
                .taskInputStyle()
        }
    }

    private func choiceRow(_ item: Choice) -> some View {
        let isSelected = choice == item.id
        let title = item.topic.map { item.option.label + " · " + $0.label } ?? item.option.label
        return Button {
            choice = item.id
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? RTTheme.ink : RTTheme.sub)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.medium))
                    if (item.topic?.recommended ?? item.option.recommended) == true {
                        Text(MobileLocalization.text("task.form.recommended", "推荐")).font(.caption2).foregroundStyle(RTTheme.sub)
                    }
                    if let note = item.option.description, !note.isEmpty {
                        Text(note).font(.footnote).foregroundStyle(RTTheme.ink2)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(isSelected ? RTTheme.workRecordBadge : RTTheme.page, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isSelected ? RTTheme.ink2 : RTTheme.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func fieldTitle(_ title: String, required: Bool) -> some View {
        Text(required ? title + " " + MobileLocalization.text("task.form.required", "（必填）") : title)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(RTTheme.ink2)
            .accessibilityAddTraits(.isHeader)
    }

    private func required(_ field: DesktopDecision.Field) -> Bool {
        field.required == true || form.requiredFields.contains(field.key)
            || selected?.option.configurationFields?.contains(field.key) == true
    }

    private func savedValue(_ field: DesktopDecision.Field) -> DecisionValue? {
        if let savedConfiguration, savedConfiguration.token == form.token,
           let value = savedConfiguration.fields[field.key] { return value }
        return field.value
    }

    private func value(_ field: DesktopDecision.Field) -> DecisionValue? {
        fields[field.key] ?? savedValue(field)
    }

    private func update(_ field: DesktopDecision.Field, _ updated: DecisionValue) {
        fieldErrors.removeValue(forKey: field.key)
        if fields[field.key] == nil { originalValues[field.key] = savedValue(field) ?? .text("") }
        if editingConfiguration && updated == (savedValue(field) ?? .text("")) {
            fields.removeValue(forKey: field.key)
            originalValues.removeValue(forKey: field.key)
        } else {
            fields[field.key] = updated
        }
    }

    @ViewBuilder
    private func fieldEditor(_ field: DesktopDecision.Field) -> some View {
        let current = value(field)
        let label = field.label ?? field.key
        VStack(alignment: .leading, spacing: 6) {
            fieldTitle(label, required: required(field))
            switch field.type {
            case "checkbox":
                Toggle(label, isOn: Binding(get: { current == .flag(true) }, set: { update(field, .flag($0)) }))
                    .labelsHidden()
            case "multiselect", "checklist":
                ForEach(field.options ?? [], id: \.self) { name in
                    let values: [String] = { if case .list(let all) = current { return all }; return [] }()
                    Toggle(name, isOn: Binding(get: { values.contains(name) }, set: { on in
                        update(field, .list(on ? values + [name] : values.filter { $0 != name }))
                    }))
                }
            case "select":
                Picker(label, selection: Binding(get: { current?.inputText ?? "" }, set: { update(field, .text($0)) })) {
                    Text(MobileLocalization.text("task.form.select", "请选择")).tag("")
                    ForEach(field.options ?? [], id: \.self) { Text($0).tag($0) }
                }
                .tint(RTTheme.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .taskInputStyle()
            default:
                TextField(label,
                          text: Binding(get: { current?.inputText ?? "" }, set: { update(field, .text($0)) }),
                          prompt: Text(field.note ?? ""), axis: field.type == "textarea" ? .vertical : .horizontal)
                    .autocorrectionDisabled(field.key == "directory" || field.key == "apple_team_id")
                    .taskInputStyle()
            }
            if let error = fieldErrors[field.key] {
                Text(error).font(.footnote).foregroundStyle(RTTheme.block)
            }
            if let original = originalValues[field.key], original != (savedValue(field) ?? .text("")),
               fields[field.key] != field.value {
                Text(MobileLocalization.text("task.form.latest", "最新保存值") + "  " + (field.value?.inputText ?? ""))
                    .font(.footnote).foregroundStyle(RTTheme.sub)
            }
        }
    }

    @ViewBuilder
    private var applicationConfiguration: some View {
        if let applications {
            ForEach(Array(applications.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 8) {
                    fieldTitle(group.name, required: true)
                    if group.ready {
                        Label(MobileLocalization.text("task.form.connected", "账号可用"), systemImage: "checkmark.circle")
                            .font(.subheadline).foregroundStyle(RTTheme.ink2)
                    } else {
                        ForEach(group.services) { service in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Label(service.name, systemImage: "app.connected.to.app.below.fill")
                                        .font(.subheadline)
                                    if service.accounts.count == 1, let account = service.accounts.first {
                                        Text(account.name).font(.caption).foregroundStyle(RTTheme.sub)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                if service.accounts.count > 1 {
                                    Menu(MobileLocalization.text("task.form.chooseAccount", "选择账号")) {
                                        ForEach(service.accounts) { account in
                                            Button(account.name) { configure(service, account: account.id) }
                                        }
                                    }
                                    .tint(RTTheme.ink2)
                                } else if let account = service.accounts.first {
                                    TaskAction(MobileLocalization.text("task.configuration.useAccount", "使用此账号"), icon: "checkmark", primary: false) {
                                        configure(service, account: account.id)
                                    }
                                } else {
                                    TaskAction(MobileLocalization.text("task.form.connect", "连接"), icon: "link", primary: false) {
                                        configure(service, account: nil)
                                    }
                                }
                            }
                        }
                    }
                }
                .taskInputStyle()
            }
        } else if let applicationError {
            Text(applicationError.localizedDescription).font(.footnote).foregroundStyle(RTTheme.block)
            Button(MobileLocalization.text("task.form.retry", "重试")) { Task { await refreshApplications() } }
        } else {
            ProgressView(MobileLocalization.text("task.form.loadingAccounts", "正在读取连接")).font(.footnote)
        }
        if configuringApplication { ProgressView().controlSize(.small) }
        if awaitingAuthorization {
            Button(MobileLocalization.text("task.form.checkConnection", "核对连接")) { Task { await refreshApplications() } }
                .font(.footnote).tint(RTTheme.ink2)
        }
    }

    private func refreshApplications() async {
        guard model.canAnswerDesktop, form.disabledReason == nil else { return }
        do {
            applications = try await model.getTaskApplications(workflow: workflow, token: form.token)
            applicationError = nil
            if applications?.allSatisfy(\.ready) == true { awaitingAuthorization = false }
        } catch is CancellationError {
        } catch {
            applications = nil
            applicationError = error
        }
    }

    private func configure(_ service: TaskApplicationGroup.Service, account: String?) {
        guard !configuringApplication else { return }
        configuringApplication = true
        notice = nil
        Task {
            defer { configuringApplication = false }
            do {
                if let url = try await model.connectTaskApplication(workflow: workflow, token: form.token,
                                                                   application: service.id, account: account) {
                    awaitingAuthorization = true
                    openURL(url)
                } else {
                    await refreshApplications()
                }
            } catch is CancellationError {
            } catch { notice = error }
        }
    }

    private func submit() {
        guard !sending, !confirmed, canSubmit else { return }
        var values: [String: DecisionValue] = [:]
        if pendingAnswer == nil {
            for field in visibleFields {
                let editsOnly = form.kind == "respond" || editingConfiguration
                guard let value = editsOnly ? fields[field.key] : value(field) else { continue }
                if editingConfiguration, field.type == "number", value == .text(""), !required(field) {
                    values[field.key] = value
                } else if field.type == "number", case .text(let raw) = value {
                    guard let number = Double(raw), number.isFinite else {
                        notice = TaskFormNotice(text: MobileLocalization.text("task.form.invalidNumber", "请输入有效数字。"))
                        return
                    }
                    values[field.key] = .number(number)
                } else if field.key == "apple_team_id", case .text(let raw) = value {
                    values[field.key] = .text(raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
                } else { values[field.key] = value }
            }
        }
        let selection = selected.map { $0.option.decision ?? $0.option.label } ?? ""
        let text = selected?.topic?.decision ?? (showsTextField ? response : "")
        let answer = pendingAnswer ?? DesktopAnswer(workflow: workflow, token: form.token, choice: selection,
                                                    response: text, fields: values)
        sending = true
        notice = nil
        fieldErrors = [:]
        Task {
            defer { sending = false }
            do {
                try await model.answerDesktop(answer)
                pendingAnswer = nil
                if editingConfiguration {
                    savedConfiguration = answer
                    fields = [:]
                    originalValues = [:]
                } else {
                    confirmed = true
                }
            } catch is CancellationError {
            } catch {
                if case RunTeamsServiceError.taskConfigurationInvalid(_, let errors) = error {
                    fieldErrors = errors
                }
                pendingAnswer = await model.pendingTaskAnswer(answer.token)
                notice = error
            }
        }
    }
}

private struct TaskFormNotice: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

private extension DecisionValue {
    var isFilled: Bool {
        switch self {
        case .text(let value): return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .list(let values): return !values.isEmpty
        case .flag, .number: return true
        }
    }

    var inputText: String {
        switch self {
        case .text(let value): return value
        case .number(let value): return String(value)
        case .flag(let value): return value ? "✓" : "—"
        case .list(let values): return values.joined(separator: ", ")
        }
    }
}

private extension View {
    func taskInputStyle() -> some View {
        padding(10)
            .background(RTTheme.page, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(RTTheme.line2))
    }
}

private struct TaskAction: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let icon: String
    var primary: Bool
    let action: () -> Void

    init(_ title: String, icon: String, primary: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.primary = primary
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .padding(.horizontal, 9)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .foregroundStyle(isEnabled ? (primary ? RTTheme.onInk : RTTheme.ink2) : RTTheme.sub)
                .background(isEnabled && primary ? RTTheme.ink : RTTheme.field, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isEnabled && primary ? Color.clear : RTTheme.line2))
        }
        .buttonStyle(.plain)
    }
}

private struct TaskAssistanceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let workflow: String
    let problem: String?
    let original: Bool
    @State private var assistance: TaskAssistance?
    @State private var draft = ""
    @State private var error: Error?
    @State private var sending = false
    @State private var operation: UUID?
    @State private var sentDraft: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let problem, !problem.isEmpty, assistance?.messages.isEmpty != false {
                            Text(problem).font(.subheadline).foregroundStyle(RTTheme.ink2).textSelection(.enabled)
                        }
                        ForEach(assistance?.messages ?? []) { message in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(message.role == "user" ? MobileLocalization.text("task.assist.you", "你") : MobileLocalization.text("task.form.assist", "AI协助"))
                                    .font(.caption.weight(.semibold)).foregroundStyle(RTTheme.sub)
                                ForEach(Array(MarkdownBlock.parse(message.text).enumerated()), id: \.offset) { _, block in
                                    MarkdownBlockView(block: block)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(RTTheme.card, in: RoundedRectangle(cornerRadius: 10))
                            .textSelection(.enabled)
                        }
                        if assistance == nil && error == nil || assistance?.active == true {
                            ProgressView().accessibilityLabel(MobileLocalization.text("task.assist.waiting", "正在等待电脑回复"))
                        }
                        if let error {
                            Text(error.localizedDescription).font(.footnote).foregroundStyle(RTTheme.block)
                            Button(MobileLocalization.text("task.form.retry", "重试")) { Task { await refresh() } }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                HStack(spacing: 8) {
                    TextField(MobileLocalization.text("task.assist.question", "输入需要协助的问题"), text: $draft, axis: .vertical)
                        .lineLimit(1...4).taskInputStyle()
                    TaskAction(MobileLocalization.text("task.assist.send", "发送"), icon: "arrow.up", action: send)
                        .disabled(sending || assistance?.active == true || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .background(RTTheme.page)
            .navigationTitle(original ? MobileLocalization.text("task.detail.workConversation", "工作对话") : MobileLocalization.text("task.form.assist", "AI协助"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(MobileLocalization.text("task.assist.done", "完成")) { dismiss() } } }
            .task { await refresh() }
            .task(id: assistance?.active) {
                guard assistance?.active == true else { return }
                while !Task.isCancelled && assistance?.active == true {
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    await refresh()
                    if error != nil { return }
                }
            }
        }
    }

    private func refresh() async {
        do {
            assistance = try await model.getTaskAssistance(workflow: workflow, original: original)
            error = nil
        } catch is CancellationError {
        } catch { self.error = error }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = (sentDraft == text ? operation : nil) ?? UUID()
        sentDraft = text
        operation = key
        sending = true
        Task {
            defer { sending = false }
            do {
                try await model.sendTaskAssistance(workflow: workflow, text: text, operation: key, original: original)
                if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
                operation = nil
                sentDraft = nil
                await refresh()
            } catch is CancellationError {
            } catch { self.error = error }
        }
    }
}
