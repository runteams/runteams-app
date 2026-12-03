import SwiftUI

struct InterventionDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let intervention: Intervention

    @State private var selectedAction: InterventionAction?
    @State private var response = ""
    @State private var showingResponse = false
    @State private var showingConfirmation = false
    @State private var isWorking = false
    @State private var openedDocument: TaskDocument?

    private enum GateKind { case decision, approval, information }
    private var gateKind: GateKind {
        switch intervention.kind {
        case "information": return .information
        case "approval", "acceptance": return .approval
        default: return .decision
        }
    }

    var body: some View {
        if !model.isDemoMode, let id = intervention.workflowId {
            RunDetailView(workflowID: String(id))
        } else {
            interventionDetail
        }
    }

    private var interventionDetail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                switch gateKind {
                case .decision: decisionBody
                case .approval: approvalBody
                case .information: informationBody
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(RTTheme.page)
        .navigationBarHidden(false)
        .navigationTitle("待你处理")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingResponse) {
            responseSheet
        }
        .sheet(item: $openedDocument) { document in
            DocumentReaderView(document: document)
                .environmentObject(model)
        }
        .rtConfirmSheet(
            isPresented: $showingConfirmation,
            title: selectedAction?.id == "pause_automation" ? "暂停这项自动化？" : "终止这个任务？",
            message: intervention.recovery.isEmpty
                ? (selectedAction?.id == "pause_automation"
                   ? "当前自动化会停止按计划运行，工作记录会保留。"
                   : "任务会停止并保留现有运行记录，之后可重新入列。")
                : intervention.recovery,
            confirmLabel: selectedAction?.label ?? "确认"
        ) {
            Task { await authorizeAndPerform(response: nil) }
        }
    }

    @ViewBuilder private var decisionBody: some View {
        detailPanel(title: "为什么停下", text: intervention.reason)
        if !intervention.context.isEmpty {
            detailPanel(title: "岗位提供的上下文", text: intervention.context)
        }
        if !intervention.recovery.isEmpty {
            detailPanel(title: "继续后会发生什么", text: intervention.recovery)
        }
        statGrid.padding(.top, 8)
        controlOrReadonly { actionStack }
    }

    @ViewBuilder private var approvalBody: some View {
        if let documents = intervention.documents, !documents.isEmpty {
            deliverableDocuments(documents)
        } else if intervention.artifactCount > 0 {
            deliverableCard
        }
        if !intervention.reason.isEmpty {
            detailPanel(title: "评审要点", text: intervention.reason)
        }
        if !intervention.recovery.isEmpty {
            detailPanel(title: "放行后会发生什么", text: intervention.recovery)
        }
        controlOrReadonly { approvalActions }
    }

    @ViewBuilder private var informationBody: some View {
        questionCard
        if !intervention.context.isEmpty {
            detailPanel(title: "补充说明", text: intervention.context)
        }
        if let choices = intervention.choices, !choices.isEmpty {
            ForEach(choices, id: \.label) { choice in
                Button { response = choice.label } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: response == choice.label ? "largecircle.fill.circle" : "circle")
                        VStack(alignment: .leading, spacing: 6) {
                            Text(choice.label + (choice.recommended ? "（推荐）" : ""))
                                .font(.system(size: 15, weight: .medium))
                            Text(choice.description).font(.footnote).foregroundStyle(RTTheme.sub)
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(RTTheme.ink)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .disabled(isWorking || !model.canControl)
            }
        }
        controlOrReadonly { replyBlock }
    }

    @ViewBuilder private func controlOrReadonly<C: View>(@ViewBuilder _ controls: () -> C) -> some View {
        if model.canControl {
            controls()
            footer
        } else {
            Label("当前是只读连接，请暂时在桌面端处理。", systemImage: "lock.shield")
                .font(.footnote)
                .foregroundStyle(RTTheme.sub)
                .padding(.top, 6)
        }
    }

    /// 审批前先读到在批什么：点开任一份产物，正文按需从电脑取回。
    private func deliverableDocuments(_ documents: [TaskDocument]) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                Text("待放行的交付")
                    .font(.caption2.weight(.semibold)).tracking(0.7).foregroundStyle(RTTheme.sub)
                TaskDocumentSection(documents: documents, opened: $openedDocument)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var deliverableCard: some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                Text("待放行的交付")
                    .font(.caption2.weight(.semibold)).tracking(0.7).foregroundStyle(RTTheme.sub)
                HStack(spacing: 12) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 18))
                        .foregroundStyle(RTTheme.ink2)
                        .frame(width: 38, height: 38)
                        .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(intervention.artifactCount) 个交付产物")
                            .font(.system(size: 14.5, weight: .medium)).foregroundStyle(RTTheme.ink)
                        Text("已过机审，待人工终审")
                            .font(RTFont.mono(11.5)).foregroundStyle(RTTheme.sub)
                    }
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var approvalActions: some View {
        HStack(spacing: 10) {
            ForEach(intervention.actions) { action in
                Button { select(action) } label: {
                    HStack(spacing: 8) {
                        if isWorking, selectedAction?.id == action.id {
                            ProgressView().tint(RTTheme.onInk)
                        }
                        Text(action.label)
                    }
                }
                .buttonStyle(RTActionStyle(kind: action.style == "primary" ? .approve : .destructive))
                .disabled(isWorking)
            }
        }
        .padding(.top, 6)
    }

    private var questionCard: some View {
        HStack(spacing: 0) {
            Rectangle().fill(RTTheme.run).frame(width: 3)
            VStack(alignment: .leading, spacing: 8) {
                Text("\(intervention.positionName)问")
                    .font(.caption2.weight(.semibold)).tracking(0.5).foregroundStyle(RTTheme.sub)
                Text(intervention.reason)
                    .font(.system(size: 15.5)).foregroundStyle(RTTheme.ink)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(RTTheme.panel)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(RTTheme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var replyBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("你的回复")
                .font(.caption2.weight(.semibold)).tracking(0.7).foregroundStyle(RTTheme.sub)
                .padding(.top, 6)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $response)
                    .accessibilityLabel("你的回复")
                    .font(.system(size: 15))
                    .foregroundStyle(RTTheme.ink)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 104)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                if response.isEmpty {
                    Text("输入回复")
                        .font(.system(size: 15))
                        .foregroundStyle(RTTheme.faint)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }
            .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(RTTheme.line2, lineWidth: 1))
            Button { Task { await sendReply() } } label: {
                HStack(spacing: 8) {
                    if isWorking { ProgressView().tint(RTTheme.onInk) }
                    Image(systemName: "paperplane.fill").font(.system(size: 15))
                    Text("发送并继续")
                }
            }
            .buttonStyle(RTActionStyle(kind: .primary))
            .disabled(isWorking || response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.top, 4)
    }

    private func sendReply() async {
        guard let action = intervention.actions.first(where: { $0.id == "respond" || $0.id == "edit_continue" })
                ?? intervention.actions.first(where: { $0.style == "primary" }) else { return }
        selectedAction = action
        await authorizeAndPerform(response: response)
    }

    private var header: some View {
        TaskDetailHeader(title: intervention.taskTitle, status: intervention.title,
                         tone: intervention.tone, context: [intervention.pipelineName, intervention.positionName])
    }

    private func detailPanel(title: String, text: String) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 9) {
                Text(title.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.7)
                    .foregroundStyle(RTTheme.sub)
                Text(text)
                    .font(.system(size: 15.5))
                    .foregroundStyle(RTTheme.ink)
                    .lineSpacing(2)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // 等宽数字状态格
    private var statGrid: some View {
        HStack(spacing: 0) {
            statCell("已尝试", attemptText, faint: intervention.attemptCount == nil)
            statDivider
            statCell("已交付", String(format: "%02d", intervention.artifactCount), faint: intervention.artifactCount == 0)
            statDivider
            statCell("已等待", elapsedText, faint: false)
        }
        .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(RTTheme.line, lineWidth: 1)
        )
    }

    private func statCell(_ label: String, _ value: String, faint: Bool) -> some View {
        VStack(spacing: 8) {
            Text(value)
                .font(RTFont.mono(26, .medium))
                .foregroundStyle(faint ? RTTheme.faint : RTTheme.ink)
            Text(label)
                .font(.caption2)
                .foregroundStyle(RTTheme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    private var statDivider: some View {
        Rectangle().fill(RTTheme.line2).frame(width: 1, height: 34)
    }

    private var attemptText: String {
        intervention.attemptCount.map { String(format: "%02d", $0) } ?? "—"
    }

    private var elapsedText: String {
        let s = max(0, Int(Date().timeIntervalSince(intervention.createdAt)))
        if s < 3600 { return "\(s / 60)m" }
        return "\(s / 3600):" + String(format: "%02d", (s % 3600) / 60)
    }

    private var actionStack: some View {
        VStack(spacing: 10) {
            ForEach(intervention.actions) { action in
                actionButton(action)
            }
        }
        .padding(.top, 6)
    }

    private func actionButton(_ action: InterventionAction) -> some View {
        Button { select(action) } label: {
            HStack(spacing: 8) {
                if isWorking, selectedAction?.id == action.id {
                    ProgressView()
                        .tint(action.style == "primary" ? RTTheme.onInk : RTTheme.ink2)
                }
                Text(action.label)
            }
        }
        .buttonStyle(RTActionStyle(kind: action.style == "primary" ? .primary : (action.isDestructive ? .destructive : .ghost)))
        .disabled(isWorking)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "lock.shield").font(.system(size: 12))
            Text("端到端加密，命令由本设备签名").font(.caption2)
        }
        .foregroundStyle(RTTheme.faint)
        .frame(maxWidth: .infinity)
        .padding(.top, 10)
    }

    private func select(_ action: InterventionAction) {
        selectedAction = action
        if action.id == "respond" || action.id == "edit_continue" {
            showingResponse = true
        } else if action.isDestructive {
            showingConfirmation = true
        } else if action.requiresAuthentication {
            Task { await authorizeAndPerform(response: nil) }
        } else {
            Task { await perform(action: action, response: nil) }
        }
    }

    private var responseSheet: some View {
        NavigationStack {
            Form {
                Section("补充信息") {
                    TextEditor(text: $response)
                        .frame(minHeight: 150)
                }
                Section {
                    Text(intervention.recovery)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(selectedAction?.label ?? "回复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showingResponse = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("提交") {
                        showingResponse = false
                        Task { await authorizeAndPerform(response: response) }
                    }
                    .disabled(response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func authorizeAndPerform(response: String?) async {
        guard let action = selectedAction else { return }
        let target = intervention.targetType == "automation" ? "自动化" : "智能体团队"
        let allowed = await BiometricAuthorizer.authorize(reason: "确认“\(action.label)”并更新远程\(target)")
        guard allowed else { return }
        await perform(action: action, response: response)
    }

    private func perform(action: InterventionAction, response: String?) async {
        isWorking = true
        let succeeded = await model.perform(intervention: intervention, action: action, response: response)
        isWorking = false
        if succeeded { dismiss() }
    }
}
