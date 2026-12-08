import Foundation

struct AccountSummary: Codable, Equatable, Sendable {
    var name: String
    var email: String
    var plan: String
    var entitlements: AccountEntitlements?

    init(name: String, email: String, plan: String, entitlements: AccountEntitlements? = nil) {
        self.name = name
        self.email = email
        self.plan = plan
        self.entitlements = entitlements
    }
}

struct AccountEntitlements: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var revision: Int
    var plan: String
    var grantedPlan: String
    var displayName: String
    var status: String
    var source: String
    var isActive: Bool
    var startsAt: Date?
    var expiresAt: Date?
    var updatedAt: Date
    var features: [String: Bool]
    var limits: [String: Int?]
    var scope: EntitlementScope? = nil

    func includes(_ feature: String) -> Bool {
        schemaVersion == 2 && ["free", "pro", "max", "team"].contains(plan) && features[feature] == true
    }
}

struct EntitlementScope: Codable, Equatable, Sendable {
    var kind: String
    var organizationId: String?
}

struct HostStatus: Codable, Equatable, Sendable {
    var name: String
    var platform: String
    var isOnline: Bool
    var lastSeenAt: Date
    var version: String
}

struct Intervention: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var workflowId: Int? = nil
    var kind: String
    var title: String
    var reason: String
    var taskTitle: String

    var workflowID: String? {
        if id.hasPrefix("workflow:") { return String(id.dropFirst("workflow:".count)) }
        return workflowId.map(String.init)
    }
}

struct WorkflowEvent: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var detail: String
    var timestamp: Date
    var kind: String
}

struct WorkflowEventDay: Identifiable {
    let id: String
    let date: Date
    var events: [WorkflowEvent]

    static func group(_ events: [WorkflowEvent], calendar: Calendar) -> [Self] {
        var days: [Self] = []
        for event in events {
            let date = calendar.startOfDay(for: event.timestamp)
            if days.last?.date == date {
                days[days.count - 1].events.append(event)
            } else {
                days.append(Self(id: event.id, date: date, events: [event]))
            }
        }
        return days
    }
}

struct TaskExecutionSummary: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let positionName: String?
    let state: String
    let summary: String?
    let updatedAt: Date
    var title: String? = nil
    var returnTo: String? = nil
    var titleKey: String? = nil
    var summaryKey: String? = nil

    var displayTitle: String {
        if let title { return titleKey.map { MobileLocalization.text($0, title) } ?? title }
        if status == "cancelled" { return MobileLocalization.text("workRecords.executionCanceled", "执行已取消") }
        return positionName ?? MobileLocalization.text("workRecords.executionDetail", "运行详情")
    }

    var displaySummary: String? {
        guard let summary else { return nil }
        return summaryKey.map { MobileLocalization.text($0, summary) } ?? summary
    }

    var status: String { WorkflowSummary.mobileStatus(for: state) }
    var statusLabel: String {
        switch status {
        case "queued": return MobileLocalization.text("task.history.state.ready", "等待开始")
        case "running": return MobileLocalization.text("task.history.state.running", "进行中")
        case "waiting": return MobileLocalization.text("task.history.state.needs_approval", "等待审批")
        case "needs_input": return MobileLocalization.text("task.history.state.needs_human", "待处理")
        case "blocked": return MobileLocalization.text("task.history.state.blocked", "暂时无法继续")
        case "failed": return MobileLocalization.text("task.history.state.failed", "运行失败")
        case "cancelled": return MobileLocalization.text("task.history.state.canceled", "已取消")
        case "human_requested": return MobileLocalization.text("task.event.l207", "曾请求人工处理")
        case "human_handled": return MobileLocalization.text("task.event.l208", "已人工处理")
        case "handed_off": return MobileLocalization.text("task.event.l209", "已交接")
        case "returned": return returnTo.map { MobileLocalization.text("task.event.l210", "已退回%@", $0) }
            ?? MobileLocalization.text("task.event.l211", "已退回")
        case "paused", "succeeded", "interrupted": return WorkflowSummary.label(for: status)
        default: return MobileLocalization.text("task.history.state.unknown", "状态未知")
        }
    }

    func document(workflow: String) -> TaskDocument {
        TaskDocument(id: "\(workflow)/execution-\(id)", name: displayTitle, kind: "markdown",
                     readable: true, size: 0, positionName: positionName ?? "", employeeName: "",
                     revision: nil, revisedByHuman: nil, createdAt: nil)
    }
}

struct MobileTaskPanel: Codable, Hashable, Sendable {
    let currentResult: String?
    let stopReason: String?
    let currentExecution: TaskExecutionSummary?
    let history: [TaskExecutionSummary]
    let hasMore: Bool
}

struct DesktopTaskControl: Codable, Hashable, Sendable {
    enum Action: String, Codable, Sendable {
        case pause, resume
        case continueExecution = "continue"

        var title: String { self == .pause ? MobileLocalization.text("task.control.l213", "暂停") : MobileLocalization.text("task.control.l214", "继续") }
        var icon: String { self == .pause ? "pause.fill" : "play.fill" }
    }

    enum Phase: String, Codable, Sendable {
        case pausing, resuming

        var title: String { self == .pausing ? MobileLocalization.text("task.control.l217", "正在暂停") : MobileLocalization.text("task.control.l218", "正在恢复工作") }
    }

    let action: Action?
    let token: String?
    let phase: Phase?
}

enum TaskListState: String, CaseIterable {
    case attention, blocked, running, ready, paused, completed

    init?(status: String, hasAction: Bool = false) {
        switch status {
        case "waiting", "needs_input", "blocked": self = hasAction ? .attention : .blocked
        case "running": self = .running
        case "queued", "idle": self = .ready
        case "paused": self = .paused
        case "interrupted", "failed": self = .blocked
        case "succeeded": self = .completed
        case "cancelled": return nil
        default: self = .blocked
        }
    }

    var title: String {
        switch self {
        case .attention: return MobileLocalization.text("task.rollup.l219", "待处理")
        case .blocked: return MobileLocalization.text("task.rollup.l220", "暂时无法继续")
        case .running: return MobileLocalization.text("task.rollup.l221", "进行中")
        case .ready: return MobileLocalization.text("task.rollup.l222", "等待开始")
        case .paused: return MobileLocalization.text("task.rollup.l223", "已暂停")
        case .completed: return MobileLocalization.text("task.rollup.completed", "已完成")
        }
    }

}

enum TaskDetailStatus: Equatable {
    case queued, running, pausing, resuming, completed, ended

    var title: String {
        switch self {
        case .queued: return TaskListState.ready.title
        case .running: return TaskListState.running.title
        case .pausing: return DesktopTaskControl.Phase.pausing.title
        case .resuming: return DesktopTaskControl.Phase.resuming.title
        case .completed: return TaskListState.completed.title
        case .ended: return MobileLocalization.text("task.rollup.l225", "已结束")
        }
    }

    var showsActivity: Bool { self != .completed && self != .ended }
}

struct WorkflowSummary: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var taskTitle: String
    var pipelineName: String
    var employeeName: String
    var positionName: String
    var status: String
    var progress: Double?
    var recentUpdate: String
    var startedAt: Date
    var finishedAt: Date?
    var artifactCount: Int
    var events: [WorkflowEvent]
    var updatedAt: Date? = nil
    var desktopStatus: String? = nil
    var decision: DesktopDecision? = nil
    var documents: [TaskDocument]? = nil
    var pipelineAvatar: TaskAvatar? = nil
    var employeeAvatar: TaskAvatar? = nil
    var projectName: String? = nil
    var objective: String? = nil
    var executions: [TaskExecutionSummary]? = nil
    var taskControl: DesktopTaskControl? = nil
    var desktopListState: String? = nil
    var taskPanelAvailable: Bool? = nil
    var launchFailed: Bool? = nil
    var repairAvailable: Bool? = nil
    var workConversationAvailable: Bool? = nil
    var taskConfiguration: DesktopDecision? = nil

    var primaryAvatar: TaskAvatarReference? {
        (pipelineAvatar ?? employeeAvatar)?.onWorkflow(id)
    }

    var isActive: Bool {
        ["queued", "running"].contains(status)
    }

    var isLaunchFailure: Bool { launchFailed == true }

    var listState: TaskListState? {
        if status == "cancelled" { return nil }
        if taskControl?.phase == .resuming { return .running }
        if isLaunchFailure || status == "failed" || status == "interrupted" { return .blocked }
        if let desktopListState, let state = TaskListState(rawValue: desktopListState) { return state }
        return TaskListState(status: status, hasAction: decision.map { $0.disabledReason == nil } == true)
    }

    func detailStatus(requested: DesktopTaskControl.Action? = nil) -> TaskDetailStatus? {
        if status == "cancelled" { return .ended }
        if let requested { return requested == .pause ? .pausing : .resuming }
        if let phase = taskControl?.phase { return phase == .pausing ? .pausing : .resuming }
        if isLaunchFailure { return nil }
        switch status {
        case "queued", "idle": return .queued
        case "running": return .running
        case "succeeded": return .completed
        default: return nil
        }
    }

    var statusLabel: String {
        desktopStatus ?? Self.label(for: status)
    }

    static func mobileStatus(for state: String) -> String {
        switch state {
        case "ready": return "queued"
        case "completed": return "succeeded"
        case "canceled": return "cancelled"
        case "needs_human": return "needs_input"
        case "needs_approval": return "waiting"
        default: return state
        }
    }

    static func label(for status: String) -> String {
        switch status {
        case "queued": return MobileLocalization.text("task.status.l227", "等待开始")
        case "running": return MobileLocalization.text("task.status.l229", "进行中")
        case "needs_input": return MobileLocalization.text("task.status.l230", "等待回复")
        case "waiting": return MobileLocalization.text("task.status.l231", "等待审批")
        case "paused": return MobileLocalization.text("task.status.l232", "已暂停")
        case "blocked": return MobileLocalization.text("task.status.l233", "暂时无法继续")
        case "interrupted": return MobileLocalization.text("task.status.l234", "已中断")
        case "succeeded": return MobileLocalization.text("task.status.l235", "已完成")
        case "failed": return MobileLocalization.text("task.status.l236", "失败")
        case "cancelled": return MobileLocalization.text("task.status.l237", "已停止")
        default: return status
        }
    }

    var tone: StatusTone {
        switch status {
        case "succeeded": return .success
        case "failed", "interrupted": return .failure
        case "cancelled": return .neutral
        case "waiting", "needs_input", "blocked", "paused": return .waiting
        default: return .running
        }
    }
}

enum PipelineAccess: String, Codable, Sendable {
    case readOnly = "read_only"
}

struct EmployeeWorkRecord: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var positionName: String
    var employeeName: String
    var title: String
    var detail: String
    var timestamp: Date
    var kind: String
    var artifactCount: Int
}

/// 审批要能读到在批什么。这里只有元数据，正文按需通过签名指令单独取。
struct TaskDocument: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var kind: String
    var readable: Bool
    var size: Int
    var positionName: String
    var employeeName: String
    var revision: Int?
    var revisedByHuman: Bool?
    var createdAt: Date?
    var downloadable: Bool? = nil
    var fileExtension: String? = nil

    var isTaskReport: Bool { id.hasSuffix("/report") }

    var sizeLabel: String {
        if size < 1024 { return "\(size) B" }
        if size < 1024 * 1024 { return String(format: "%.1f KB", Double(size) / 1024) }
        return String(format: "%.1f MB", Double(size) / 1024 / 1024)
    }

    /// 审批要看得出自己批的是哪一版：人工改过的版本必须显式标出来。
    var revisionLabel: String {
        guard let revision, revision > 1 else { return "" }
        return revisedByHuman == true ? MobileLocalization.text("document.revision.l238", "第 %lld 版 你修订过", revision) : MobileLocalization.text("document.revision.l239", "第 %lld 版", revision)
    }

    var detailLabel: String {
        [positionName, employeeName, kind, sizeLabel, revisionLabel]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

struct WorkflowTask: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var summary: String
    var status: String
    var progress: Double?
    var updatedAt: Date
    var artifactCount: Int
    var documents: [TaskDocument]? = nil
    var records: [EmployeeWorkRecord]
    var desktopStatus: String? = nil
    var projectName: String? = nil

    var statusLabel: String {
        if let desktopStatus { return desktopStatus }
        switch status {
        case "idle": return MobileLocalization.text("board.status.l240", "待运行")
        case "queued": return MobileLocalization.text("board.status.l241", "排队中")
        case "running": return MobileLocalization.text("board.status.l243", "进行中")
        case "waiting": return MobileLocalization.text("board.status.l244", "等待审批")
        case "paused": return MobileLocalization.text("board.status.l245", "已暂停")
        case "needs_input": return MobileLocalization.text("board.status.l246", "等待回复")
        case "blocked": return MobileLocalization.text("board.status.l247", "阻塞")
        case "succeeded": return MobileLocalization.text("board.status.l248", "已完成")
        case "failed": return MobileLocalization.text("board.status.l249", "失败")
        case "cancelled": return MobileLocalization.text("board.status.l250", "已停止")
        case "interrupted": return MobileLocalization.text("board.status.l251", "已中断")
        default: return status
        }
    }

    var tone: StatusTone {
        switch status {
        case "running": return .running
        case "queued": return .running
        case "waiting", "needs_input", "blocked", "paused": return .waiting
        case "succeeded": return .success
        case "failed", "cancelled", "interrupted": return .failure
        default: return .neutral
        }
    }
}

struct PipelinePosition: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var employeeName: String
    var summary: String
    var tasks: [WorkflowTask]
    var avatar: TaskAvatarReference? = nil
    var kind: String? = nil
    var employeeKey: String? = nil
    var usesUnassignedName: Bool? = nil

    var displayName: String {
        usesUnassignedName == true ? MobileLocalization.text("companion.l038", "待分配") : name
    }
}

struct PipelineBoard: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var revision: String
    var access: PipelineAccess
    var positions: [PipelinePosition]
    var avatar: TaskAvatarReference? = nil

    var employees: [PipelinePosition] {
        var configured: [PipelinePosition] = []
        var indexes: [String: Int] = [:]
        var names: Set<String> = []
        for position in positions {
            if let kind = position.kind {
                guard kind == "employee" else { continue }
                let key = position.employeeKey ?? position.id
                if let index = indexes[key] {
                    if configured[index].avatar == nil { configured[index].avatar = position.avatar }
                } else {
                    indexes[key] = configured.count
                    configured.append(position)
                }
                continue
            }
            let name = position.employeeName.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty ? position.avatar != nil : names.insert(name).inserted {
                configured.append(position)
            }
        }
        return configured
    }

    var taskCount: Int { positions.reduce(0) { $0 + $1.tasks.count } }
}

struct TaskAvatar: Codable, Hashable, Sendable {
    let preset: String?
    let digest: String?

    func onWorkflow(_ workflow: String) -> TaskAvatarReference {
        TaskAvatarReference(avatar: self, workflow: workflow)
    }
}

struct TaskAvatarReference: Codable, Hashable, Sendable {
    let avatar: TaskAvatar
    let workflow: String
}

struct ActivitySummary: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var detail: String
    var pipelineName: String
    var timestamp: Date
    var kind: String
}

struct DashboardSnapshot: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var snapshotVersion: Int64
    var account: AccountSummary
    var host: HostStatus
    var interventions: [Intervention]
    var workflows: [WorkflowSummary]
    var pipelines: [PipelineBoard]
    var activity: [ActivitySummary]
    var syncedAt: Date
    var companionHostID: String? = nil
    var companionAllowsControl: Bool? = nil

    var activeWorkflows: [WorkflowSummary] { workflows.filter(\.isActive) }
    var tasksNeedingAttention: Int { workflows.count(where: { $0.listState == .attention }) }
}

enum StatusTone: String, Codable, Sendable {
    case neutral
    case running
    case waiting
    case success
    case failure
}

struct MobileWorkspace: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let role: String
}

struct DesktopDecision: Codable, Hashable, Sendable {
    struct Option: Codable, Hashable, Sendable {
        let label: String
        let description, decision, inputMode, responsePrompt: String?
        let configurationFields: [String]?
        let recommended: Bool?
    }
    struct Field: Codable, Hashable, Sendable {
        let key, type: String
        let label, note: String?
        let options: [String]?
        let value: DecisionValue?
        var required: Bool? = nil
    }
    let kind, token, question, context: String
    let disabledReason: String?
    let options, topics: [Option]
    let requiredFields: [String]
    let fields: [Field]
    var previousExecution: String? = nil
    var applications: [TaskApplicationRequirement]? = nil

    // A new revision refreshes saved values without discarding this visit's draft.
    var identity: String { token.split(separator: ":", maxSplits: 2).prefix(2).joined(separator: ":") }
}

enum DecisionValue: Codable, Hashable, Sendable {
    case text(String), number(Double), flag(Bool), list([String])
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let text = try? value.decode(String.self) { self = .text(text) }
        else if let flag = try? value.decode(Bool.self) { self = .flag(flag) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else { self = .list(try value.decode([String].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .text(let s): try value.encode(s)
        case .number(let n): try value.encode(n)
        case .flag(let b): try value.encode(b)
        case .list(let a): try value.encode(a)
        }
    }
}
struct DesktopAnswer: Codable, Sendable {
    let workflow, token, choice, response: String
    let fields: [String: DecisionValue]
}


struct TaskApplicationRequirement: Codable, Hashable, Sendable {
    let name: String
    let toolkits: [String]
}

struct TaskApplicationGroup: Codable, Hashable, Sendable {
    struct Service: Codable, Hashable, Sendable, Identifiable {
        struct Account: Codable, Hashable, Sendable, Identifiable {
            let id, name: String
        }

        let id, name: String
        let connected: Bool
        let accounts: [Account]
    }

    let name: String
    let ready: Bool
    let services: [Service]
}

struct TaskAssistance: Codable, Hashable, Sendable {
    struct Message: Codable, Hashable, Sendable, Identifiable {
        let id, role, text: String
    }

    let messages: [Message]
    let active: Bool
}
