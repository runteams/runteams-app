import SwiftUI

@main
struct RunTeamsMobileApp: App {
    @UIApplicationDelegateAdaptor(RunTeamsAppDelegate.self) private var appDelegate
    var body: some Scene {
        WindowGroup { MobileWindow(model: appDelegate.model, liveActivities: appDelegate.liveActivities) }
    }
}

private struct MobileWindow: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var model: AppModel
    @ObservedObject var liveActivities: LiveActivityManager
    @StateObject private var notifications = NotificationManager()
    private let opensLiveActivityPreview = ProcessInfo.processInfo.arguments.contains(
        "--live-activity-preview"
    )
    private let opensUIPreview = ProcessInfo.processInfo.arguments.contains("--ui-preview")

    var body: some View {
        if opensLiveActivityPreview {
            NavigationStack { LiveActivityPreviewView() }
        } else if opensUIPreview {
            UIShowcaseView()
                .environmentObject(model)
                .environmentObject(notifications)
                .environmentObject(liveActivities)
        } else {
            mainContent
        }
    }

    private var mainContent: some View {
        RootView()
                .environmentObject(model)
                .environmentObject(notifications)
                .environmentObject(liveActivities)
                .task {
                    while !Task.isCancelled {
                        await model.bootstrap()
                        guard case .restoring = model.authState else { return }
                        do {
                            try await Task.sleep(for: .seconds(4))
                        } catch {
                            return
                        }
                    }
                }
                .task { await notifications.activate() }
                .task(id: "push-start:\(model.signedInAccount?.id ?? "signed-out"):\(model.canUseLiveActivities)") {
                    guard model.signedInAccount != nil,
                          model.canUseLiveActivities, model.snapshot?.companionHostID == nil else { return }
                    await liveActivities.observePushToStartTokens(
                        environment: MobileDeployment.pushEnvironment
                    ) { token, environment in
                        await model.updateLiveActivityPushToStartToken(
                            token, environment: environment
                        )
                    }
                }
                .task(id: "activities:\(model.signedInAccount?.id ?? "signed-out"):\(model.canUseLiveActivities)") {
                    guard model.signedInAccount != nil,
                          model.canUseLiveActivities, model.snapshot?.companionHostID == nil else { return }
                    await liveActivities.observeActivityTokens(
                        environment: MobileDeployment.pushEnvironment
                    ) { token, environment, activityID, hostID, targetRef, _ in
                        await model.updateLiveActivityToken(
                            token,
                            environment: environment,
                            activityID: activityID,
                            hostID: hostID,
                            targetRef: targetRef
                        )
                    }
                }
                .task(id: liveActivitySnapshotKey) {
                    guard scenePhase == .active, model.authState != .restoring, !model.isMobileAccessPending else { return }
                    guard let snapshot = model.snapshot,
                          let hostID = snapshot.companionHostID ?? model.selectedHostID,
                          model.signedInAccount != nil, model.canUseLiveActivities else {
                        await liveActivities.endAll()
                        return
                    }
                    await liveActivities.reconcile(snapshot: snapshot, hostId: hostID)
                }
                .task(id: liveActivityAcknowledgmentKey) {
                    guard scenePhase == .active,
                          model.signedInAccount != nil,
                          model.snapshot != nil else { return }
                    await model.acknowledgeLiveActivities()
                }
    }

    private var liveActivitySnapshotKey: String {
        let account = model.authState == .restoring ? "restoring" : model.signedInAccount?.id ?? "signed-out"
        return "\(scenePhase):\(account):\(model.isMobileAccessPending):\(model.snapshot?.companionHostID ?? model.selectedHostID ?? "none"):\(model.snapshot?.snapshotVersion ?? 0):\(model.canUseLiveActivities)"
    }

    private var liveActivityAcknowledgmentKey: String {
        "\(scenePhase):\(model.signedInAccount?.id ?? "signed-out"):\(model.snapshot?.snapshotVersion ?? 0)"
    }

}
