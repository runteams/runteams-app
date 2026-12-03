import SwiftUI

struct RunDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var typeSize
    let workflowID: String
    @State private var showingAllEvents = false
    @State private var showingCancel = false
    @State private var isWorking = false
    @State private var cancelCandidate: WorkflowSummary?
    @State private var openedDocument: TaskDocument?
    @State private var cancelNotice = ""

    private var run: WorkflowSummary? {
        model.snapshot?.workflows.first(where: { $0.id == workflowID })
    }

    var body: some View {
        Group {
            if let run {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        runHeader(run)
                        if let decision = run.decision {
                            DesktopDecisionForm(workflow: run.id, form: decision)
                                .id(decision.token)
                        }
                        if !run.recentUpdate.isEmpty && run.events.first?.title != run.recentUpdate &&
                            run.decision?.context != run.recentUpdate && run.decision?.question != run.recentUpdate {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("最近进展").font(.subheadline.weight(.semibold)).foregroundStyle(RTTheme.sub)
                                Text(run.recentUpdate).font(.body).foregroundStyle(RTTheme.ink)
                                    .textSelection(.enabled)
                            }
                        }
                        if let documents = run.documents, !documents.isEmpty {
                            TaskDrawerSection("交付物", count: documents.count) {
                                TaskDocumentList(documents: documents, opened: $openedDocument)
                            }
                        }
                        if !run.events.isEmpty { timeline(run.events) }
                        if !cancelNotice.isEmpty {
                            Text(cancelNotice).font(.footnote)
                        } else if run.canCancel && run.decision == nil && !canStop(run) {
                            Label("可在执行任务的电脑上处理。", systemImage: "lock.shield")
                                .font(.footnote)
                                .foregroundStyle(RTTheme.sub)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(RTTheme.panel)
                .navigationTitle("任务详情")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if canStop(run) {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button("终止任务", systemImage: "stop.circle", role: .destructive) {
                                    cancelCandidate = run
                                    cancelNotice = ""
                                    showingCancel = true
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle").foregroundStyle(RTTheme.ink2)
                            }
                            .accessibilityLabel("更多操作")
                            .disabled(isWorking)
                        }
                    }
                }
                .rtConfirmSheet(
                    isPresented: $showingCancel,
                    title: "终止这个任务？",
                    message: "任务将停止，并保留现有运行记录和交付物。",
                    confirmLabel: "终止任务"
                ) {
                    Task {
                        let allowed = await BiometricAuthorizer.authorize(reason: "确认终止远程任务")
                        if allowed, let candidate = cancelCandidate {
                            await perform(candidate, action: .cancel)
                        } else {
                            cancelNotice = "需要通过设备身份验证才能终止任务。"
                        }
                    }
                }
            } else {
                RTUnavailableState(title: "当前进展中没有这条运行记录", illustration: .run)
            }
        }
        .sheet(item: $openedDocument) { DocumentReaderView(document: $0).environmentObject(model) }
        .navigationBarHidden(false)
    }

    private func runHeader(_ run: WorkflowSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TaskDetailHeader(title: run.taskTitle, status: run.statusLabel,
                             tone: run.tone, context: [run.positionName],
                             timestamp: run.updatedAt ?? run.finishedAt ?? run.startedAt)
            VStack(spacing: 8) {
                if !run.pipelineName.isEmpty { LabeledContent("团队", value: run.pipelineName) }
                if !run.employeeName.isEmpty { LabeledContent("员工", value: run.employeeName) }
                taskDates(run)
            }
            .font(.footnote).foregroundStyle(RTTheme.ink2)
            .padding(12)
            .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 8))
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var localCalendar: Calendar {
        var result = calendar
        result.timeZone = timeZone
        return result
    }

    private func taskDates(_ run: WorkflowSummary) -> some View {
        VStack(spacing: 8) {
            LabeledContent("创建时间") { Text(run.startedAt, format: .dateTime.month().day().hour().minute()) }
            if let end = run.finishedAt {
                LabeledContent("结束时间") { subsequentTimestamp(end, after: run.startedAt) }
            } else if let updated = run.updatedAt, updated != run.startedAt {
                LabeledContent("记录更新时间") { subsequentTimestamp(updated, after: run.startedAt) }
            }
        }
        .font(.footnote)
        .foregroundStyle(RTTheme.sub)
    }

    @ViewBuilder
    private func subsequentTimestamp(_ date: Date, after previous: Date) -> some View {
        if localCalendar.isDate(date, inSameDayAs: previous) {
            Text(date, format: .dateTime.hour().minute())
        } else {
            Text(date, format: .dateTime.month().day().hour().minute())
        }
    }

    private func timeline(_ events: [WorkflowEvent]) -> some View {
        let visible = showingAllEvents ? events : Array(events.prefix(3))
        let days = WorkflowEventDay.group(visible, calendar: localCalendar)
        return TaskDrawerSection("历史活动", count: events.count) {
            VStack(alignment: .leading, spacing: 10) {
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
            .padding(.horizontal, 8)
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

    private func canStop(_ run: WorkflowSummary) -> Bool {
        (run.canCancel && model.canControl) || (run.stopToken != nil && model.canAnswerDesktop)
    }

    private func perform(_ run: WorkflowSummary, action: WorkflowControlAction) async {
        isWorking = true
        if !(await model.control(run: run, action: action)) { cancelNotice = model.commandErrorMessage ?? "终止任务失败。" }
        isWorking = false
    }
}

struct TaskDetailHeader: View {
    let title: String
    let status: String
    let tone: StatusTone
    let context: [String]

    var timestamp: Date? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "square.2.layers.3d.fill")
                .font(.title3).foregroundStyle(RTTheme.ink2)
                .frame(width: 36, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .font(.title3.weight(.semibold)).foregroundStyle(RTTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { metadata }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 5) { metadata }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var metadata: some View {
        Text(status)
            .font(.caption.weight(.medium))
            .foregroundStyle(RTTheme.color(for: tone))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RTTheme.weak(for: tone), in: RoundedRectangle(cornerRadius: 5))
            .accessibilityLabel("当前状态 · " + status)
        let names = context.filter { !$0.isEmpty }
        if !names.isEmpty {
            Text(names.joined(separator: " · ")).font(.caption).foregroundStyle(RTTheme.ink2)
        }
        if let timestamp {
            Text(timestamp, format: .dateTime.month().day().hour().minute())
                .font(.caption.monospacedDigit()).foregroundStyle(RTTheme.sub)
        }
    }
}

private struct TaskDrawerSection<Content: View>: View {
    let title: String
    let count: Int
    let content: Content
    @State private var expanded = true

    init(_ title: String, count: Int, @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 7) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(count, format: .number).font(.caption.monospacedDigit()).foregroundStyle(RTTheme.sub)
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.medium)).foregroundStyle(RTTheme.sub)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain).foregroundStyle(RTTheme.ink)
            .accessibilityLabel(Text(title)).accessibilityValue(expanded ? "已展开，\(count)项" : "已收起，\(count)项")
            .accessibilityAddTraits(.isHeader)
            if expanded { content }
        }
    }
}

private struct DesktopDecisionForm: View {
    @EnvironmentObject private var model: AppModel
    let workflow: String
    let form: DesktopDecision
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
    private var typed: Bool { form.options.contains { $0.inputMode != nil } }
    private var wantsText: Bool {
        form.kind != "resume_setup" && (approval || !typed || ["text","fields_and_text"].contains(selected?.inputMode ?? ""))
    }
    private var visibleFields: [DesktopDecision.Field] {
        let keys = form.requiredFields + (selected?.configurationFields ?? [])
        return form.fields.filter { keys.contains($0.key) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(form.question).font(.body.weight(.semibold)).lineSpacing(3)
                    .foregroundStyle(RTTheme.ink).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !form.context.isEmpty && form.context != form.question {
                    if form.context.count > 240 || form.context.contains("\n") {
                        DisclosureGroup("补充说明") {
                            contextText.padding(.vertical, 6)
                        }
                        .font(.subheadline).foregroundStyle(RTTheme.ink2).tint(RTTheme.sub)
                    } else {
                        contextText
                    }
                }
            }
            if !model.canAnswerDesktop {
                Label(model.isDeviceSession ? "这台手机仅有查看权限。" : "可查看这项请求。要在手机上处理，请在电脑端开通 Max。", systemImage: "lock")
                    .font(.footnote).foregroundStyle(RTTheme.ink2)
            }
            if let disabled = form.disabledReason { Text(disabled).font(.footnote).foregroundStyle(RTTheme.sub) }
            Group {
                if !(approval ? form.topics : form.options).isEmpty {
                    VStack(spacing: 8) {
                        ForEach(approval ? form.topics : form.options, id: \.label) { option in
                            choiceRow(option)
                        }
                    }
                }
                ForEach(visibleFields, id: \.key) { field in fieldEditor(field) }
                if wantsText {
                    TextField(approval ? "决定说明" : selected?.responsePrompt ?? (choice.isEmpty ? "输入自定义回答" : "补充说明（可选）"),
                              text: $response, axis: .vertical)
                        .font(.body).textFieldStyle(.plain).lineLimit(2...8)
                        .padding(12)
                        .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .disabled(!model.canAnswerDesktop || form.disabledReason != nil || pending || confirmed || sending)
            if pending {
                Button("核对上次提交") { submit("") }
                    .buttonStyle(DecisionButtonStyle(primary: true)).disabled(!model.canAnswerDesktop || sending)
            } else if approval {
                let compact = form.options.count == 2 && !typeSize.isAccessibilitySize &&
                    form.options.allSatisfy { $0.label.count <= 8 && ($0.description ?? "").isEmpty && $0.recommended != true }
                let layout = compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 8))
                layout {
                    ForEach(form.options, id: \.label) { option in
                        Button { submit(option.decision ?? "") } label: { optionText(option).frame(maxWidth: .infinity) }
                            .buttonStyle(DecisionButtonStyle(primary: option.decision == "approved"))
                            .disabled(form.disabledReason != nil || !model.canAnswerDesktop || confirmed || sending || (option.decision == "approved" && !form.topics.isEmpty && topic.isEmpty))
                    }
                }
            } else {
                let label = form.submitLabel ?? (!visibleFields.isEmpty || (typed && wantsText) ? "补充后继续" : form.options.isEmpty ? "回复并继续" : "确认并继续")
                Button(label) { submit(choice) }
                    .buttonStyle(DecisionButtonStyle(primary: true))
                    .disabled(form.disabledReason != nil || !model.canAnswerDesktop || confirmed || sending || (typed && selected == nil)
                              || (typed && wantsText && response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                              || (form.submitLabel == nil && !typed && response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && choice.isEmpty && visibleFields.isEmpty))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if sending { ProgressView("等待电脑确认") }
            else if !notice.isEmpty { Text(notice).font(.footnote) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { pending = await model.hasPendingAnswer(form.token) }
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
            .background(isSelected ? RTTheme.field : RTTheme.panel, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(isSelected ? RTTheme.ink2 : RTTheme.line2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func optionText(_ option: DesktopDecision.Option) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(option.label).font(.subheadline.weight(.medium))
            if option.recommended == true { Text("推荐").font(.caption.weight(.semibold)) }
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
        for field in visibleFields {
            if let value = fields[field.key] {
                if field.type == "number", case .text(let text) = value {
                    guard let number = Double(text), number.isFinite else { notice = "请输入有效数字。"; return }
                    edits[field.key] = .number(number)
                } else { edits[field.key] = value }
            }
        }
        let text = approval && selection == "approved" && !form.topics.isEmpty ? topic : wantsText ? response : ""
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
