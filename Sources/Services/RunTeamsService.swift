import Foundation
import CryptoKit
import Security
import ActivityKit
import OSLog
import UIKit

protocol RunTeamsServing: Sendable {
    func fetchWorkspaces() async throws -> [MobileWorkspace]
    func selectWorkspace(_ id: String) async throws
    func selectedWorkspace() async -> String
    func clearWorkspaceContent() async

    var supportsControl: Bool { get }
    func fetchEntitlements() async throws -> AccountEntitlements?
    func fetchDashboard() async throws -> DashboardSnapshot
    func perform(interventionID: String, actionID: String, response: String?) async throws
    func control(workflowID: String, action: WorkflowControlAction) async throws
    func readDocument(documentID: String) async throws -> MobileDocumentContent
    func registerPushToken(_ token: String, environment: String) async throws
    func revokeDevice() async throws
    func registerLiveActivityPushToStartToken(_ token: String, environment: String) async throws
    func registerLiveActivityToken(
        _ token: String, environment: String, activityID: String,
        hostID: String, targetRef: String
    ) async throws
    func acknowledgeLiveActivities() async throws
    func hostConnections() async -> [MobileHostConnection]
    func selectHost(_ hostID: String?) async
}

extension RunTeamsServing {
    func fetchWorkspaces() async throws -> [MobileWorkspace] { [] }
    func selectWorkspace(_ id: String) async throws {}
    func selectedWorkspace() async -> String { "" }
    func clearWorkspaceContent() async {}

    func fetchEntitlements() async throws -> AccountEntitlements? { nil }
    func hostConnections() async -> [MobileHostConnection] { [] }
    func selectHost(_ hostID: String?) async {}
    func registerLiveActivityPushToStartToken(_ token: String, environment: String) async throws {}
    func registerLiveActivityToken(
        _ token: String, environment: String, activityID: String,
        hostID: String, targetRef: String
    ) async throws {}
    func acknowledgeLiveActivities() async throws {}
    func revokeDevice() async throws {}
    func readDocument(documentID: String) async throws -> MobileDocumentContent {
        throw RunTeamsServiceError.server("当前连接不支持在手机上阅读文档。")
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

    var errorDescription: String? {
        switch self {
        case .nativeProgressUnavailable: return "请在执行任务的电脑上完成这项操作。"
        case .deploymentNotConfigured: return "尚未配置云服务，请安装与你的部署配套的客户端。"
        case .invalidServerURL: return "服务器地址无效。"
        case .insecureServerURL: return "远程连接必须使用 HTTPS。"
        case .untrustedAccountServer: return "为保护账号，登录凭据只会发送到此客户端配置的受信任服务。"
        case .unauthorized: return "登录已失效，请重新登录。"
        case .invalidResponse: return "服务器返回了无法识别的数据。"
        case .desktopUnavailable: return "正在连接你的 RunTeams 电脑。"
        case .snapshotPending: return "电脑已关联，正在准备加密工作进展。"
        case .deviceRevoked: return "电脑已断开连接，请重新输入电脑上显示的连接码。"
        case .server(let message): return message
        }
    }
}

actor DemoRunTeamsService: RunTeamsServing {
    private var snapshot = DemoData.snapshot
    nonisolated let supportsControl = true

    func fetchDashboard() async throws -> DashboardSnapshot {
        try await Task.sleep(for: .milliseconds(180))
        snapshot.syncedAt = Date()
        return snapshot
    }

    func perform(interventionID: String, actionID: String, response: String?) async throws {
        try await Task.sleep(for: .milliseconds(240))
        guard let index = snapshot.interventions.firstIndex(where: { $0.id == interventionID }) else {
            throw RunTeamsServiceError.server("这条待处理事项已不存在。")
        }
        let item = snapshot.interventions.remove(at: index)
        snapshot.activity.insert(
            ActivitySummary(
                id: UUID().uuidString,
                title: "已处理：\(item.taskTitle)",
                detail: response?.isEmpty == false ? response! : actionID.replacingOccurrences(of: "decision:", with: ""),
                pipelineName: item.pipelineName,
                timestamp: Date(),
                kind: "success"
            ),
            at: 0
        )
    }

    func readDocument(documentID: String) async throws -> MobileDocumentContent {
        try await Task.sleep(for: .milliseconds(260))
        guard let body = DemoData.documentBodies[documentID] else {
            throw RunTeamsServiceError.server("文档没有读到。")
        }
        return MobileDocumentContent(
            name: DemoData.documentNames[documentID] ?? "产物",
            content: body,
            truncated: false,
            message: "",
        )
    }


    func control(workflowID: String, action: WorkflowControlAction) async throws {
        try await Task.sleep(for: .milliseconds(200))
        guard let index = snapshot.workflows.firstIndex(where: { $0.id == workflowID }) else {
            throw RunTeamsServiceError.server("运行已不存在。")
        }
        switch action {
        case .cancel:
            snapshot.workflows[index].status = "cancelled"
            snapshot.workflows[index].finishedAt = Date()
            snapshot.workflows[index].recentUpdate = "任务已终止"
        }
    }

    func registerPushToken(_ token: String, environment: String) async throws {}
    func hostConnections() async -> [MobileHostConnection] { [] }
    func selectHost(_ hostID: String?) async {}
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

    private var keychainItem: String {
        "relay-v1-" + MobileDeployment.digest(storageScope + "|" + account.id)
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
        SecureStore.delete(account: keychainItem)
    }

    private func currentLink() throws -> CompanionLink {
        guard organizationID.isEmpty else { throw RunTeamsServiceError.server("请切换到个人空间查看电脑上的任务。") }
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
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request, delegate: MobileNoRedirect(pin: link.pin))
        guard let code = (response as? HTTPURLResponse)?.statusCode else { throw RunTeamsServiceError.invalidResponse }
        if code == 404 {
            if path.hasSuffix("/receipt") { throw RunTeamsServiceError.server("这次提交已过期，请刷新任务。") }
            throw RunTeamsServiceError.deviceRevoked
        }
        guard expected.contains(code) else { throw RunTeamsServiceError.server("暂时无法同步电脑上的任务。") }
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
    }
    private struct TaskRequest: Encodable {
        let kind, workflow, target: String
        var offset: Int? = nil
    }
    private struct Submission<Answer: Encodable>: Encodable {
        let sent: Double
        let answer: Answer
    }

    func hasPendingAnswer(_ token: String) -> Bool {
        guard let link = try? currentLink() else { return false }
        return SecureStore.read(account:keychainItem + "-" + link.id + "-decision-" + token) != nil
    }

    func submitAnswer(_ answer: DesktopAnswer) async throws {
        _ = try await exchange(answer, storageToken: answer.token)
    }

    func stop(workflow: String, token: String) async throws {
        _ = try await exchange(TaskRequest(kind: "stop", workflow: workflow, target: token), storageToken: "stop-" + token)
    }

    private func exchange<Answer: Encodable>(_ answer: Answer, storageToken: String) async throws -> DesktopReceipt {
        let link = try currentLink()
        let storage = keychainItem + "-" + link.id + "-decision-" + storageToken
        let queued: QueuedAnswer
        if let saved = SecureStore.read(account: storage) {
            queued = try JSONDecoder().decode(QueuedAnswer.self, from: Data(saved.utf8))
        } else {
            let op = UUID().uuidString.lowercased()
            let plaintext = try MobileAPI.encoder.encode(Submission(sent: Date().timeIntervalSince1970, answer: answer))
            let envelope = try link.seal(plaintext, purpose: "operation", object: op)
            queued = QueuedAnswer(operation: op, envelope: envelope)
            try SecureStore.save(String(decoding: try JSONEncoder().encode(queued), as: UTF8.self), account: storage)
        }
        let path = "operations/" + queued.operation
        _ = try await relay(link, "PUT", path, body: ["envelope": queued.envelope], expected: [202])
        for _ in 0..<15 {
            guard try currentLink().id == link.id else { throw RunTeamsServiceError.deviceRevoked }
            let data = try await relay(link, "GET", path + "/receipt", expected: [200])
            let status = try JSONDecoder().decode(DecisionStatus.self, from: data)
            if status.state == "finished", let envelope = status.envelope {
                let reply = try link.open(envelope, purpose: "receipt", object: queued.operation)
                let result = try MobileAPI.decoder.decode(DesktopReceipt.self, from: reply)
                SecureStore.delete(account: storage)
                guard try currentLink().id == link.id else { throw RunTeamsServiceError.deviceRevoked }
                guard result.ok else { throw RunTeamsServiceError.server(result.error ?? "电脑未接受这次提交。") }
                return result
            }
            if status.state == "expired" {
                SecureStore.delete(account: storage)
                throw RunTeamsServiceError.server("这次提交已过期，请刷新任务并核对最新进度。")
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw RunTeamsServiceError.server("仍在等待电脑确认。再次核对会查询同一次提交。")
    }

    func perform(interventionID: String, actionID: String, response: String?) async throws { throw RunTeamsServiceError.nativeProgressUnavailable }
    func control(workflowID: String, action: WorkflowControlAction) async throws { throw RunTeamsServiceError.nativeProgressUnavailable }
    func readDocument(documentID: String) async throws -> MobileDocumentContent {
        try await readDocument(documentID: documentID, offset: 0)
    }

    func readDocument(documentID: String, offset: Int) async throws -> MobileDocumentContent {
        let parts = documentID.components(separatedBy: "/")
        guard parts.count == 2 else { throw RunTeamsServiceError.invalidResponse }
        let request = TaskRequest(kind: "document", workflow: parts[0], target: documentID, offset: offset)
        let storage = "document-" + MobileDeployment.digest(documentID) + "-" + String(offset)
        let result = try await exchange(request, storageToken: storage)
        guard let document = result.document else { throw RunTeamsServiceError.invalidResponse }
        return document
    }
    func registerPushToken(_ token: String, environment: String) async throws {
        let link = try currentLink()
        _ = try await relay(link, "PUT", "push", body: ["token": token, "environment": environment], expected: [204])
    }

    func revokeDevice() async throws {
        linkMutation = UUID()
        defer { SecureStore.delete(account: keychainItem) }
        await workspace?.resetCompanionInvitation()
        guard SecureStore.read(account: keychainItem) != nil else { return }
        _ = try await relay(currentLink(), "DELETE", "device", expected: [204])
    }
    func registerLiveActivityPushToStartToken(_ token: String, environment: String) async throws { throw RunTeamsServiceError.nativeProgressUnavailable }
    func registerLiveActivityToken(_ token: String, environment: String, activityID: String, hostID: String, targetRef: String) async throws { throw RunTeamsServiceError.nativeProgressUnavailable }
    func acknowledgeLiveActivities() async throws { throw RunTeamsServiceError.nativeProgressUnavailable }
}

/// Signed-out startup never exposes demo records or acknowledges mutations.
struct SignedOutRunTeamsService: RunTeamsServing {
    let supportsControl = false
    func fetchDashboard() async throws -> DashboardSnapshot { throw RunTeamsServiceError.unauthorized }
    func perform(interventionID: String, actionID: String, response: String?) async throws { throw RunTeamsServiceError.unauthorized }
    func control(workflowID: String, action: WorkflowControlAction) async throws { throw RunTeamsServiceError.unauthorized }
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
