import Foundation
import CryptoKit

struct CompanionLink: Codable {
    let origin: URL
    let link: String
    let key: String
    let mobile: String
    var pin: String? = nil

    struct Invitation: Decodable {
        let origin: URL
        let link, key, invite: String
        let pin: String?
    }

    var id: String { link }

    static func decodeToken(_ token: String) -> Data? {
        let base64 = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padding = String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64 + padding)
    }

    static func encodeToken(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func invitation(_ code: String) throws -> Invitation {
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("rt1."), value.utf8.count < 2048,
              let bytes = decodeToken(String(value.dropFirst(4))),
              let decoded = try? JSONDecoder().decode(Invitation.self, from: bytes),
              UUID(uuidString: decoded.link)?.uuidString.lowercased() == decoded.link,
              decodeToken(decoded.key)?.count == 32, decodeToken(decoded.invite)?.count == 32,
              decoded.origin.path.isEmpty || decoded.origin.path == "/" else {
            throw RunTeamsServiceError.client(MobileNotice("companion.l037", "二维码无效。请在电脑上重新生成。"))
        }
        try MobileDeployment.validateURL(decoded.origin)
        if let pin = decoded.pin {
            guard decodeToken(pin)?.count == 32, decoded.origin.scheme == "https",
                  let host = decoded.origin.host, decoded.origin.port != nil, isPrivateIPv4(host) else {
                throw RunTeamsServiceError.invalidServerURL
            }
        }
        return decoded
    }

    private static func isPrivateIPv4(_ value: String) -> Bool {
        let octets = value.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard octets.count == 4 else { return false }
        return octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168) || (octets[0] == 169 && octets[1] == 254)
    }

    func seal(_ plaintext: Data, purpose: String, object: String) throws -> String {
        guard let body = try AES.GCM.seal(plaintext, using: symmetricKey(), authenticating: aad(purpose, object)).combined else {
            throw RunTeamsServiceError.invalidResponse
        }
        return body.base64EncodedString()
    }

    func open(_ envelope: String, purpose: String, object: String) throws -> Data {
        guard let bytes = Data(base64Encoded: envelope) else { throw RunTeamsServiceError.invalidResponse }
        return try openBytes(bytes, purpose: purpose, object: object)
    }

    func openBytes(_ bytes: Data, purpose: String, object: String) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: bytes), using: symmetricKey(),
                                authenticating: aad(purpose, object))
    }

    private func symmetricKey() throws -> SymmetricKey {
        guard let data = Self.decodeToken(key), data.count == 32 else { throw RunTeamsServiceError.invalidResponse }
        return SymmetricKey(data: data)
    }

    private func aad(_ purpose: String, _ object: String) -> Data {
        Data(["runteams-relay/v1", link, purpose, object].joined(separator: "\n").utf8)
    }
}

struct CompanionEnvelope: Decodable {
    let revision: Int64
    let envelope: String

    func open(link: CompanionLink, account: AccountIdentity) throws -> DashboardSnapshot {
        guard revision > 0 else { throw RunTeamsServiceError.invalidResponse }
        let body = try link.open(envelope, purpose: "snapshot", object: String(revision))
        let snapshot = try MobileAPI.decoder.decode(CompanionSnapshot.self, from: body)
        var dashboard = snapshot.dashboard(account: account, version: revision)
        dashboard.companionHostID = link.id.replacingOccurrences(of: "-", with: "")
        dashboard.companionAllowsControl = snapshot.canControl
        return dashboard
    }
}

private struct CompanionSnapshot: Decodable {
    struct Pipeline: Decodable {
        struct Column: Decodable {
            let key, name, kind: String
            let recordsOnly: Bool?
            let employeeKey: String?
        }
        let id, name, revision: String
        let aliases: [String]?
        let columns: [Column]?
    }

    struct Run: Decodable {
        let id, title, state, pipeline, employee, cursorKey: String
        let createdAt, updatedAt: Date
        let events: [WorkflowEvent]?
        let artifactCount, pipelineId: Int?
        let decision: DesktopDecision?
        let documents: [TaskDocument]?
        let pipelineAvatar, employeeAvatar: TaskAvatar?
        let pipelineKey, positionName, desktopStatus, projectName: String?
        let objective: String?
        let executions: [TaskExecutionSummary]?
        let taskControl: DesktopTaskControl?
        let listState, boardCursorKey: String?
        let taskPanelAvailable: Bool?
        let launchFailed, repairAvailable, workConversationAvailable: Bool?
        let taskConfiguration: DesktopDecision?
        var boardID: String? { pipelineKey ?? pipelineId.map { String($0) } }
        var positionLabel: String { positionName.flatMap { $0.isEmpty ? nil : $0 } ?? employee }
        var requiresAttention: Bool { workflow.listState == .attention }

        var workflow: WorkflowSummary {
            let status = WorkflowSummary.mobileStatus(for: state)
            let closed = ["succeeded","failed","cancelled","interrupted"].contains(status)
            return WorkflowSummary(id:id,taskTitle:title,pipelineName:pipeline,employeeName:employee,
                positionName:positionLabel,status:status,progress:nil,recentUpdate:events?.first?.title ?? "",
                startedAt:createdAt,finishedAt:closed ? updatedAt : nil,artifactCount:artifactCount ?? 0,events:events ?? [],
                updatedAt:updatedAt,desktopStatus:desktopStatus,decision:decision,documents:documents,
                pipelineAvatar: pipelineAvatar, employeeAvatar: employeeAvatar, projectName: projectName,
                objective: objective, executions: executions, taskControl: taskControl,
                desktopListState: listState, taskPanelAvailable: taskPanelAvailable,
                launchFailed: launchFailed, repairAvailable: repairAvailable,
                workConversationAvailable: workConversationAvailable, taskConfiguration: taskConfiguration)
        }
    }
    let host: String
    let runs: [Run]
    let pipelines: [Pipeline]?
    let canControl: Bool?

    func dashboard(account: AccountIdentity, version: Int64) -> DashboardSnapshot {
        let seen = Date(timeIntervalSince1970: Double(version)/1_000_000)
        let workflows = runs.map(\.workflow)
        let pipelineRuns = Dictionary(grouping: runs.filter { $0.boardID != nil }) { $0.boardID! }
        let boards = (pipelines ?? []).map { pipeline in
            let items = ([pipeline.id] + (pipeline.aliases ?? [])).flatMap { pipelineRuns[$0] ?? [] }
            let grouped = Dictionary(grouping: items) { $0.boardCursorKey ?? $0.cursorKey }
            func position(_ key: String, name: String, rows: [Run],
                          kind: String? = nil, employeeKey: String? = nil,
                          usesUnassignedName: Bool? = nil) -> PipelinePosition {
                PipelinePosition(id: key, name: name, employeeName: rows.first?.employee ?? "",
                    summary: "", tasks: rows.map { run in
                        WorkflowTask(id: run.id, title: run.title, summary: run.objective ?? "",
                            status: WorkflowSummary.mobileStatus(for: run.state), progress: nil, updatedAt: run.updatedAt,
                            artifactCount: run.artifactCount ?? 0, documents: run.documents, records: [],
                            desktopStatus: run.desktopStatus, projectName: run.projectName?.trimmingCharacters(in: .whitespacesAndNewlines))
                    }, avatar: rows.lazy.compactMap { $0.employeeAvatar?.onWorkflow($0.id) }.first,
                    kind: kind, employeeKey: employeeKey, usesUnassignedName: usesUnassignedName)
            }
            let positions: [PipelinePosition]
            if let columns = pipeline.columns {
                positions = columns.compactMap { column in
                    var rows = grouped[column.key] ?? []
                    if column.kind == "done", column.recordsOnly == true {
                        rows.removeAll { $0.state == "completed" }
                        if rows.isEmpty { return nil }
                    }
                    return position(column.key, name: column.name, rows: rows,
                                    kind: column.kind, employeeKey: column.employeeKey)
                }
            } else {
                positions = grouped.keys.sorted().map { key in
                    let rows = grouped[key] ?? []
                    let name = rows.lazy.map(\.positionLabel).first { !$0.isEmpty }
                    return position(key, name: name ?? "", rows: rows, usesUnassignedName: name == nil ? true : nil)
                }
            }
            return PipelineBoard(id: pipeline.id, name: pipeline.name, revision: pipeline.revision,
                access: .readOnly, positions: positions,
                avatar: items.lazy.compactMap { $0.pipelineAvatar?.onWorkflow($0.id) }.first)
        }
        let activity = runs.map { run in
            ActivitySummary(id: run.id, title: run.title, detail: run.workflow.statusLabel, pipelineName: run.pipeline,
                timestamp: run.updatedAt, kind: run.workflow.status)
        }
        let attention = runs.filter(\.requiresAttention).map { run in
            Intervention(id:"workflow:" + run.id,workflowId:Int(run.id),kind:run.state == "needs_human" ? "information" : run.state == "needs_approval" ? "approval" : "blocked",
                title:run.workflow.statusLabel,
                reason: [run.decision?.question, run.decision?.context].compactMap { $0 }.first { !$0.isEmpty }
                    ?? MobileLocalization.text("companion.l039", "请在电脑上处理。"), taskTitle: run.title)
        }
        return DashboardSnapshot(schemaVersion:1,snapshotVersion:version,
            account:AccountSummary(name:account.name,email:account.email,plan:account.plan),
            host:HostStatus(name:host,platform:"desktop",isOnline:Date().timeIntervalSince(seen)<90,lastSeenAt:seen,version:""),
            interventions:attention,workflows:workflows,pipelines:boards,activity:activity,syncedAt:seen)
    }
}
