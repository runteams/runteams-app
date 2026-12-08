import Foundation
import CryptoKit
import UIKit
import UserNotifications

extension Notification.Name {
    static let runTeamsDidRegisterPushToken = Notification.Name("RunTeamsDidRegisterPushToken")
    static let runTeamsDidReceivePush = Notification.Name("RunTeamsDidReceivePush")
    static let runTeamsDidOpenPush = Notification.Name("RunTeamsDidOpenPush")
}

enum PushTokenStore {
    private static let account = "apns-device-token"

    static var current: String? {
        SecureStore.read(account: account)
    }

    static func save(_ token: String) {
        try? SecureStore.save(token, account: account)
    }
}

struct PushRoute: Codable, Hashable, Sendable {
    let eventId: String
    let kind: String
    let hostId: String?
    let targetRef: String?

    init(eventId: String, kind: String, hostId: String? = nil, targetRef: String? = nil) {
        self.eventId = eventId
        self.kind = kind
        self.hostId = hostId
        self.targetRef = targetRef
    }

    init(userInfo: [AnyHashable: Any]) {
        let hostId = userInfo["host_id"] as? String
        let targetRef = userInfo["target_ref"] as? String
        let legacyKind = hostId != nil && targetRef != nil ? "completed" : "update"
        self.init(
            eventId: userInfo["event_id"] as? String ?? UUID().uuidString,
            kind: userInfo["kind"] as? String ?? legacyKind,
            hostId: hostId,
            targetRef: targetRef
        )
    }

    init?(url: URL) {
        guard url.scheme == "runteams", url.host == "activity",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let hostId = components.queryItems?.first(where: { $0.name == "host_id" })?.value,
              let targetRef = components.queryItems?.first(where: { $0.name == "target_ref" })?.value,
              hostId.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil,
              targetRef.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil else {
            return nil
        }
        self.init(eventId: "live:\(targetRef)", kind: "live", hostId: hostId, targetRef: targetRef)
    }

    var title: String {
        switch kind {
        case "attention": return MobileLocalization.text("notification.l100", "任务待处理")
        case "failed": return MobileLocalization.text("notification.l101", "任务失败")
        case "live": return MobileLocalization.text("notification.l102", "任务进展")
        case "completed": return MobileLocalization.text("notification.l103", "任务已完成")
        default: return MobileLocalization.text("notification.l099", "任务有新进展")
        }
    }

    var actionTitle: String {
        switch kind {
        case "attention": return MobileLocalization.text("notification.l105", "查看并处理")
        case "failed": return MobileLocalization.text("notification.l106", "查看原因")
        case "live": return MobileLocalization.text("notification.l107", "查看运行")
        case "completed": return MobileLocalization.text("notification.l108", "查看结果")
        default: return MobileLocalization.text("notification.l104", "查看任务")
        }
    }

    static func targetReference(hostId: String, kind: String, objectId: String) -> String {
        let value = Data("\(hostId)|\(kind)|\(objectId)".utf8)
        return SHA256.hash(data: value).map { String(format: "%02x", $0) }.joined()
    }

    func matches(objectId: String) -> Bool {
        guard let hostId, let targetRef else { return false }
        return Self.targetReference(hostId: hostId, kind: kind, objectId: objectId) == targetRef
    }

    func matchingIntervention(in snapshot: DashboardSnapshot) -> Intervention? {
        guard kind == "attention" else { return nil }
        return snapshot.interventions.first(where: { matches(objectId: String($0.id)) })
    }

    func matchingRun(in snapshot: DashboardSnapshot) -> WorkflowSummary? {
        guard kind == "failed" || kind == "completed" || kind == "live" else { return nil }
        return snapshot.workflows.first(where: { matches(objectId: $0.id) })
    }
}

enum PushRouteStore {
    private static let key = "runteams.pending-push-route-v1"

    static var current: PushRoute? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PushRoute.self, from: data)
    }

    static func save(_ route: PushRoute) {
        guard let data = try? JSONEncoder().encode(route) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func clear(eventId: String) {
        guard current?.eventId == eventId else { return }
        UserDefaults.standard.removeObject(forKey: key)
    }
}

final class RunTeamsAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    let model = AppModel()
    let liveActivities = LiveActivityManager()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([])
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        PushTokenStore.save(token)
        NotificationCenter.default.post(name: .runTeamsDidRegisterPushToken, object: token)
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        let route = PushRoute(userInfo: userInfo)
        if application.applicationState == .active {
            NotificationCenter.default.post(name: .runTeamsDidReceivePush, object: route)
            completionHandler(.noData)
            return
        }
        guard route.kind == "update" else {
            completionHandler(.noData)
            return
        }
        refreshCompanion(completionHandler)
    }

    // A background fetch uses the same work as a remote notification. Simulator also uses this entry point.
    func application(
        _ application: UIApplication,
        performFetchWithCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        refreshCompanion(completionHandler)
    }

    private func refreshCompanion(_ completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        var deadline: Task<Void, Never>?
        let refresh = Task { @MainActor in
            let previous = model.snapshot?.snapshotVersion
            if model.authState == .restoring {
                await model.bootstrap()
            } else if model.dashboardSessionID != nil {
                await model.refreshInBackground()
            }
            guard !Task.isCancelled else { return }
            let changed = previous != model.snapshot?.snapshotVersion
            if let snapshot = model.snapshot, let host = snapshot.companionHostID, model.canUseLiveActivities {
                if changed { await liveActivities.reconcile(snapshot: snapshot, hostId: host, allowStart: false) }
            } else {
                if !model.isRestoringAccount && !model.isMobileAccessPending { await liveActivities.endAll() }
            }
            guard !Task.isCancelled else { return }
            deadline?.cancel()
            completionHandler(changed ? .newData : .noData)
        }
        deadline = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(25)) } catch { return }
            refresh.cancel()
            completionHandler(.failed)
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        NotificationCenter.default.post(
            name: .runTeamsDidReceivePush,
            object: PushRoute(userInfo: notification.request.content.userInfo)
        )
        return [.sound, .badge]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else { return }
        let route = PushRoute(userInfo: response.notification.request.content.userInfo)
        // A cold launch can deliver this callback before SwiftUI has installed its
        // NotificationCenter subscribers. Persist only opaque routing metadata and
        // consume it after both account restoration and snapshot decryption finish.
        PushRouteStore.save(route)
        NotificationCenter.default.post(
            name: .runTeamsDidOpenPush,
            object: route
        )
    }
}

@MainActor
final class NotificationManager: ObservableObject {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    func refresh() async {
        authorizationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
        await refresh()
        registerForRemoteNotificationsIfAuthorized()
    }

    func activate() async {
        await refresh()
        registerForRemoteNotificationsIfAuthorized()
        await clearBadge()
    }

    func clearBadge() async {
        try? await UNUserNotificationCenter.current().setBadgeCount(0)
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorized
            || authorizationStatus == .provisional
            || authorizationStatus == .ephemeral
    }

    private func registerForRemoteNotificationsIfAuthorized() {
        guard !MobileDeployment.pushEnvironment.isEmpty, isAuthorized else { return }
        UIApplication.shared.registerForRemoteNotifications()
    }
}
