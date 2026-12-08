import XCTest
import UIKit
import CryptoKit
@testable import RunTeamsMobile

final class LocalConnectionTests: XCTestCase {
    private struct PairingFixture: Decodable {
        let code: String
        let fileDigest: String

        enum CodingKeys: String, CodingKey {
            case code
            case fileDigest = "file_digest"
        }
    }
    private struct DesktopState: Decodable { let state: String; let answer: String? }

    func testTaskDetailProjectionSupportsCurrentAndOlderDesktops() throws {
        let link = CompanionLink(origin: URL(string: "http://127.0.0.1:18792")!, link: "fixture",
                                 key: String(repeating: "A", count: 43), mobile: "fixture")
        let account = AccountIdentity(id: "fixture", email: "", name: "已配对设备", plan: "")
        func decodeTask(_ task: String) throws -> WorkflowSummary {
            let payload = Data("""
            {"host":"测试","runs":[\(task)]}
            """.utf8)
            let sealed = try link.seal(payload, purpose: "snapshot", object: "1")
            let snapshot = try CompanionEnvelope(revision: 1, envelope: sealed).open(link: link, account: account)
            return try XCTUnwrap(snapshot.workflows.first)
        }
        let base = """
        "id":"7","title":"核对发布材料","state":"needs_approval",
        "pipeline":"发布","employee":"验收员","cursor_key":"review",
        "created_at":"2026-12-04T01:00:00Z","updated_at":"2026-12-04T01:10:00Z"
        """
        let legacy = try decodeTask("{\(base)}")
        XCTAssertNil(legacy.objective)
        XCTAssertNil(legacy.executions)

        let current = """
        {\(base),"objective":"确认签名有效","executions":[
          {"id":"9","position_name":"验证签名","state":"completed",
           "summary":"签名已通过验证","updated_at":"2026-12-04T01:05:00Z"}
        ]}
        """
        let run = try decodeTask(current)
        XCTAssertEqual(run.id, legacy.id)
        XCTAssertEqual(run.status, "waiting")
        XCTAssertEqual(run.objective, "确认签名有效")
        let execution = try XCTUnwrap(run.executions?.first)
        XCTAssertEqual(execution.positionName, "验证签名")
        XCTAssertEqual(execution.summary, "签名已通过验证")
        XCTAssertEqual(execution.statusLabel, "已完成")
    }

    private func fixture<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        let url = URL(string: "http://127.0.0.1:18793/" + path)!
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(type, from: data)
    }

    @MainActor
    private func waitForDesktopTask(_ model: AppModel, until ready: (WorkflowSummary) -> Bool) async throws -> WorkflowSummary {
        for _ in 0..<24 {
            if let run = model.snapshot?.workflows.first, ready(run) { return run }
            try await Task.sleep(for: .milliseconds(500))
            await model.refreshInBackground()
        }
        throw RunTeamsServiceError.snapshotPending
    }

    @MainActor
    func testLocalDesktopSnapshotAndTwoWayDecisions() async throws {
        let setup = try await fixture("fixture", as: PairingFixture.self)
        let model = AppModel()
        await model.bootstrap()
        if model.isDeviceSession { await model.disconnectComputer() }

        let paired = await model.connectComputer(setup.code)
        XCTAssertTrue(paired, model.commandErrorMessage ?? "")
        XCTAssertTrue(model.isDeviceSession)
        XCTAssertNil(model.signedInAccount)
        XCTAssertFalse(model.canLogIn)

        let reopened = AppModel()
        await reopened.bootstrap()
        XCTAssertTrue(reopened.isDeviceSession)
        XCTAssertNil(reopened.accountEntitlements)
        let blocked = try await waitForDesktopTask(reopened) { $0.decision?.kind == "respond" }
        let question = try XCTUnwrap(blocked.decision)
        XCTAssertTrue(reopened.canAnswerDesktop)
        XCTAssertEqual(question.question, "报告使用哪个范围？")
        XCTAssertEqual(question.options.first?.label, "本周数据")
        XCTAssertEqual(blocked.employeeAvatar?.preset, "colleague:colleague-001")
        XCTAssertNotNil(UIImage(named: "task-avatar-colleague-colleague-001"))
        let avatar = try XCTUnwrap(blocked.pipelineAvatar?.onWorkflow(blocked.id))
        XCTAssertNotNil(avatar.avatar.digest)
        let image = await reopened.readTaskAvatar(avatar)
        let thumbnail = try XCTUnwrap(image.flatMap { UIImage(data: $0) })
        XCTAssertEqual(thumbnail.size, CGSize(width: 128, height: 128))
        let cached = await reopened.readTaskAvatar(avatar)
        XCTAssertEqual(cached, image)
        let attachment = try XCTUnwrap(blocked.documents?.first { $0.fileExtension == "zip" })
        XCTAssertEqual(attachment.downloadable, true)
        XCTAssertFalse(attachment.readable)
        let listed = try await reopened.listTaskFiles(workflow: blocked.id, before: nil)
        let attachmentIndex = try XCTUnwrap(listed.items.firstIndex(of: attachment))
        let older = try await reopened.listTaskFiles(workflow: blocked.id, before: attachment.id)
        XCTAssertEqual(older.items, Array(listed.items.suffix(from: attachmentIndex + 1)))
        let firstChunk = expectation(description: "收到首个文件分块")
        let interrupted = Task {
            try await reopened.downloadTaskFile(attachment) { received, _ in
                if received == 1024 * 1024 {
                    firstChunk.fulfill()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
        await fulfillment(of: [firstChunk], timeout: 20)
        interrupted.cancel()
        do {
            _ = try await interrupted.value
            XCTFail("暂停后仍完成了下载")
        } catch {
            XCTAssertTrue(error is CancellationError, String(describing: error))
        }
        let resumed = expectation(description: "从已保存的分块继续")
        let file = try await reopened.downloadTaskFile(attachment) { received, _ in
            if received == 1024 * 1024 { resumed.fulfill() }
            XCTAssertGreaterThanOrEqual(received, 1024 * 1024)
        }
        await fulfillment(of: [resumed], timeout: 1)
        XCTAssertEqual(file.name, "验收附件.zip")
        let bytes = try Data(contentsOf: file.url)
        XCTAssertEqual(bytes.count, attachment.size)
        XCTAssertEqual(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(), setup.fileDigest)
        try await reopened.answerDesktop(.init(workflow: blocked.id, token: question.token,
                                           choice: "本周数据", response: "", fields: [:]))
        let replied = try await fixture("state", as: DesktopState.self)
        XCTAssertEqual(replied.state, "needs_approval")
        XCTAssertEqual(replied.answer, "选择：本周数据")
        let approval = try await waitForDesktopTask(reopened) { $0.decision?.kind == "decide" }
        let review = try XCTUnwrap(approval.decision)
        XCTAssertEqual(review.question, "签发这份报告？")
        try await reopened.answerDesktop(.init(workflow: blocked.id, token: review.token,
                                           choice: "approved", response: "", fields: [:]))
        let approved = try await fixture("state", as: DesktopState.self)
        XCTAssertEqual(approved.state, "completed")
        let finished = try await waitForDesktopTask(reopened) { $0.decision == nil }
        XCTAssertEqual(finished.id, blocked.id)

        await reopened.disconnectComputer()
        let disconnected = AppModel()
        await disconnected.bootstrap()
        XCTAssertEqual(disconnected.authState, .signedOut)
        XCTAssertNil(disconnected.snapshot)
    }
}
