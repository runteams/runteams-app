import Foundation
import CryptoKit
import Security
import ActivityKit
import OSLog
import UIKit

protocol RunTeamsServing: Sendable {
    func fetchWorkspaces() async throws -> [MobileWorkspace]
    func selectWorkspace(_ id: String) async throws
    func clearWorkspaceContent() async

    var supportsControl: Bool { get }
    func fetchEntitlements() async throws -> AccountEntitlements?
    func fetchDashboard() async throws -> DashboardSnapshot
    func controlTask(_ action: DesktopTaskControl.Action, workflow: String, token: String) async throws
    func readDocument(documentID: String) async throws -> MobileDocumentContent
    func registerPushToken(_ token: String, environment: String) async throws
    func revokeDevice() async throws
    func registerLiveActivityPushToStartToken(_ token: String, environment: String) async throws
    func registerLiveActivityToken(
        _ token: String, environment: String, activityID: String,
        hostID: String, targetRef: String
    ) async throws
    func acknowledgeLiveActivities() async throws
}

extension RunTeamsServing {
    func controlTask(_ action: DesktopTaskControl.Action, workflow: String, token: String) async throws {
        throw RunTeamsServiceError.nativeProgressUnavailable
    }
    func fetchWorkspaces() async throws -> [MobileWorkspace] { [] }
    func selectWorkspace(_ id: String) async throws {}
    func clearWorkspaceContent() async {}

    func fetchEntitlements() async throws -> AccountEntitlements? { nil }
    func registerLiveActivityPushToStartToken(_ token: String, environment: String) async throws {}
    func registerLiveActivityToken(
        _ token: String, environment: String, activityID: String,
        hostID: String, targetRef: String
    ) async throws {}
    func acknowledgeLiveActivities() async throws {}
    func revokeDevice() async throws {}
    func readDocument(documentID: String) async throws -> MobileDocumentContent {
        throw RunTeamsServiceError.client(MobileNotice("service.message.l116", "此连接无法在手机上打开文档。"))
    }
}

/// 一份文档的正文与批注。正文有硬上限，超出会明确告知去电脑上看。
struct MobileDocumentContent: Decodable, Equatable, Sendable {
    var name: String
    var content: String
    var truncated: Bool
    var message: String
    var nextOffset: Int? = nil
}

enum RunTeamsServiceError: LocalizedError, Equatable {
    case deploymentNotConfigured
    case nativeProgressUnavailable
    case invalidServerURL
    case insecureServerURL
    case untrustedAccountServer
    case unauthorized
    case invalidResponse
    case desktopUnavailable
    case snapshotPending
    case deviceRevoked
    case server(String)
    case taskConfigurationInvalid(String, [String: String])
    case client(MobileNotice)

    static func desktopErrorCopy(_ message: String) -> String {
        switch message {
        case "暂时无法读取这张头像。", "这张头像无法生成手机缩略图。":
            return MobileLocalization.text("mobileDesktopError.avatarUnavailable", "头像暂不可用。")
        case "头像已更新或不属于当前任务。":
            return MobileLocalization.text("mobileDesktopError.avatarChanged", "头像已更新。请刷新任务。")
        case "电脑上暂无这项任务。", "任务已移除。", "任务已移除或暂时不可用。":
            return MobileLocalization.text("mobileDesktopError.taskUnavailable", "任务已不可用。")
        case "交付物已更新、移除或需要在电脑上打开。":
            return MobileLocalization.text("mobileDesktopError.deliveryOnComputer", "交付物已变化。请在电脑上核实。")
        case "交付物已移除。":
            return MobileLocalization.text("mobileDesktopError.deliveryRemoved", "交付物已移除。")
        case "文档分页位置已失效，请重新打开文档。":
            return MobileLocalization.text("mobileDesktopError.documentCursor", "文档已更新。请重新打开。")
        case "下载位置无效，请重新下载。":
            return MobileLocalization.text("mobileDesktopError.downloadOffset", "请重新下载文件。")
        case "任务编号无效。", "无效的任务编号。":
            return MobileLocalization.text("mobileDesktopError.taskNumber", "任务编号无效。")
        case "交付物列表已更新，请刷新。":
            return MobileLocalization.text("mobileDesktopError.deliveryListChanged", "交付物已更新。请刷新。")
        case "下载请求无效。":
            return MobileLocalization.text("mobileDesktopError.downloadRequest", "下载请求无效。")
        case "任务需要的应用已变化，请重新打开表单。":
            return MobileLocalization.text("mobileDesktopError.applicationsChanged", "所需应用已变更。请重新打开表单。")
        case "请先在电脑的技能与工具中配置 Composio。":
            return MobileLocalization.text("mobileDesktopError.connectOnComputer", "请在电脑的「技能与工具」中配置 Composio。")
        case "这项任务不需要这个应用。":
            return MobileLocalization.text("mobileDesktopError.appUnneeded", "此任务无需此应用。")
        case "所选账号不可用，请重新读取应用。":
            return MobileLocalization.text("mobileDesktopError.accountUnavailable", "账号不可用。请刷新应用列表。")
        case "请选择要用于这项任务的账号。":
            return MobileLocalization.text("mobileDesktopError.chooseAccount", "请选择此任务使用的账号。")
        case "当前任务没有可继续的工作对话。", "工作对话已不可用。":
            return MobileLocalization.text("mobileDesktopError.workConversationUnavailable", "任务对话已不可用。")
        case "请输入需要协助的问题。":
            return MobileLocalization.text("mobileDesktopError.assistanceQuestionRequired", "请输入你的问题。")
        case "任务已变化，请确认当前进度。", "任务状态已变化，请刷新后重试。":
            return MobileLocalization.text("mobileDesktopError.taskChanged", "任务已更新。请刷新后核实。")
        case "当前任务不属于智能体团队。":
            return MobileLocalization.text("mobileDesktopError.taskTeamRequired", "此任务没有所属团队。")
        case "该操作编号已用于其他任务。", "原操作编号已用于其他内容。":
            return MobileLocalization.text("mobileDesktopError.originalRequestChanged", "原请求已变化。请核实后继续。")
        case "当前任务没有待提交的表单。":
            return MobileLocalization.text("mobileDesktopError.taskFormUnavailable", "当前没有待填写的任务表单。")
        case "任务配置请求无效。":
            return MobileLocalization.text("mobileDesktopError.taskSettingsInvalid", "任务配置无效。")
        case "任务或配置已变化，请核对最新内容后继续。":
            return MobileLocalization.text("mobileDesktopError.taskOrSettingsChanged", "任务或配置已更新。请查看最新内容。")
        case "该选项已失效。":
            return MobileLocalization.text("mobileDesktopError.taskOptionExpired", "此选项已失效。")
        case "请选择通过审批的说明。":
            return MobileLocalization.text("mobileDesktopError.approvalReasonRequired", "请选择通过审批的说明。")
        case "文档请求格式无效。":
            return MobileLocalization.text("mobileDesktopError.documentRequest", "文档请求无效。")
        case "头像请求格式无效。":
            return MobileLocalization.text("mobileDesktopError.avatarRequest", "头像请求无效。")
        case "这台手机只可查看任务。":
            return MobileLocalization.text("mobileDesktopError.readOnlyPhone", "这台手机仅可查看任务。")
        case "应用连接请求无效。":
            return MobileLocalization.text("mobileDesktopError.connectRequest", "连接请求无效。")
        case "协助请求无效。":
            return MobileLocalization.text("mobileDesktopError.assistanceRequest", "协助请求无效。")
        case "电脑的对话暂时不可用，请稍后重试。":
            return MobileLocalization.text("mobileDesktopError.desktopChatUnavailable", "电脑上的对话暂不可用。请重试。")
        case "任务操作格式无效。":
            return MobileLocalization.text("mobileDesktopError.actionRequest", "任务操作无效。")
        case "执行记录已更新，请重新打开任务。":
            return MobileLocalization.text("mobileDesktopError.executionChanged", "运行记录已更新。请重新打开任务。")
        case "当前任务没有这条执行记录。":
            return MobileLocalization.text("mobileDesktopError.executionGone", "这条运行记录已不可用。")
        case "执行记录分页位置已失效，请重新打开。":
            return MobileLocalization.text("mobileDesktopError.executionCursor", "运行记录分页已失效。请重新打开任务。")
        case "执行记录请求无效。":
            return MobileLocalization.text("mobileDesktopError.executionRequest", "运行记录请求无效。")
        case "账号或资料库已变化。":
            return MobileLocalization.text("mobileDesktopError.computerScopeChanged", "电脑账号或资料库已切换。")
        case "电脑无法核实这次提交。":
            return MobileLocalization.text("mobileDesktopError.submissionUnchecked", "电脑未能核实这次提交。")
        case "请填写此项。":
            return MobileLocalization.text("mobileDesktopError.fieldError.required", "此项为必填项。")
        case "此项还需配置。":
            return MobileLocalization.text("mobileDesktopError.fieldError.needsConfiguration", "请完成此项配置。")
        case "本机凭据已不可用，请重新核对。":
            return MobileLocalization.text("mobileDesktopError.fieldError.credentialLost", "本机凭据已不可用。请重新选择。")
        case "资料内容已变化，请重新核对这次工作。":
            return MobileLocalization.text("mobileDesktopError.fieldError.resourceChanged", "资料已变更。请重新核对这次工作。")
        case "资料在准备过程中发生变化。":
            return MobileLocalization.text("mobileDesktopError.fieldError.resourceChangedDuringSetup", "资料在准备期间已变更。")
        case "此项还需核对。":
            return MobileLocalization.text("mobileDesktopError.fieldError.checkSetting", "请核对此项。")
        case "运行环境暂不可用，请重新核对。":
            return MobileLocalization.text("mobileDesktopError.fieldError.runtimeUnavailable", "运行环境暂不可用。请重新检查。")
        case "配置格式无效。":
            return MobileLocalization.text("mobileDesktopError.fieldError.invalidForm", "无法读取这些配置。")
        case "包含当前员工没有声明的配置。":
            return MobileLocalization.text("mobileDesktopError.fieldError.unknownSettings", "部分配置项已不可用。请重新读取配置。")
        case "资料配置格式无效。":
            return MobileLocalization.text("mobileDesktopError.fieldError.invalidResourceForm", "无法读取资料配置。")
        case "资料项已变化，请重新选择。":
            return MobileLocalization.text("mobileDesktopError.fieldError.resourceSelectionChanged", "资料选项已变更。请重新选择。")
        case "请填写凭据。":
            return MobileLocalization.text("mobileDesktopError.fieldError.credentialRequired", "请输入凭据。")
        case "此项必须通过平台的资料选择、连接或凭据入口配置。":
            return MobileLocalization.text("mobileDesktopError.fieldError.privateSetting", "请使用此项的资料、连接或凭据选项。")
        case "请填写文本。":
            return MobileLocalization.text("mobileDesktopError.fieldError.textRequired", "请输入文字。")
        case "文本长度不符合要求。":
            return MobileLocalization.text("mobileDesktopError.fieldError.textLength", "请检查文字长度。")
        case "请选择有效的本机位置。":
            return MobileLocalization.text("mobileDesktopError.fieldError.invalidLocation", "请选择有效的本机位置。")
        case "请选择有效日期。":
            return MobileLocalization.text("mobileDesktopError.fieldError.invalidDate", "请选择有效日期。")
        case "选项已变化，请重新选择。":
            return MobileLocalization.text("mobileDesktopError.fieldError.optionsChanged", "可用选项已变更。请重新选择。")
        case "请填写有效数字。":
            return MobileLocalization.text("mobileDesktopError.fieldError.invalidNumber", "请输入有效数字。")
        case "数字超出允许范围。":
            return MobileLocalization.text("mobileDesktopError.fieldError.numberRange", "请输入范围内的数字。")
        case "数字精度不符合要求。":
            return MobileLocalization.text("mobileDesktopError.fieldError.numberStep", "请输入符合步长要求的数字。")
        case "请选择是或否。":
            return MobileLocalization.text("mobileDesktopError.fieldError.booleanRequired", "请选择「是」或「否」。")
        case "请选择有效且不重复的选项。":
            return MobileLocalization.text("mobileDesktopError.fieldError.invalidSelections", "请从可用选项中选择，每项只选一次。")
        case "请至少选择一项。":
            return MobileLocalization.text("mobileDesktopError.fieldError.selectionRequired", "请至少选择一项。")
        case "任务配置格式无效。", "任务配置保存编号无效。":
            return MobileLocalization.text("mobileDesktopError.taskConfigurationInvalid", "任务配置无效。")
        case "当前任务不能修改配置。", "当前任务正在执行、等待结果核对或已经结束，不能修改配置。":
            return MobileLocalization.text("mobileDesktopError.taskConfigurationLocked", "当前任务无法更改配置。")
        case "请重新读取任务配置。":
            return MobileLocalization.text("mobileDesktopError.taskConfigurationReload", "请刷新任务配置。")
        case "本任务未声明此凭据。":
            return MobileLocalization.text("mobileDesktopError.credentialNotRequested", "此任务无需此凭据。")
        case "原保存编号已用于其他任务配置。":
            return MobileLocalization.text("mobileDesktopError.taskConfigurationRequestConflict", "请核实上一次配置保存。")
        case "这项任务没有声明任务配置。":
            return MobileLocalization.text("mobileDesktopError.taskConfigurationMissing", "此任务没有可填写的配置。")
        case "只能修改当前岗位可填写的任务配置。":
            return MobileLocalization.text("mobileDesktopError.roleConfigurationOnly", "请修改当前岗位的配置。")
        case "成果文件中的图片格式无法打开。":
            return MobileLocalization.text("mobileDesktopError.deliveryImageInvalid", "此图片无法打开。")
        case "这项期望交付没有配置交付物。":
            return MobileLocalization.text("mobileDesktopError.deliveryGoalHasNoFiles", "此目标没有配置交付物。")
        case "交付文件关联的执行记录无法核对。":
            return MobileLocalization.text("mobileDesktopError.deliveryRunUnconfirmed", "无法核实交付文件的运行记录。")
        case "任务汇报不属于这个智能体团队。":
            return MobileLocalization.text("mobileDesktopError.reportDifferentTeam", "此汇报属于其他团队。")
        case "任务汇报文档归属未能确认。":
            return MobileLocalization.text("mobileDesktopError.reportOwnershipUnconfirmed", "无法核实汇报归属。")
        case "原任务汇报无法读取。":
            return MobileLocalization.text("mobileDesktopError.reportReadUnavailable", "无法读取原汇报。")
        case "任务报告已移除。":
            return MobileLocalization.text("mobileDesktopError.reportRemoved", "任务报告已移除。")
        case "只能修订已完成并已验收的任务交付正文。":
            return MobileLocalization.text("mobileDesktopError.deliveryApprovalRequired", "只有通过验收的交付正文可修订。")
        case "交付文档已更新，请重新读取后再保存。":
            return MobileLocalization.text("mobileDesktopError.deliveryEditConflict", "交付文档已更新。请刷新后再保存。")
        case "任务报告已变化，请重新打开。":
            return MobileLocalization.text("mobileDesktopError.reportChangedReopen", "报告已更新。请重新打开。")
        case "无法读取这项工作的原智能体团队版本。":
            return MobileLocalization.text("mobileDesktopError.teamVersionUnavailable", "无法读取原团队版本。")
        case "原工作与智能体团队版本不一致。":
            return MobileLocalization.text("mobileDesktopError.teamVersionChanged", "任务与当前团队版本不匹配。")
        case "智能体团队源码已有更新，请重新核对要应用的版本。", "源码在准备期间已有更新，请核对原版本。":
            return MobileLocalization.text("mobileDesktopError.teamSourceChanged", "团队源码已更新。请核实版本。")
        case "智能体团队源码入口已不存在。":
            return MobileLocalization.text("mobileDesktopError.teamSourceMissing", "团队源码已不可用。")
        case "智能体团队至少需要一个员工岗位。":
            return MobileLocalization.text("mobileDesktopError.teamNeedsRole", "团队至少需要一个员工岗位。")
        case "请先为智能体团队添加岗位，再应用运行版本。":
            return MobileLocalization.text("mobileDesktopError.teamRoleBeforeUpdate", "请添加岗位后再应用团队版本。")
        case "智能体团队运行包正在准备，请沿原操作核对。":
            return MobileLocalization.text("mobileDesktopError.teamPreparing", "团队正在准备。请核实原操作。")
        case "智能体团队控制参数无效。", "原操作编号或运行版本无效。":
            return MobileLocalization.text("mobileDesktopError.teamControlInvalid", "团队操作无效。")
        case "请选择暂停、应用更新或启动；更新必须指定已保存源码版本。":
            return MobileLocalization.text("mobileDesktopError.teamVersionRequired", "应用更新前，请先保存源码版本。")
        case "请先重新检查这次更新对在途工作的影响。", "在途工作已变化，请重新检查更新影响并确认。":
            return MobileLocalization.text("mobileDesktopError.teamUpdateRecheck", "请检查更新对进行中任务的影响。")
        case "原操作编号已用于其他控制内容。":
            return MobileLocalization.text("mobileDesktopError.teamControlConflict", "操作内容已变化。请核实原请求。")
        case "请先暂停智能体团队，并等待岗位执行确实结束后再更新或启动。":
            return MobileLocalization.text("mobileDesktopError.teamStopBeforeUpdate", "请暂停团队并等待当前岗位停止。")
        case "智能体团队运行状态已变化，请重新核对。":
            return MobileLocalization.text("mobileDesktopError.teamStateChanged", "团队状态已变化。请刷新。")
        case "岗位执行尚未确认停止，智能体团队继续保持暂停。":
            return MobileLocalization.text("mobileDesktopError.teamKeptPaused", "团队保持暂停。岗位停止待确认。")
        case "智能体团队应用版本已变化，请核对原操作。":
            return MobileLocalization.text("mobileDesktopError.teamAppliedVersionChanged", "已应用版本已变化。请核实原操作。")
        case "智能体团队不属于当前源码工程。":
            return MobileLocalization.text("mobileDesktopError.teamDifferentProject", "此团队属于其他源码工程。")
        case "员工不属于所选智能体团队版本。":
            return MobileLocalization.text("mobileDesktopError.teamEmployeeMismatch", "此员工不属于所选团队版本。")
        case "员工运行包正在准备，请沿原操作稍后核对。":
            return MobileLocalization.text("mobileDesktopError.employeeRuntimePreparing", "员工正在准备。请核实原操作。")
        case "请输入当前可读写的绝对目录。":
            return MobileLocalization.text("mobileDesktopError.directoryAbsolute", "请输入可读写的绝对路径。")
        case "工作已绑定其他文件夹。":
            return MobileLocalization.text("mobileDesktopError.directoryAlreadyBound", "任务已绑定其他文件夹。")
        case "原工作区目录无法访问。请填写可读写的目录。":
            return MobileLocalization.text("mobileDesktopError.directoryUnavailable", "无法打开原工作区。请输入可读写的路径。")
        case "任务报告附件不可用。":
            return MobileLocalization.text("mobileDesktopError.reportAttachmentUnavailable", "汇报附件已不可用。")
        case "提交已过期，请刷新待办后重试。":
            return MobileLocalization.text("mobileDesktopError.submissionExpired", "提交已过期。请刷新待办。")
        case "这项工作的签名阻塞已变化，请重新打开任务卡。":
            return MobileLocalization.text("mobileDesktopError.signingChanged", "签名状态已变化。请重新打开任务。")
        case "请先在任务卡保存项目的 Bundle ID。":
            return MobileLocalization.text("mobileDesktopError.bundleIdRequired", "请先在任务卡保存 Bundle ID。")
        default: return message
        }
    }

    var errorDescription: String? {
        switch self {
        case .nativeProgressUnavailable: return MobileLocalization.text("service.message.l117", "请在执行任务的电脑上操作。")
        case .deploymentNotConfigured: return MobileLocalization.text("service.message.l118", "云服务未配置。请安装与你的部署匹配的 App。")
        case .invalidServerURL: return MobileLocalization.text("service.message.l119", "服务器地址无效。")
        case .insecureServerURL: return MobileLocalization.text("service.message.l120", "远程连接必须使用 HTTPS。")
        case .untrustedAccountServer: return MobileLocalization.text("service.message.l121", "登录凭据仅发给此 App 配置的受信服务。")
        case .unauthorized: return MobileLocalization.text("service.message.l122", "登录已失效，请重新登录。")
        case .invalidResponse: return MobileLocalization.text("service.message.l123", "服务器返回了无法识别的数据。")
        case .desktopUnavailable: return MobileLocalization.text("service.message.l124", "正在连接电脑")
        case .snapshotPending: return MobileLocalization.text("service.message.l125", "电脑已连接，正在准备加密进展。")
        case .deviceRevoked: return MobileLocalization.text("service.message.l126", "电脑已断开。请重新扫描配对二维码。")
        case .server(let message), .taskConfigurationInvalid(let message, _): return Self.desktopErrorCopy(message)
        case .client(let notice): return notice.errorDescription
        }
    }
}

protocol MobileWorkspaceServing: Sendable {
    func fetchWorkspaces() async throws -> [MobileWorkspace]
    func fetchEntitlements(workspaceID: String) async throws -> AccountEntitlements?
    func companionInvitation() async throws -> String?
    func resetCompanionInvitation() async
}

extension MobileWorkspaceServing {
    func companionInvitation() async throws -> String? { nil }
    func resetCompanionInvitation() async {}
}

actor RelayMobileService: RunTeamsServing {
    nonisolated let supportsControl = false
    let account: AccountIdentity
    let session: URLSession
    private let workspace: (any MobileWorkspaceServing)?
    private let storageScope: String
    private var organizationID = ""
    private var linkMutation = UUID()
    private var pendingAvatars: [String: Task<Data, Error>] = [:]
    private var activeFileTransfer: String?

    private static let avatarLimit = 32 * 1024
    private static let avatarCacheLimit = 128

    init(account: AccountIdentity, workspace: (any MobileWorkspaceServing)? = nil,
         storageScope: String = "", session: URLSession = URLSession(configuration: .ephemeral)) {
        self.account = account
        self.workspace = workspace
        self.storageScope = storageScope
        self.session = session
    }

    func fetchWorkspaces() async throws -> [MobileWorkspace] {
        try await workspace?.fetchWorkspaces() ?? []
    }

    func selectWorkspace(_ id: String) async throws {
        guard id.isEmpty || UUID(uuidString: id) != nil else { throw RunTeamsServiceError.invalidResponse }
        organizationID = id
    }

    func fetchEntitlements() async throws -> AccountEntitlements? {
        try await workspace?.fetchEntitlements(workspaceID: organizationID)
    }

    nonisolated private var keychainItem: String {
        "relay-v1-" + MobileDeployment.digest(storageScope + "|" + account.id)
    }

    nonisolated var hasPairedComputer: Bool {
        SecureStore.read(account: keychainItem) != nil
    }

    func connect(_ code: String) async throws {
        guard organizationID.isEmpty else { throw RunTeamsServiceError.desktopUnavailable }
        let invitation = try CompanionLink.invitation(code)
        let mutation = UUID()
        linkMutation = mutation
        let pending = keychainItem + "-pending-" + invitation.link
        let mobile = SecureStore.read(account: pending) ?? CompanionLink.encodeToken(
            SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        )
        guard let mobileBytes = CompanionLink.decodeToken(mobile) else { throw RunTeamsServiceError.invalidResponse }
        try SecureStore.save(mobile, account: pending)
        let link = CompanionLink(origin: invitation.origin, link: invitation.link, key: invitation.key, mobile: mobile, pin: invitation.pin)
        let digest = SHA256.hash(data: mobileBytes).map { String(format: "%02x", $0) }.joined()
        _ = try await relay(link, "POST", "claim", bearer: invitation.invite, body: ["mobile_sha256": digest], expected: [204])
        guard organizationID.isEmpty, mutation == linkMutation else { throw CancellationError() }
        try SecureStore.save(String(decoding: try JSONEncoder().encode(link), as: UTF8.self), account: keychainItem)
        SecureStore.delete(account: pending)
    }

    func clearWorkspaceContent() {
        linkMutation = UUID()
        if let link = try? currentLink() {
            try? FileManager.default.removeItem(at: avatarDirectory(link))
            try? FileManager.default.removeItem(at: fileDirectory(link))
        }
        SecureStore.delete(account: keychainItem)
    }

    private func currentLink() throws -> CompanionLink {
        guard organizationID.isEmpty else { throw RunTeamsServiceError.client(MobileNotice("service.message.l127", "切换到个人工作区，查看电脑上的任务。")) }
        guard let saved = SecureStore.read(account: keychainItem) else { throw RunTeamsServiceError.desktopUnavailable }
        return try JSONDecoder().decode(CompanionLink.self, from: Data(saved.utf8))
    }

    private func relay(_ link: CompanionLink, _ method: String, _ path: String,
                       bearer: String? = nil, body: [String: Any]? = nil, expected: Set<Int>) async throws -> Data {
        try MobileDeployment.validateURL(link.origin)
        var request = URLRequest(url: link.origin.appending(path: "v1/links/" + link.id + "/" + path))
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue("Bearer " + (bearer ?? link.mobile), forHTTPHeaderField: "Authorization")
        if path == "push" { request.setValue(MobileLocalization.locale.identifier, forHTTPHeaderField: "Accept-Language") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request, delegate: MobileNoRedirect(pin: link.pin))
        guard let code = (response as? HTTPURLResponse)?.statusCode else { throw RunTeamsServiceError.invalidResponse }
        if code == 429 && path.hasPrefix("reads/") {
            throw RunTeamsServiceError.client(MobileNotice("service.message.l128", "读取请求较多，请稍后再试。"))
        }
        if code == 404 {
            let error = (try? JSONDecoder().decode(RelayFailure.self, from: data))?.error
            switch error {
            case "link_not_found": throw RunTeamsServiceError.deviceRevoked
            case "read_not_found": throw RunTeamsServiceError.client(MobileNotice("service.message.l129", "读取请求已过期，请重试。"))
            case "operation_not_found": throw RunTeamsServiceError.client(MobileNotice("service.message.l130", "这次提交已过期，请刷新任务。"))
            default: break
            }
        }
        if code == 410 && path.hasPrefix("files/") {
            throw RunTeamsServiceError.client(MobileNotice("service.message.l131", "下载已中断，可以继续下载。"))
        }
        guard expected.contains(code) else { throw RunTeamsServiceError.client(MobileNotice("service.message.l132", "暂时无法同步电脑上的任务。")) }
        return data
    }

    func fetchDashboard() async throws -> DashboardSnapshot {
        if organizationID.isEmpty, SecureStore.read(account: keychainItem) == nil, let workspace {
            let mutation = linkMutation
            if let code = try await workspace.companionInvitation(), mutation == linkMutation,
               organizationID.isEmpty, SecureStore.read(account: keychainItem) == nil {
                do {
                    try await connect(code)
                    await workspace.resetCompanionInvitation()
                } catch RunTeamsServiceError.deviceRevoked {
                    await workspace.resetCompanionInvitation()
                    throw RunTeamsServiceError.desktopUnavailable
                }
            }
        }
        let link = try currentLink()
        let data = try await relay(link, "GET", "snapshot", expected: [200, 204])
        guard !data.isEmpty else { throw RunTeamsServiceError.snapshotPending }
        let response = try MobileAPI.decoder.decode(CompanionEnvelope.self, from: data)
        let versionKey = keychainItem + "-" + link.id
        let previous = Int64(SecureStore.read(account: versionKey) ?? "") ?? 0
        guard try currentLink().id == link.id, response.revision >= previous else {
            throw RunTeamsServiceError.invalidResponse
        }
        let snapshot = try response.open(link: link, account: account)
        if response.revision > previous { try SecureStore.save(String(response.revision), account: versionKey) }
        return snapshot
    }

    private struct RelayFailure: Decodable {
        let error: String
    }

    private enum ExchangeQueue {
        case operation(token: String)
        case read
    }

    private struct QueuedAnswer: Codable {
        let operation, envelope: String
    }
    private struct DecisionStatus: Decodable {
        let state: String
        let envelope: String?
    }
    private struct DesktopReceipt: Decodable {
        let ok: Bool
        let error: String?
        let document: MobileDocumentContent?
        let avatar: AvatarReceipt?
        let taskPanel: MobileTaskPanel?
        let assistance: TaskAssistance?
        let applications: [TaskApplicationGroup]?
        let authorizationUrl: URL?
        let fieldErrors: [String: String]?
    }
    private struct AvatarReceipt: Decodable {
        let digest: String
        let image: Data
    }
    private struct TaskRequest: Codable {
        let kind, workflow, target: String
        var offset: Int? = nil
    }
    private struct Submission<Answer: Codable>: Codable {
        let sent: Double
        let answer: Answer
    }

    func pendingTaskAnswer(_ token: String) throws -> DesktopAnswer? {
        let link = try currentLink()
        guard let saved = SecureStore.read(account: operationStorage(link: link, token: token)) else { return nil }
        let queued = try JSONDecoder().decode(QueuedAnswer.self, from: Data(saved.utf8))
        let body = try link.open(queued.envelope, purpose: "operation", object: queued.operation)
        return try MobileAPI.decoder.decode(Submission<DesktopAnswer>.self, from: body).answer
    }

    func getTaskAssistance(workflow: String, original: Bool) async throws -> TaskAssistance {
        let reply = try await exchange(TaskRequest(kind: original ? "work_conversation_read" : "assistance_read", workflow: workflow, target: ""), queue: .read)
        guard let assistance = reply.assistance else { throw RunTeamsServiceError.invalidResponse }
        return assistance
    }

    func sendTaskAssistance(workflow: String, text: String, operation: UUID, original: Bool) async throws {
        let request = TaskRequest(kind: original ? "work_conversation_send" : "assistance_send", workflow: workflow, target: text)
        _ = try await exchange(request, queue: .operation(token: "assistance-" + operation.uuidString))
    }

    func getTaskApplications(workflow: String, token: String) async throws -> [TaskApplicationGroup] {
        let reply = try await exchange(TaskRequest(kind: "task_applications", workflow: workflow, target: token), queue: .read)
        guard let applications = reply.applications else { throw RunTeamsServiceError.invalidResponse }
        return applications
    }

    func connectTaskApplication(workflow: String, token: String, application: String, account: String?) async throws -> URL? {
        struct Request: Codable {
            var kind = "task_application"
            let workflow, target, application: String
            let account: String?
        }
        let request = Request(workflow: workflow, target: token, application: application, account: account)
        let queueKey = "application-\(token)-\(application)-\(account ?? "")"
        let reply = try await exchange(request, queue: .operation(token: queueKey))
        guard let url = reply.authorizationUrl else { return nil }
        guard url.scheme == "https", let host = url.host,
              ["connect.composio.dev", "app.composio.dev"].contains(host),
              url.path.hasPrefix("/link/"), url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else {
            throw RunTeamsServiceError.invalidResponse
        }
        return url
    }

    func submitAnswer(_ answer: DesktopAnswer) async throws {
        _ = try await exchange(answer, queue: .operation(token: answer.token))
    }

    func controlTask(_ action: DesktopTaskControl.Action, workflow: String, token: String) async throws {
        let request = TaskRequest(kind: action.rawValue, workflow: workflow, target: token)
        _ = try await exchange(request, queue: .operation(token: "\(action.rawValue)-\(workflow)-\(token)"))
    }

    private func operationStorage(link: CompanionLink, token: String) -> String {
        keychainItem + "-" + link.id + "-decision-" + token
    }

    private func exchange<Answer: Codable>(_ answer: Answer, queue: ExchangeQueue) async throws -> DesktopReceipt {
        let link = try currentLink()
        let storage: String?
        let read: Bool
        switch queue {
        case let .operation(token):
            storage = operationStorage(link: link, token: token)
            read = false
        case .read:
            storage = nil
            read = true
        }
        let queued: QueuedAnswer
        if let storage, let saved = SecureStore.read(account: storage) {
            queued = try JSONDecoder().decode(QueuedAnswer.self, from: Data(saved.utf8))
        } else {
            let op = UUID().uuidString.lowercased()
            let plaintext = try MobileAPI.encoder.encode(Submission(sent: Date().timeIntervalSince1970, answer: answer))
            let envelope = try link.seal(plaintext, purpose: read ? "read" : "operation", object: op)
            queued = QueuedAnswer(operation: op, envelope: envelope)
            if let storage {
                try SecureStore.save(String(decoding: try JSONEncoder().encode(queued), as: UTF8.self), account: storage)
            }
        }
        let path = (read ? "reads/" : "operations/") + queued.operation
        _ = try await relay(link, "PUT", path, body: ["envelope": queued.envelope], expected: [202])
        for _ in 0..<15 {
            guard try currentLink().id == link.id else { throw RunTeamsServiceError.deviceRevoked }
            let data = try await relay(link, "GET", path + "/receipt", expected: [200])
            let status = try JSONDecoder().decode(DecisionStatus.self, from: data)
            if status.state == "finished", let envelope = status.envelope {
                let reply = try link.open(envelope, purpose: read ? "read-receipt" : "receipt", object: queued.operation)
                let result = try MobileAPI.decoder.decode(DesktopReceipt.self, from: reply)
                if let storage { SecureStore.delete(account: storage) }
                guard try currentLink().id == link.id else { throw RunTeamsServiceError.deviceRevoked }
                if !result.ok {
                    let message = result.error ?? MobileLocalization.text("service.message.l133", "电脑未接受这次提交。")
                    if let errors = result.fieldErrors {
                        throw RunTeamsServiceError.taskConfigurationInvalid(message, errors.mapValues(RunTeamsServiceError.desktopErrorCopy))
                    }
                    throw RunTeamsServiceError.server(message)
                }
                return result
            }
            if status.state == "expired" {
                if let storage { SecureStore.delete(account: storage) }
                throw RunTeamsServiceError.client(MobileNotice("service.message.l134", "提交已过期。请刷新任务，查看最新进度。"))
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw RunTeamsServiceError.client(read ? MobileNotice("service.message.l135", "暂时无法读取任务，请稍后重试。") : MobileNotice("service.message.l136", "电脑尚未确认。再次核对会查询同一次提交。"))
    }

    func readDocument(documentID: String) async throws -> MobileDocumentContent {
        try await readDocument(documentID: documentID, offset: 0)
    }

    func readDocument(documentID: String, offset: Int) async throws -> MobileDocumentContent {
        let parts = documentID.components(separatedBy: "/")
        guard parts.count == 2 else { throw RunTeamsServiceError.invalidResponse }
        let execution = parts[1].hasPrefix("execution-")
        let request = TaskRequest(kind: execution ? "execution" : "document", workflow: parts[0],
                                  target: execution ? String(parts[1].dropFirst("execution-".count)) : documentID,
                                  offset: offset)
        let result = try await exchange(request, queue: .read)
        guard let document = result.document else { throw RunTeamsServiceError.invalidResponse }
        return document
    }

    func readTaskPanel(workflow: String, before: String? = nil) async throws -> MobileTaskPanel {
        let request = TaskRequest(kind: "task_panel", workflow: workflow, target: before ?? "")
        let result = try await exchange(request, queue: .read)
        guard let panel = result.taskPanel else { throw RunTeamsServiceError.invalidResponse }
        return panel
    }

    func readAvatar(_ reference: TaskAvatarReference) async throws -> Data {
        guard let digest = reference.avatar.digest, digest.utf8.count == 64,
              digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw RunTeamsServiceError.invalidResponse
        }
        let link = try currentLink()
        let directory = avatarDirectory(link)
        let file = directory.appending(path: digest)
        if let encrypted = try? String(contentsOf: file, encoding: .utf8),
           let image = try? link.open(encrypted, purpose: "avatar-cache", object: digest),
           !image.isEmpty, image.count <= Self.avatarLimit {
            try? (file as NSURL).setResourceValue(Date(), forKey: .contentModificationDateKey)
            return image
        }
        let key = link.id + "/" + digest
        if let pending = pendingAvatars[key] { return try await pending.value }

        let request = TaskRequest(kind: "avatar", workflow: reference.workflow, target: digest)
        let pending = Task {
            let result = try await exchange(request, queue: .read)
            guard let avatar = result.avatar, avatar.digest == digest, !avatar.image.isEmpty,
                  avatar.image.count <= Self.avatarLimit, try currentLink().id == link.id else {
                throw RunTeamsServiceError.invalidResponse
            }
            saveAvatar(avatar.image, file: file, directory: directory, link: link, digest: digest)
            return avatar.image
        }
        pendingAvatars[key] = pending
        defer { pendingAvatars.removeValue(forKey: key) }
        return try await pending.value
    }

    private func avatarDirectory(_ link: CompanionLink) -> URL {
        URL.cachesDirectory.appending(path: "RunTeamsTaskAvatars")
            .appending(path: MobileDeployment.digest(keychainItem + "|" + link.id))
    }

    private func saveAvatar(_ image: Data, file: URL, directory: URL, link: CompanionLink, digest: String) {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let encrypted = try link.seal(image, purpose: "avatar-cache", object: digest)
            try Data(encrypted.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            let entries = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
            let oldestFirst = entries.map { url in
                (url, (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            }.sorted { $0.1 < $1.1 }
            for (old, _) in oldestFirst.prefix(max(0, entries.count - Self.avatarCacheLimit)) {
                try? manager.removeItem(at: old)
            }
        } catch {
            // A cache failure does not prevent displaying the receipt we just received.
        }
    }
    func registerPushToken(_ token: String, environment: String) async throws {
        let link = try currentLink()
        _ = try await relay(link, "PUT", "push", body: ["token": token, "environment": environment], expected: [204])
    }

    func revokeDevice() async throws {
        linkMutation = UUID()
        if let link = try? currentLink() {
            try? FileManager.default.removeItem(at: avatarDirectory(link))
            try? FileManager.default.removeItem(at: fileDirectory(link))
        }
        defer { SecureStore.delete(account: keychainItem) }
        await workspace?.resetCompanionInvitation()
        guard SecureStore.read(account: keychainItem) != nil else { return }
        _ = try await relay(currentLink(), "DELETE", "device", expected: [204])
    }
    func registerLiveActivityPushToStartToken(_ token: String, environment: String) async throws { throw RunTeamsServiceError.nativeProgressUnavailable }
    func registerLiveActivityToken(_ token: String, environment: String, activityID: String, hostID: String, targetRef: String) async throws { throw RunTeamsServiceError.nativeProgressUnavailable }
    func acknowledgeLiveActivities() async throws { throw RunTeamsServiceError.nativeProgressUnavailable }
}

struct SignedOutRunTeamsService: RunTeamsServing {
    let supportsControl = false
    func fetchDashboard() async throws -> DashboardSnapshot { throw RunTeamsServiceError.unauthorized }
    func registerPushToken(_ token: String, environment: String) async throws { throw RunTeamsServiceError.unauthorized }
}

final class MobileNoRedirect: NSObject, URLSessionTaskDelegate {
    private let pin: String?

    init(pin: String? = nil) {
        self.pin = pin
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard let pin, challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust else {
            return completionHandler(.performDefaultHandling, nil)
        }
        guard let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first,
              CompanionLink.encodeToken(Data(SHA256.hash(data: SecCertificateCopyData(leaf) as Data))) == pin else {
            return completionHandler(.cancelAuthenticationChallenge, nil)
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct DownloadedTaskFile: Sendable {
    let url: URL
    let name: String
    let size: Int
}

extension RelayMobileService {
    private static let filePartSize = 1024 * 1024

    private struct FileRequest: Encodable {
        let kind, workflow: String
        var target: String? = nil
        var offset: Int? = nil
        var version: String? = nil
        var before: String? = nil
    }

    private struct FileInfo: Decodable {
        let ok: Bool
        let error: String?
        let items: [TaskDocument]?
        let hasMore: Bool?
        let name: String?
        let size: Int?
        let version: String?
        let offset: Int?
    }

    private struct SavedFile: Codable {
        let name: String
        let size: Int
        let version: String
    }

    func listTaskFiles(workflow: String, before: String?) async throws -> (items: [TaskDocument], hasMore: Bool) {
        let link = try currentLink()
        let request = FileRequest(kind: "list", workflow: workflow, before: before)
        return try await withFileTransfer(link, request) { _, info in
            guard let items = info.items, let hasMore = info.hasMore else {
                throw RunTeamsServiceError.invalidResponse
            }
            return (items, hasMore)
        }
    }

    func downloadTaskFile(_ document: TaskDocument, progress: @Sendable (Int, Int) async -> Void) async throws -> DownloadedTaskFile {
        let parts = document.id.components(separatedBy: "/")
        guard document.downloadable == true, parts.count == 2 else {
            throw RunTeamsServiceError.client(MobileNotice("service.message.l137", "这份交付物需要在电脑上打开。"))
        }

        let link = try currentLink()
        let files = FileManager.default
        let root = fileDirectory(link)
        let localID = MobileDeployment.digest("\(document.id)|\(document.revision ?? 0)|\(document.size)")
        let directory = root.appending(path: localID, directoryHint: .isDirectory)
        let metadata = directory.appending(path: "version.json")
        let partial = directory.appending(path: "partial")
        let saved = (try? Data(contentsOf: metadata)).flatMap { try? JSONDecoder().decode(SavedFile.self, from: $0) }
        if let saved, !document.isTaskReport {
            let ready = directory.appending(path: "file").appending(path: saved.name)
            if fileSize(ready) == saved.size {
                try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: directory.path)
                return DownloadedTaskFile(url: ready, name: saved.name, size: saved.size)
            }
        }

        let offset = saved == nil ? 0 : min(fileSize(partial) ?? 0, saved?.size ?? 0)
        let request = FileRequest(kind: "download", workflow: parts[0], target: document.id,
                                  offset: offset, version: saved?.version ?? "")
        return try await withFileTransfer(link, request) { transfer, info in
            guard let name = info.name, let size = info.size, let version = info.version, let start = info.offset,
                  size >= 0, start == 0 || start == offset && version == saved?.version, start <= size else {
                throw RunTeamsServiceError.invalidResponse
            }
            let local = SavedFile(name: safeDownloadName(name), size: size, version: version)
            let output = directory.appending(path: "file", directoryHint: .isDirectory)
            try files.createDirectory(at: output, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
            if start == 0 {
                if files.fileExists(atPath: partial.path) { try files.removeItem(at: partial) }
                guard files.createFile(atPath: partial.path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete]) else {
                    throw RunTeamsServiceError.client(MobileNotice("service.message.l138", "无法在手机上保存文件。"))
                }
            }
            try JSONEncoder().encode(local).write(to: metadata, options: [.atomic, .completeFileProtection])
            let stream = try FileHandle(forWritingTo: partial)
            do {
                try stream.truncate(atOffset: UInt64(start))
                try stream.seek(toOffset: UInt64(start))
                try await receiveFile(link, transfer: transfer, length: size, start: start, stream: stream, progress: progress)
                try stream.close()
            } catch {
                try? stream.close()
                throw error
            }
            let destination = output.appending(path: local.name)
            if files.fileExists(atPath: destination.path) { try files.removeItem(at: destination) }
            try files.moveItem(at: partial, to: destination)
            try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: directory.path)
            cleanFileCache(root, keeping: directory)
            return DownloadedTaskFile(url: destination, name: local.name, size: size)
        }
    }

    private func withFileTransfer<Result>(
        _ link: CompanionLink, _ request: FileRequest,
        receive: (String, FileInfo) async throws -> Result
    ) async throws -> Result {
        guard activeFileTransfer == nil else {
            throw RunTeamsServiceError.client(MobileNotice("service.message.l139", "请等当前交付物加载完成后再试。"))
        }
        let transfer = UUID().uuidString.lowercased()
        activeFileTransfer = transfer
        let path = "files/" + transfer
        defer {
            activeFileTransfer = nil
            Task { _ = try? await relay(link, "DELETE", path, expected: [204]) }
        }
        let value = try MobileAPI.encoder.encode(request)
        let envelope = try link.seal(value, purpose: "file-request", object: transfer)
        _ = try await relay(link, "PUT", path, body: ["envelope": envelope], expected: [204])
        let info = try await fileInfo(link, transfer: transfer, wait: true)
        return try await receive(transfer, info)
    }

    private func fileInfo(_ link: CompanionLink, transfer: String, wait: Bool) async throws -> FileInfo {
        struct Envelope: Decodable { let envelope: String }
        let deadline = ContinuousClock.now.advanced(by: .seconds(wait ? 30 : 1))
        repeat {
            try checkFileLink(link)
            let data = try await relay(link, "GET", "files/\(transfer)/info", expected: [200, 204])
            try checkFileLink(link)
            if !data.isEmpty {
                let sealed = try MobileAPI.decoder.decode(Envelope.self, from: data)
                let opened = try link.open(sealed.envelope, purpose: "file-info", object: transfer)
                let info = try MobileAPI.decoder.decode(FileInfo.self, from: opened)
                guard info.ok else { throw info.error.map(RunTeamsServiceError.server) ?? .client(MobileNotice("service.message.l140", "暂时无法读取交付物。")) }
                return info
            }
            try await Task.sleep(for: .milliseconds(500))
        } while ContinuousClock.now < deadline
        throw RunTeamsServiceError.client(MobileNotice("service.message.l141", "电脑未响应。请确认在线后重试。"))
    }

    private func receiveFile(
        _ link: CompanionLink, transfer: String, length: Int, start: Int, stream: FileHandle,
        progress: @Sendable (Int, Int) async -> Void
    ) async throws {
        var position = start
        var part = 0
        await progress(position, length)
        while position < length {
            try checkFileLink(link)
            let path = "files/\(transfer)/parts/\(part)"
            let deadline = ContinuousClock.now.advanced(by: .seconds(25))
            var encrypted = Data()
            repeat {
                do {
                    encrypted = try await relay(link, "GET", path, expected: [200, 204])
                } catch {
                    try checkFileLink(link)
                    _ = try await fileInfo(link, transfer: transfer, wait: false)
                    throw error
                }
                try checkFileLink(link)
                if !encrypted.isEmpty { break }
                try await Task.sleep(for: .milliseconds(250))
            } while ContinuousClock.now < deadline
            guard !encrypted.isEmpty else {
                throw RunTeamsServiceError.client(MobileNotice("service.message.l142", "电脑暂时未响应，可以继续下载。"))
            }
            let expected = min(Self.filePartSize, length - position)
            guard encrypted.count == expected + 28 else { throw RunTeamsServiceError.invalidResponse }
            let body = try link.openBytes(encrypted, purpose: "file-part", object: "\(transfer):\(part)")
            try stream.write(contentsOf: body)
            position += body.count
            part += 1
            await progress(position, length)
        }
    }

    private func checkFileLink(_ link: CompanionLink) throws {
        try Task.checkCancellation()
        guard try currentLink().id == link.id else { throw RunTeamsServiceError.deviceRevoked }
    }

    private func fileDirectory(_ link: CompanionLink) -> URL {
        URL.cachesDirectory.appending(path: "RunTeamsDeliverables")
            .appending(path: MobileDeployment.digest(link.origin.absoluteString + "|" + link.id))
    }

    private func fileSize(_ url: URL) -> Int? {
        try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
    }

    private func safeDownloadName(_ name: String) -> String {
        let component = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""
        let filtered = component.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let value = String(String.UnicodeScalarView(filtered)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let ext = (value as NSString).pathExtension
        let stem = (value as NSString).deletingPathExtension
        let shortened = String(decoding: stem.utf8.prefix(192), as: UTF8.self)
        let base = shortened.isEmpty ? MobileLocalization.text("service.message.l143", "成果") : shortened
        return ext.isEmpty ? base : base + "." + String(decoding: ext.utf8.prefix(40), as: UTF8.self)
    }

    private func cleanFileCache(_ root: URL, keeping current: URL) {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let expiry = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        let ordered = children.filter { $0 != current }.compactMap { url -> (URL, Date)? in
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
            return (url, date)
        }.sorted { $0.1 > $1.1 }
        for (index, entry) in ordered.enumerated() where index >= 15 || entry.1 < expiry {
            try? FileManager.default.removeItem(at: entry.0)
        }
    }
}
