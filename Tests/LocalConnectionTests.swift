import XCTest
@testable import RunTeamsMobile

final class LocalConnectionTests: XCTestCase {
    private struct PairingFixture: Decodable { let code: String }
    private struct DesktopState: Decodable { let state: String; let answer: String? }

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
        if model.isDeviceSession { await model.signOut() }

        let paired = await model.pairWithoutAccount(setup.code)
        XCTAssertTrue(paired, model.commandErrorMessage ?? "")
        let blocked = try await waitForDesktopTask(model) { $0.decision?.kind == "respond" }
        let question = try XCTUnwrap(blocked.decision)
        XCTAssertTrue(model.canAnswerDesktop)
        XCTAssertEqual(question.question, "报告使用哪个范围？")
        XCTAssertEqual(question.options.first?.label, "本周数据")
        try await model.answerDesktop(.init(workflow: blocked.id, token: question.token,
                                           choice: "本周数据", response: "", fields: [:]))
        let replied = try await fixture("state", as: DesktopState.self)
        XCTAssertEqual(replied.state, "needs_approval")
        XCTAssertEqual(replied.answer, "选择：本周数据")
        let approval = try await waitForDesktopTask(model) { $0.decision?.kind == "decide" }
        let review = try XCTUnwrap(approval.decision)
        XCTAssertEqual(review.question, "签发这份报告？")
        try await model.answerDesktop(.init(workflow: blocked.id, token: review.token,
                                           choice: "approved", response: "", fields: [:]))
        let approved = try await fixture("state", as: DesktopState.self)
        XCTAssertEqual(approved.state, "completed")
        let finished = try await waitForDesktopTask(model) { $0.decision == nil }
        XCTAssertEqual(finished.id, blocked.id)
    }
}
