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
        let localization = MobileLocalization.shared
        let previous = localization.choice
        defer { localization.choice = previous }
        localization.choice = .simplifiedChinese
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

        let failed = base.replacingOccurrences(of: "needs_approval", with: "needs_human")
        let launch = try decodeTask("{\(failed),\"list_state\":\"attention\",\"launch_failed\":true}")
        XCTAssertEqual(launch.listState, .blocked)
        XCTAssertTrue(launch.isLaunchFailure)
        XCTAssertNil(launch.detailStatus())
        let blocked = base.replacingOccurrences(of: "needs_approval", with: "blocked")
        let recheck = try decodeTask("""
        {\(blocked),"repair_available":true,"decision":{
          "kind":"recheck","token":"4:recheck::revision","question":"","context":"",
          "options":[],"topics":[],"required_fields":[],"fields":[]
        }}
        """)
        XCTAssertNil(recheck.taskControl)
        XCTAssertEqual(recheck.decision?.kind, "recheck")
        XCTAssertEqual(recheck.repairAvailable, true)
        XCTAssertNil(recheck.detailStatus())
    }

    func testTaskStatusesUseDesktopLabelsAndKeepActionsSeparate() throws {
        let localization = MobileLocalization.shared
        let previous = localization.choice
        defer { localization.choice = previous }
        localization.choice = .simplifiedChinese
        var run = WorkflowSummary(id: "1", taskTitle: "验收", pipelineName: "", employeeName: "",
                                  positionName: "", status: "running", recentUpdate: "", startedAt: .distantPast,
                                  artifactCount: 0, events: [])
        XCTAssertEqual(run.detailStatus(), .running)
        XCTAssertEqual(run.detailStatus(requested: .pause), .pausing)
        XCTAssertEqual(run.detailStatus(requested: .resume), .resuming)
        XCTAssertTrue(try XCTUnwrap(run.detailStatus()).showsActivity)
        run.status = "paused"
        XCTAssertEqual(run.listState, .paused)
        XCTAssertNil(run.detailStatus())
        run.taskControl = .init(action: nil, token: nil, phase: .resuming)
        XCTAssertEqual(run.listState, .running)
        XCTAssertEqual(run.detailStatus(), .resuming)
        run.taskControl = nil
        run.status = WorkflowSummary.mobileStatus(for: "ready")
        XCTAssertEqual(run.listState, .ready)
        XCTAssertEqual(run.detailStatus()?.title, "等待开始")
        run.status = "succeeded"
        XCTAssertEqual(run.listState?.title, "已完成")
        XCTAssertEqual(run.detailStatus()?.title, "已完成")
        XCTAssertFalse(try XCTUnwrap(run.detailStatus()).showsActivity)
        run.status = "cancelled"
        XCTAssertNil(run.listState)
        XCTAssertEqual(run.detailStatus()?.title, "已结束")
    }

    func testExecutionRecordUsesDesktopLabels() throws {
        let localization = MobileLocalization.shared
        let previous = localization.choice
        defer { localization.choice = previous }
        let failed = TaskExecutionSummary(id: "1", positionName: nil, state: "failed",
                                          summary: nil, updatedAt: .distantPast)
        let running = TaskExecutionSummary(id: "2", positionName: nil, state: "running",
                                           summary: nil, updatedAt: .distantPast)
        let queued = TaskExecutionSummary(id: "3", positionName: nil, state: "queued",
                                          summary: nil, updatedAt: .distantPast)
        let generated = try MobileAPI.decoder.decode(TaskExecutionSummary.self, from: Data("""
        {"id":"4","state":"canceled","title":"执行已取消","title_key":"workRecords.executionCanceled",
         "summary":"这项工作还没有汇报。","summary_key":"workRecordDetail.noReport","updated_at":"2026-12-04T08:00:00Z"}
        """.utf8))
        let authored = TaskExecutionSummary(id: "5", positionName: nil, state: "completed",
                                            summary: "这项工作还没有汇报。", updatedAt: .distantPast, title: "执行已取消")
        let snapshotCanceled = TaskExecutionSummary(id: "6", positionName: "验收", state: "canceled",
                                                    summary: nil, updatedAt: .distantPast)

        localization.choice = .simplifiedChinese
        XCTAssertEqual(failed.statusLabel, "运行失败")
        XCTAssertEqual(running.statusLabel, "进行中")
        XCTAssertEqual(queued.statusLabel, "等待开始")
        XCTAssertEqual(generated.displayTitle, "执行已取消")
        XCTAssertEqual(generated.displaySummary, "这项工作还没有汇报。")
        localization.choice = .english
        XCTAssertEqual(failed.statusLabel, "Failed")
        XCTAssertEqual(running.statusLabel, "In Progress")
        XCTAssertEqual(generated.displayTitle, "Execution canceled")
        XCTAssertEqual(generated.displaySummary, "There’s no report for this work yet.")
        XCTAssertEqual(snapshotCanceled.displayTitle, generated.displayTitle)
        XCTAssertEqual(generated.document(workflow: "fixture").name, generated.displayTitle)
        XCTAssertEqual(authored.displayTitle, "执行已取消")
        XCTAssertEqual(authored.displaySummary, "这项工作还没有汇报。")
        XCTAssertEqual(MobileLocalization.text("task.history.l169", "运行记录"), "Runs")
        XCTAssertEqual(MobileLocalization.text("task.history.l171", "查看全部"), "Show all")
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
        let localization = MobileLocalization.shared
        let previousLanguage = localization.choice
        defer { localization.choice = previousLanguage }
        let pairedSession = reopened.dashboardSessionID
        let taskID = blocked.id
        localization.choice = .english
        XCTAssertTrue(reopened.isDeviceSession)
        XCTAssertEqual(reopened.dashboardSessionID, pairedSession)
        XCTAssertEqual(reopened.snapshot?.workflows.first?.id, taskID)
        XCTAssertEqual(reopened.snapshot?.workflows.first?.decision?.question, question.question)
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

final class LocalizationResources: XCTestCase {
    func testEnglishCountsAndArguments() {
        let localization = MobileLocalization.shared
        let previous = localization.choice
        defer { localization.choice = previous }
        localization.choice = .english
        XCTAssertEqual(MobileLocalization.text("board.l051", "fallback", 1, 7), "1 employee, 7 tasks")
        XCTAssertEqual(MobileLocalization.text("board.l051", "fallback", 0, 1), "0 employees, 1 task")
        XCTAssertEqual(MobileLocalization.live("live.overview.l011", "fallback", 1, 1), "1 task 1 active position")
        XCTAssertEqual(MobileLocalization.live("live.status.l024", "fallback", 2), "2 tasks in progress")
        XCTAssertEqual(MobileLocalization.text("task.history.l179", "fallback", 1), ", 1 item")
        XCTAssertEqual(MobileLocalization.text("common.identity.accessibility", "fallback", "Pipeline", "Fixture"), "Pipeline: Fixture")
        XCTAssertEqual(MobileLocalization.text("document.revision.l238", "fallback", 3), "Version 3 Edited by you")
        XCTAssertEqual(MobileLocalization.text("task.event.l210", "fallback", "QA"), "Returned to QA")
        localization.choice = .simplifiedChinese
        XCTAssertEqual(MobileLocalization.text("board.l051", "fallback", 7, 1), "7 名员工，1 项任务")
        XCTAssertEqual(MobileLocalization.text("task.event.l210", "fallback", "QA"), "已退回QA")
    }
}
