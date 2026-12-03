import ActivityKit
import Foundation

@MainActor
final class LiveActivityManager: ObservableObject {
    @Published private(set) var activitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
    private var tokenObservers: [String: Task<Void, Never>] = [:]

    func observePushToStartTokens(
        environment: String,
        register: @escaping @Sendable (String, String) async -> Void
    ) async {
        guard #available(iOS 17.2, *) else { return }
        for await data in Activity<RunTeamsActivityAttributes>.pushToStartTokenUpdates {
            if Task.isCancelled { return }
            await register(data.hexString, environment)
        }
    }

    func observeActivityTokens(
        environment: String,
        register: @escaping @Sendable (
            String, String, String, String, String, String
        ) async -> Void
    ) async {
        for activity in Activity<RunTeamsActivityAttributes>.activities {
            observeToken(for: activity, environment: environment, register: register)
        }
        for await activity in Activity<RunTeamsActivityAttributes>.activityUpdates {
            if Task.isCancelled { return }
            observeToken(for: activity, environment: environment, register: register)
        }
    }

    func reconcile(snapshot: DashboardSnapshot, hostId: String, allowStart: Bool = true) async {
        activitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
        guard activitiesEnabled else { return }

        let overviewRef = targetRef(hostId: hostId)
        let hostActivities = Activity<RunTeamsActivityAttributes>.activities.filter {
            $0.attributes.hostId == hostId
        }
        for previous in Activity<RunTeamsActivityAttributes>.activities where previous.attributes.hostId != hostId {
            await previous.end(nil, dismissalPolicy: .immediate)
        }
        let activeWorkflows = snapshot.activeWorkflows.sorted(by: livePriority)
        guard !activeWorkflows.isEmpty else {
            for activity in hostActivities where activity.attributes.targetRef == overviewRef {
                await activity.end(
                    ActivityContent(state: emptyState(snapshot.snapshotVersion), staleDate: nil),
                    dismissalPolicy: .immediate
                )
            }
            return
        }

        let state = contentState(workflows: activeWorkflows, snapshotVersion: snapshot.snapshotVersion)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(120))
        if let activity = hostActivities.first(where: { $0.attributes.targetRef == overviewRef }) {
            if activity.content.state != state { await activity.update(content) }
            return
        }
        guard allowStart else { return }
        let startedAt = activeWorkflows.map(\.startedAt).min() ?? Date()
        let attributes = RunTeamsActivityAttributes(
            hostId: hostId,
            targetRef: overviewRef,
            startedAt: Int(startedAt.timeIntervalSince1970)
        )
        _ = try? Activity.request(attributes: attributes, content: content, pushType: snapshot.companionHostID == nil ? .token : nil)
    }

    func endAll() async {
        for activity in Activity<RunTeamsActivityAttributes>.activities {
            await activity.end(
                ActivityContent(state: emptyState(0), staleDate: nil),
                dismissalPolicy: .immediate
            )
        }
    }

    private func observeToken(
        for activity: Activity<RunTeamsActivityAttributes>,
        environment: String,
        register: @escaping @Sendable (
            String, String, String, String, String, String
        ) async -> Void
    ) {
        guard tokenObservers[activity.id] == nil else { return }
        let attributes = activity.attributes
        tokenObservers[activity.id] = Task {
            for await data in activity.pushTokenUpdates {
                if Task.isCancelled { return }
                await register(
                    data.hexString,
                    environment,
                    activity.id,
                    attributes.hostId,
                    attributes.targetRef,
                    "activity"
                )
            }
        }
    }

    private func targetRef(hostId: String) -> String {
        PushRoute.targetReference(hostId: hostId, kind: "live", objectId: "overview-v2")
    }

    private func contentState(
        workflows: [WorkflowSummary], snapshotVersion: Int64
    ) -> RunTeamsActivityAttributes.ContentState {
        let visible = workflows.prefix(3).map { run in
            RunTeamsActivityDisplayItem(
                id: run.id,
                title: String(run.taskTitle.prefix(80)),
                pipeline: String(run.pipelineName.prefix(32)),
                stage: String(run.positionName.prefix(32)),
                status: run.status
            )
        }
        return RunTeamsActivityAttributes.ContentState(
            status: workflows.first?.status ?? "running",
            updatedAt: Int(Date().timeIntervalSince1970),
            snapshotVersion: snapshotVersion,
            activeCount: workflows.count,
            completedCount: 0,
            overflowCount: workflows.count - visible.count,
            items: [],
            localItems: visible
        )
    }

    private func emptyState(_ snapshotVersion: Int64) -> RunTeamsActivityAttributes.ContentState {
        RunTeamsActivityAttributes.ContentState(
            status: "cancelled",
            updatedAt: Int(Date().timeIntervalSince1970),
            snapshotVersion: snapshotVersion
        )
    }

    private func livePriority(_ lhs: WorkflowSummary, _ rhs: WorkflowSummary) -> Bool {
        let priority = [
            "failed": 0, "running": 1, "pausing": 2, "queued": 3,
            "retry_wait": 4, "paused": 5, "cancelling": 6,
        ]
        let left = priority[lhs.status, default: 9]
        let right = priority[rhs.status, default: 9]
        return left == right ? lhs.startedAt > rhs.startedAt : left < right
    }
}

private extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
