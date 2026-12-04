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

    var status: String { WorkflowSummary.mobileStatus(for: state) }
    var statusLabel: String {
        switch state {
        case "human_requested": return "曾请求人工处理"
        case "human_handled": return "已人工处理"
        case "handed_off": return "已交接"
        case "returned": return returnTo.map { "已退回\($0)" } ?? "已退回"
        default: return WorkflowSummary.label(for: status)
        }
    }

    func document(workflow: String) -> TaskDocument {
        TaskDocument(id: "\(workflow)/execution-\(id)", name: title ?? "执行详情", kind: "markdown",
                     readable: true, size: 0, positionName: positionName ?? "", employeeName: "",
                     revision: nil, revisedByHuman: nil, createdAt: nil)
    }
}

struct MobileTaskPanel: Codable, Hashable, Sendable {
    let currentResult: String?
    let stopReason: String?
    let currentExecution: TaskExecutionSummary?
    let hidePassiveStatus: Bool?
    let history: [TaskExecutionSummary]
    let hasMore: Bool
}

struct DesktopTaskControl: Codable, Hashable, Sendable {
    enum Action: String, Codable, Sendable {
        case pause, resume
        case continueExecution = "continue"

        var title: String { self == .pause ? "暂停" : "继续" }
        var icon: String { self == .pause ? "pause.fill" : "play.fill" }
        var progressTitle: String { self == .pause ? "正在暂停" : "正在恢复工作" }
    }

    enum Phase: String, Codable, Sendable {
        case pausing, resuming

        var title: String { self == .pausing ? "正在暂停" : "正在恢复工作" }
    }

    let action: Action?
    let token: String?
    let phase: Phase?
}

enum TaskListState: String, CaseIterable {
    case attention, blocked, running, ready, paused, interrupted, ended
    case historical = "superseded"

    init(status: String, hasAction: Bool = false) {
        switch status {
        case "waiting": self = .attention
        case "needs_input", "blocked": self = hasAction ? .attention : .blocked
        case "running": self = .running
        case "queued", "retry_wait", "idle": self = .ready
        case "paused": self = .paused
        case "interrupted": self = .interrupted
        case "failed": self = hasAction ? .attention : .ended
        case "succeeded", "cancelled": self = .ended
        case "superseded": self = .historical
        default: self = .blocked
        }
    }

    var title: String {
        switch self {
        case .attention: return "待处理"
        case .blocked: return "暂时无法继续"
        case .running: return "运行中"
        case .ready: return "等待开始"
        case .paused: return "已暂停"
        case .interrupted: return "已中断"
        case .ended: return "已结束"
        case .historical: return "历史结果"
        }
    }

    func badgeStatus(applyingTo status: String) -> String {
        switch self {
        case .attention: return "needs_input"
        case .blocked: return "blocked"
        case .ready: return "queued"
        case .interrupted: return "interrupted"
        default: return status
        }
    }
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

    var primaryAvatar: TaskAvatarReference? {
        (pipelineAvatar ?? employeeAvatar)?.onWorkflow(id)
    }

    var isActive: Bool {
        ["queued", "retry_wait", "running"].contains(status)
    }

    var listState: TaskListState {
        if let desktopListState, let state = TaskListState(rawValue: desktopListState) { return state }
        if status == "needs_input", taskControl?.action == .continueExecution { return .interrupted }
        return TaskListState(status: status, hasAction: decision != nil || taskControl?.action == .continueExecution)
    }

    var statusLabel: String {
        desktopStatus ?? Self.label(for: status)
    }

    static func mobileStatus(for state: String) -> String {
        switch state {
        case "ready": return "queued"
        case "completed": return "succeeded"
        case "canceled": return "cancelled"
        case "waiting_retry": return "retry_wait"
        case "needs_human": return "needs_input"
        case "needs_approval": return "waiting"
        default: return state
        }
    }

    static func label(for status: String) -> String {
        switch status {
        case "queued": return "队列中"
        case "retry_wait": return "等待重试"
        case "running": return "运行中"
        case "needs_input": return "等待回复"
        case "waiting": return "等待确认"
        case "paused": return "已暂停"
        case "blocked": return "已阻塞"
        case "interrupted": return "已中断"
        case "succeeded": return "已完成"
        case "failed": return "失败"
        case "cancelled": return "已终止"
        default: return status
        }
    }

    var tone: StatusTone {
        switch status {
        case "succeeded": return .success
        case "failed", "interrupted": return .failure
        case "cancelled": return .neutral
        case "retry_wait", "waiting", "needs_input", "blocked", "paused": return .waiting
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
        return revisedByHuman == true ? "第 \(revision) 版 你修订过" : "第 \(revision) 版"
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
        case "idle": return "待运行"
        case "queued": return "排队中"
        case "retry_wait": return "等待重试"
        case "running": return "运行中"
        case "waiting": return "等待确认"
        case "paused": return "已暂停"
        case "needs_input": return "等待回复"
        case "blocked": return "阻塞"
        case "succeeded": return "已完成"
        case "failed": return "失败"
        case "cancelled": return "已终止"
        case "interrupted": return "已中断"
        default: return status
        }
    }

    var tone: StatusTone {
        switch status {
        case "running": return .running
        case "queued": return .running
        case "waiting", "needs_input", "blocked", "retry_wait", "paused": return .waiting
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
    var companionReadRequests: Bool? = nil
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
    }
    let kind, token, question, context: String
    let submitLabel, disabledReason: String?
    let options, topics: [Option]
    let requiredFields: [String]
    let fields: [Field]
    var configurationBefore: Bool? = nil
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
