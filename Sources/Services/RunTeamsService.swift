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
        case .deviceRevoked: return "电脑已断开连接，请重新扫描电脑上的配对二维码。"
        case .server(let message): return message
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
    private var readRequestsLinkID: String?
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
        if let link = try? currentLink() {
            try? FileManager.default.removeItem(at: avatarDirectory(link))
            try? FileManager.default.removeItem(at: fileDirectory(link))
        }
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
        if path.hasPrefix("reads/") {
            if code == 429 {
                throw RunTeamsServiceError.server("读取请求较多，请稍后再试。")
            }
            if code == 404 {
                let error = (try? JSONDecoder().decode(RelayFailure.self, from: data))?.error
                if error == "link_not_found" { throw RunTeamsServiceError.deviceRevoked }
                if method == "PUT" { throw ReadTransportError.unavailable }
                throw RunTeamsServiceError.server("读取请求已过期，请重试。")
            }
        }
        if code == 404 {
            if path.hasPrefix("files/") {
                throw RunTeamsServiceError.server("文件下载暂不可用，请确认电脑和中转服务已更新。")
            }
            if path.hasSuffix("/receipt") { throw RunTeamsServiceError.server("这次提交已过期，请刷新任务。") }
            throw RunTeamsServiceError.deviceRevoked
        }
        if code == 410 && path.hasPrefix("files/") {
            throw RunTeamsServiceError.server("下载已中断，可以继续下载。")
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
        readRequestsLinkID = snapshot.companionReadRequests == true ? link.id : nil
        return snapshot
    }

    private enum ReadTransportError: Error { case unavailable }

    private struct RelayFailure: Decodable {
        let error: String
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

    func hasPendingAnswer(_ token: String) -> Bool {
        guard let link = try? currentLink() else { return false }
        return SecureStore.read(account: operationStorage(link: link, token: token)) != nil
    }

    func submitAnswer(_ answer: DesktopAnswer) async throws {
        _ = try await exchange(answer, storageToken: answer.token)
    }

    func controlTask(_ action: DesktopTaskControl.Action, workflow: String, token: String) async throws {
        let request = TaskRequest(kind: action.rawValue, workflow: workflow, target: token)
        _ = try await exchange(request, storageToken: "\(action.rawValue)-\(workflow)-\(token)")
    }

    private func operationStorage(link: CompanionLink, token: String) -> String {
        keychainItem + "-" + link.id + "-decision-" + token
    }

    private func exchange<Answer: Codable>(
        _ answer: Answer, storageToken: String?, read: Bool = false
    ) async throws -> DesktopReceipt {
        let link = try currentLink()
        let storage = storageToken.map { operationStorage(link: link, token: $0) }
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
                guard result.ok else { throw RunTeamsServiceError.server(result.error ?? "电脑未接受这次提交。") }
                return result
            }
            if status.state == "expired" {
                if let storage { SecureStore.delete(account: storage) }
                throw RunTeamsServiceError.server("这次提交已过期，请刷新任务并核对最新进度。")
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw RunTeamsServiceError.server(read ? "暂时无法读取任务，请稍后重试。" : "仍在等待电脑确认。再次核对会查询同一次提交。")
    }

    private func read(_ request: TaskRequest, legacyStorage: String? = nil) async throws -> DesktopReceipt {
        let link = try currentLink()
        if readRequestsLinkID == link.id {
            do {
                return try await exchange(request, storageToken: nil, read: true)
            } catch ReadTransportError.unavailable {
                guard try currentLink().id == link.id else { throw RunTeamsServiceError.deviceRevoked }
                readRequestsLinkID = nil
            }
        }
        return try await exchange(request, storageToken: legacyStorage)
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
        let storage = execution ? nil : "document-" + MobileDeployment.digest(documentID) + "-" + String(offset)
        let result = try await read(request, legacyStorage: storage)
        guard let document = result.document else { throw RunTeamsServiceError.invalidResponse }
        return document
    }

    func readTaskPanel(workflow: String, before: String? = nil) async throws -> MobileTaskPanel {
        let request = TaskRequest(kind: "task_panel", workflow: workflow, target: before ?? "")
        let result = try await read(request)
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
            let result = try await read(request)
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
            throw RunTeamsServiceError.server("这份交付物需要在电脑上打开。")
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
                    throw RunTeamsServiceError.server("无法在手机上保存文件。")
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
            throw RunTeamsServiceError.server("请等当前交付物加载完成后再试。")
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
                guard info.ok else { throw RunTeamsServiceError.server(info.error ?? "暂时无法读取交付物。") }
                return info
            }
            try await Task.sleep(for: .milliseconds(500))
        } while ContinuousClock.now < deadline
        throw RunTeamsServiceError.server("电脑暂时未响应，请确认电脑在线后重试。")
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
                throw RunTeamsServiceError.server("电脑暂时未响应，可以继续下载。")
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
        let base = shortened.isEmpty ? "交付物" : shortened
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
