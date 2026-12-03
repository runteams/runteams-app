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

struct InterventionAction: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var label: String
    var style: String

    var isDestructive: Bool {
        style == "danger" || id == "terminate" || id == "cancel"
    }

    var requiresAuthentication: Bool {
        isDestructive || id.hasPrefix("decision:") || id == "retry" || id == "pause_automation"
    }
}

struct InterventionChoice: Codable, Hashable, Sendable {
    var label: String
    var description: String
    var recommended: Bool
}

struct Intervention: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var automationId: Int? = nil
    var workflowId: Int? = nil
    var pipelineId: Int? = nil
    var targetType: String? = nil
    var kind: String
    var title: String
    var reason: String
    var context: String
    var recovery: String
    var pipelineName: String
    var positionName: String
    var taskTitle: String
    var attemptCount: Int?
    var artifactCount: Int
    var documents: [TaskDocument]? = nil
    var createdAt: Date
    var actions: [InterventionAction]
    var choices: [InterventionChoice]? = nil

    var symbolName: String {
        switch kind {
        case "automation": return "clock.badge.exclamationmark"
        case "approval": return "checkmark.seal"
        case "information": return "bubble.left.and.text.bubble.right"
        case "acceptance": return "doc.text.magnifyingglass"
        case "dependency": return "puzzlepiece.extension"
        case "retry_exhausted": return "arrow.clockwise.circle"
        default: return "exclamationmark.triangle"
        }
    }

    var tone: StatusTone {
        kind == "approval" || kind == "information" ? .waiting : .failure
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
    var stopToken: String? = nil

    var isActive: Bool {
        ["queued", "retry_wait", "running"].contains(status)
    }

    var canCancel: Bool {
        ["queued", "retry_wait", "running", "waiting", "needs_input", "blocked"].contains(status)
    }

    var statusLabel: String {
        if let desktopStatus { return desktopStatus }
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
}

struct PipelineBoard: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var revision: String
    var access: PipelineAccess
    var positions: [PipelinePosition]

    var taskCount: Int { positions.reduce(0) { $0 + $1.tasks.count } }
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
    var recentWorkflows: [WorkflowSummary] { workflows.filter { ["succeeded", "failed", "cancelled", "interrupted"].contains($0.status) } }
}

enum StatusTone: String, Codable, Sendable {
    case neutral
    case running
    case waiting
    case success
    case failure
}

enum WorkflowControlAction: String, Codable, Sendable {
    case cancel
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
