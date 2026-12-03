import Foundation

enum AccountAuthState: Equatable {
    case restoring
    case signedOut
    case codeSent(email: String)
    case signedIn(AccountIdentity)
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot: DashboardSnapshot?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published var commandErrorMessage: String?
    @Published var confirmationMessage: String?
    @Published private(set) var isDemoMode: Bool
    @Published private(set) var authState: AccountAuthState = .restoring
    @Published private(set) var isAuthenticating = false
    @Published private(set) var connectionNotice: String?
    @Published private(set) var isWaitingForDesktop = false
    @Published private(set) var availableWorkspaces: [MobileWorkspace] = []
    @Published private(set) var workspaceAccessEnded = false
    @Published private(set) var selectedWorkspaceID = ""
    private var workspaceRequestID = UUID()
    @Published private(set) var availableHosts: [MobileHostConnection] = []
    @Published private(set) var selectedHostID: String?
    @Published private(set) var accountEntitlements: AccountEntitlements?
    @Published private(set) var isCheckingEntitlements = false

    private var service: any RunTeamsServing
    private let authService: (any AccountAuthenticating)?
    private let accountService: (AccountIdentity, (any AccountAuthenticating)?) -> any RunTeamsServing
    private var refreshInFlight = false
    private var pendingPushToken: (token: String, environment: String)?
    private var registeredPushToken: String?
    private var lastPushAttempt = Date.distantPast
    private var pendingPushToStartToken: (token: String, environment: String)?
    private var pendingLiveActivityTokens: [String: LiveActivityRegistration] = [:]
    private var lastEntitlementRead = Date.distantPast
    private var entitlementRequestID = UUID()
    private let usesInjectedService: Bool
    private static let demoKey = "runteams.mobile.demo"
    private static let deviceSessionKey = "runteams.mobile.device-session"
    private static let deviceAccount = AccountIdentity(id: "paired-device", email: "", name: "已配对设备", plan: "")

    init(
        service: (any RunTeamsServing)? = nil,
        authService: (any AccountAuthenticating)? = nil,
        accountService: @escaping (AccountIdentity, (any AccountAuthenticating)?) -> any RunTeamsServing = AppEdition.accountService
    ) {
        self.authService = authService ?? AppEdition.accountAuth()
        self.accountService = accountService
        self.usesInjectedService = service != nil
        if let service {
            self.service = service
            self.isDemoMode = service is DemoRunTeamsService
            return
        }

        self.service = SignedOutRunTeamsService()
        self.isDemoMode = false
    }

    var canControl: Bool {
        guard !isCheckingEntitlements else { return false }
        guard hasMobileAppAccess, service.supportsControl else { return false }
        guard let entitlements = accountEntitlements else {
            return isDemoMode || usesInjectedService
        }
        return entitlements.includes("mobile.control")
    }

    var hasMobileAppAccess: Bool {
        if isDemoMode || usesInjectedService || isDeviceSession { return true }
        return accountEntitlements?.includes("mobile.view") == true
    }

    var isMobileAccessPending: Bool {
        signedInAccount != nil && !isDemoMode && !usesInjectedService && !isDeviceSession && accountEntitlements == nil
    }

    var lacksWorkspaceReadAccess: Bool {
        signedInAccount != nil && !isMobileAccessPending && !hasMobileAppAccess
    }

    var canUseLiveActivities: Bool {
        guard hasMobileAppAccess else { return false }
        if isDeviceSession { return snapshot?.companionHostID != nil }
        guard let entitlements = accountEntitlements else {
            return isDemoMode || usesInjectedService
        }
        return (service.supportsControl || snapshot?.companionHostID != nil) && entitlements.includes("mobile.live_activity")
    }

    var signedInAccount: AccountIdentity? {
        guard case .signedIn(let account) = authState else { return nil }
        return account
    }

    var isDeviceSession: Bool { signedInAccount == Self.deviceAccount }

    func load(reportErrors: Bool = true) async {
        guard hasMobileAppAccess else { return }
        guard !refreshInFlight else { return }
        refreshInFlight = true
        isLoading = snapshot == nil
        defer {
            isLoading = false
            refreshInFlight = false
        }
        let actor = signedInAccount?.id
        let workspace = workspaceRequestID
        do {
            let fetched = try await service.fetchDashboard()
            guard actor == signedInAccount?.id, workspace == workspaceRequestID, hasMobileAppAccess else { return }
            snapshot = fetched
            availableHosts = await service.hostConnections()
            if selectedHostID == nil || !availableHosts.contains(where: { $0.hostId == selectedHostID }) {
                selectedHostID = availableHosts.first?.hostId
            }
            errorMessage = nil
            connectionNotice = nil
            isWaitingForDesktop = false
            await syncPendingPushToken()
        } catch RunTeamsServiceError.deviceRevoked {
            guard actor == signedInAccount?.id, workspace == workspaceRequestID else { return }
            await service.clearWorkspaceContent()
            LiveActivityKeyStore.clearAll()
            snapshot = nil
            availableHosts = []
            selectedHostID = nil
            isWaitingForDesktop = true
            connectionNotice = RunTeamsServiceError.deviceRevoked.localizedDescription
            errorMessage = nil
        } catch RunTeamsServiceError.unauthorized {
            guard actor == signedInAccount?.id, workspace == workspaceRequestID else { return }
            snapshot = nil
            accountEntitlements = nil
            lastEntitlementRead = .distantPast
            connectionNotice = "请重新确认账号及移动端权益。"
        } catch RunTeamsServiceError.desktopUnavailable {
            availableHosts = await service.hostConnections()
            errorMessage = nil
            connectionNotice = nil
            isWaitingForDesktop = true
        } catch RunTeamsServiceError.snapshotPending {
            availableHosts = await service.hostConnections()
            if selectedHostID == nil {
                selectedHostID = availableHosts.first?.hostId
            }
            errorMessage = nil
            connectionNotice = nil
            isWaitingForDesktop = true
        } catch is CancellationError {
            // SwiftUI may cancel view-bound work during normal lifecycle changes.
            // Cancellation is control flow, not a user-facing connection failure.
        } catch let error as URLError where error.code == .cancelled {
            // URLSession commonly represents task cancellation as URLError.cancelled.
        } catch {
            if reportErrors {
                errorMessage = error.localizedDescription
            } else if snapshot != nil {
                connectionNotice = "暂时无法更新，正在显示上次同步的数据。"
            }
        }
    }

    func refreshInBackground() async {
        guard !isDemoMode else { return }
        guard await refreshAccountEntitlements(force: false), hasMobileAppAccess else { return }
        await load(reportErrors: false)
    }

    func bootstrap() async {
        guard authState == .restoring, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        if !AppEdition.requiresAccount && !usesInjectedService && UserDefaults.standard.bool(forKey: Self.deviceSessionKey) {
            service = RelayMobileService(account: Self.deviceAccount)
            authState = .signedIn(Self.deviceAccount)
            await load()
            return
        }
        guard let authService else { authState = .signedOut; return }
        do {
            if let account = try await authService.restoreSession() {
                try activateService(for: account)
                authState = .signedIn(account)
                connectionNotice = nil
                errorMessage = nil
                if isDemoMode {
                    await load()
                } else if await refreshAccountEntitlements(), hasMobileAppAccess {
                    await load()
                    await syncPendingLiveActivityTokens()
                }
            } else {
                authState = .signedOut
            }
        } catch {
            // A refresh-token rejection is returned as nil above and is the only
            // condition that should send the user back to login. Network startup
            // failures must keep the durable Keychain session and retry in place.
            authState = .restoring
            connectionNotice = "暂时无法连接登录服务，正在自动重试。"
            errorMessage = nil
        }
    }

    func requestLoginCode(email: String) async -> Bool {
        guard let authService else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            let normalizedEmail = try await authService.requestOTP(email: email)
            authState = .codeSent(email: normalizedEmail)
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func verifyLoginCode(_ code: String) async -> Bool {
        guard case .codeSent(let email) = authState, let authService else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            let account = try await authService.verifyOTP(email: email, code: code)
            try activateService(for: account, reconnectDevice: true)
            authState = .signedIn(account)
            errorMessage = nil
            if isDemoMode {
                await load()
            } else if await refreshAccountEntitlements(), hasMobileAppAccess {
                await load()
                await syncPendingPushToken()
                await syncPendingLiveActivityTokens()
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func changeLoginEmail() {
        guard !isAuthenticating else { return }
        authState = .signedOut
    }

    func signOut() async {
        isAuthenticating = true
        try? await service.revokeDevice()
        if !isDeviceSession { await authService?.logout() }
        UserDefaults.standard.removeObject(forKey: Self.deviceSessionKey)
        LiveActivityKeyStore.clearAll()
        service = SignedOutRunTeamsService()
        pendingLiveActivityTokens.removeAll()
        pendingPushToStartToken = nil
        pendingPushToken = nil
        registeredPushToken = nil
        lastPushAttempt = .distantPast
        isDemoMode = false
        UserDefaults.standard.removeObject(forKey: Self.demoKey)
        commandErrorMessage = nil; confirmationMessage = nil
        snapshot = nil
        availableWorkspaces = []; workspaceAccessEnded = false; selectedWorkspaceID = ""; workspaceRequestID = UUID()
        entitlementRequestID = UUID()
        accountEntitlements = nil
        availableHosts = []
        selectedHostID = nil
        isWaitingForDesktop = false
        authState = .signedOut
        isAuthenticating = false
    }

    var canAnswerDesktop: Bool {
        if isDeviceSession { return snapshot?.companionAllowsControl == true }
        return hasMobileAppAccess && selectedWorkspaceID.isEmpty && snapshot?.companionAllowsControl != false
            && accountEntitlements?.includes("mobile.control") == true
    }

    func hasPendingAnswer(_ token: String) async -> Bool {
        guard let desktop = service as? RelayMobileService else { return false }
        return await desktop.hasPendingAnswer(token)
    }

    func answerDesktop(_ answer: DesktopAnswer) async throws {
        guard canAnswerDesktop, let desktop = service as? RelayMobileService else {
            throw RunTeamsServiceError.unauthorized
        }
        try await desktop.submitAnswer(answer)
        await refreshInBackground()
    }

    func perform(intervention: Intervention, action: InterventionAction, response: String? = nil) async -> Bool {
        commandErrorMessage = nil
        let scope = workspaceRequestID
        do {
            guard await refreshAccountEntitlements(), canControl else { return false }
            try await service.perform(interventionID: intervention.id, actionID: action.id, response: response)
            guard scope == workspaceRequestID else { return false }
            confirmationMessage = "已处理“\(intervention.taskTitle)”"
            Task { await refreshSnapshotAfterCommand() }
            return true
        } catch {
            guard scope == workspaceRequestID else { return false }
            commandErrorMessage = error.localizedDescription
            errorMessage = error.localizedDescription
            return false
        }
    }

    func control(run: WorkflowSummary, action: WorkflowControlAction) async -> Bool {
        commandErrorMessage = nil
        let scope = workspaceRequestID
        do {
            if let desktop = service as? RelayMobileService {
                guard canAnswerDesktop, let token = run.stopToken else { throw RunTeamsServiceError.unauthorized }
                try await desktop.stop(workflow: run.id, token: token)
            } else {
                guard canControl else { throw RunTeamsServiceError.unauthorized }
                try await service.control(workflowID: run.id, action: action)
            }
            guard scope == workspaceRequestID else { return false }
            confirmationMessage = "任务已终止"
            Task { await refreshSnapshotAfterCommand() }
            return true
        } catch {
            guard scope == workspaceRequestID else { return false }
            commandErrorMessage = error.localizedDescription
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// 审批要能读到在批什么：正文按需取，不进快照同步。
    func readDocument(_ document: TaskDocument, offset: Int = 0) async throws -> MobileDocumentContent {
        let scope = workspaceRequestID
        let content: MobileDocumentContent
        if let desktop = service as? RelayMobileService {
            content = try await desktop.readDocument(documentID: document.id, offset: offset)
        } else {
            content = try await service.readDocument(documentID: document.id)
        }
        guard scope == workspaceRequestID else { throw RunTeamsServiceError.deviceRevoked }
        return content
    }

    private func refreshSnapshotAfterCommand() async {
        let scope=workspaceRequestID
        guard let refreshed = try? await service.fetchDashboard() else { return }
        guard scope == workspaceRequestID, hasMobileAppAccess else { return }
        if refreshed.snapshotVersion >= (snapshot?.snapshotVersion ?? .min) {
            snapshot = refreshed
        }
    }

    func useDemoMode() async {
        service = DemoRunTeamsService()
        isDemoMode = true
        UserDefaults.standard.set(true, forKey: Self.demoKey)
        await load()
    }

    func updatePushToken(_ token: String, environment: String) async {
        pendingPushToken = (token, environment)
        await syncPendingPushToken()
    }

    func updateLiveActivityPushToStartToken(_ token: String, environment: String) async {
        pendingPushToStartToken = (token, environment)
        await syncPendingLiveActivityTokens()
    }

    func updateLiveActivityToken(
        _ token: String,
        environment: String,
        activityID: String,
        hostID: String,
        targetRef: String
    ) async {
        pendingLiveActivityTokens[activityID] = LiveActivityRegistration(
            token: token,
            environment: environment,
            activityID: activityID,
            hostID: hostID,
            targetRef: targetRef
        )
        await syncPendingLiveActivityTokens()
    }

    func acknowledgeLiveActivities() async {
        guard !isDemoMode, hasMobileAppAccess, snapshot != nil else { return }
        try? await service.acknowledgeLiveActivities()
    }

    var selectedWorkspaceName: String {
        availableWorkspaces.first(where: { $0.id == selectedWorkspaceID })?.name ?? "选择工作区"
    }

    func selectWorkspace(_ id: String) async {
        commandErrorMessage = nil; confirmationMessage = nil
        workspaceRequestID = UUID(); entitlementRequestID = UUID()
        snapshot = nil; accountEntitlements = nil; availableHosts = []; selectedHostID = nil
        do {
            try await service.selectWorkspace(id)
            selectedWorkspaceID = id
            workspaceAccessEnded = false
            if await refreshAccountEntitlements(), hasMobileAppAccess { await load() }
        } catch { connectionNotice = error.localizedDescription }
    }

    func connectComputer(_ code: String) async -> Bool {
        let scope = workspaceRequestID
        guard hasMobileAppAccess, let mobile = service as? RelayMobileService else { return false }
        do {
            try await mobile.connect(code)
            guard scope == workspaceRequestID else { return false }
            snapshot = nil
            registeredPushToken = nil
            lastPushAttempt = .distantPast
            await load()
            return true
        } catch RunTeamsServiceError.snapshotPending {
            if scope == workspaceRequestID { commandErrorMessage = "电脑正在上传首份进展，请稍后再点连接。" }
            return false
        } catch {
            if scope == workspaceRequestID { commandErrorMessage = error.localizedDescription }
            return false
        }
    }

    func pairWithoutAccount(_ code: String) async -> Bool {
        guard !AppEdition.requiresAccount, authState == .signedOut, !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let client = RelayMobileService(account: Self.deviceAccount)
        do {
            try await client.connect(code)
            service = client
            UserDefaults.standard.set(true, forKey: Self.deviceSessionKey)
            authState = .signedIn(Self.deviceAccount)
            await load()
            return true
        } catch {
            commandErrorMessage = error.localizedDescription
            return false
        }
    }

    func selectHost(_ hostID: String) async {
        await service.selectHost(hostID)
        selectedHostID = hostID
        await load()
    }

    private func syncPendingPushToken() async {
        guard !isDemoMode, hasMobileAppAccess, snapshot != nil, selectedWorkspaceID.isEmpty,
              let pendingPushToken else { return }
        let tokenID = pendingPushToken.environment + "|" + pendingPushToken.token
        let scope = workspaceRequestID
        guard registeredPushToken != tokenID, Date().timeIntervalSince(lastPushAttempt) >= 30 else { return }
        lastPushAttempt = Date()
        do {
            try await service.registerPushToken(
                pendingPushToken.token,
                environment: pendingPushToken.environment
            )
            if workspaceRequestID == scope { registeredPushToken = tokenID }
        } catch {
            // Push availability is best-effort and must not block dashboard access.
        }
    }

    private func syncPendingLiveActivityTokens() async {
        guard !isDemoMode, hasMobileAppAccess else { return }
        if let pendingPushToStartToken {
            do {
                try await service.registerLiveActivityPushToStartToken(
                    pendingPushToStartToken.token,
                    environment: pendingPushToStartToken.environment
                )
                self.pendingPushToStartToken = nil
            } catch {
                // Live Activity delivery is best-effort and must never block the app.
            }
        }
        for (activityID, item) in pendingLiveActivityTokens {
            do {
                try await service.registerLiveActivityToken(
                    item.token,
                    environment: item.environment,
                    activityID: item.activityID,
                    hostID: item.hostID,
                    targetRef: item.targetRef
                )
                pendingLiveActivityTokens.removeValue(forKey: activityID)
            } catch {
                // Retain the latest token and retry after the next account refresh.
            }
        }
    }

    private func activateService(for account: AccountIdentity, reconnectDevice: Bool = false) throws {
        guard !usesInjectedService else { return }
        #if DEBUG
        if account.id == "local-debug-user" {
            service = DemoRunTeamsService()
            isDemoMode = true
            return
        }
        #endif
        service = accountService(account, authService)
        isDemoMode = false
        UserDefaults.standard.set(false, forKey: Self.demoKey)
    }

    @discardableResult
    func refreshAccountEntitlements(force: Bool = true) async -> Bool {
        guard !isDemoMode, !usesInjectedService, !isDeviceSession else { return true }
        if !force && accountEntitlements != nil && Date().timeIntervalSince(lastEntitlementRead) < 45 { return true }
        let actor = signedInAccount?.id
        let requestID = UUID()
        entitlementRequestID = requestID
        isCheckingEntitlements = true
        defer { if entitlementRequestID == requestID { isCheckingEntitlements = false } }
        do {
            let spaces = try await service.fetchWorkspaces()
            guard actor == signedInAccount?.id, entitlementRequestID == requestID else { return false }
            availableWorkspaces = spaces
            workspaceAccessEnded = !selectedWorkspaceID.isEmpty && !spaces.contains(where: { $0.id == selectedWorkspaceID })
            guard !workspaceAccessEnded else { throw RunTeamsServiceError.unauthorized }
            let fetched = try await service.fetchEntitlements()
            guard actor == signedInAccount?.id, entitlementRequestID == requestID else { return false }
            lastEntitlementRead = Date()
            accountEntitlements = fetched
            connectionNotice = nil
            errorMessage = nil
            if !hasMobileAppAccess {
                await service.clearWorkspaceContent()
                snapshot = nil
                availableHosts = []
                selectedHostID = nil
            }
            return accountEntitlements != nil
        } catch is CancellationError {
            return false
        } catch let error as URLError where error.code == .cancelled {
            return false
        } catch {
            guard actor == signedInAccount?.id, entitlementRequestID == requestID else { return false }
            connectionNotice = workspaceAccessEnded ? "组织访问已结束，请切换工作区。" : "暂时无法确认账号权益，请稍后重试。"
            accountEntitlements = nil
            snapshot = nil; availableHosts = []; selectedHostID = nil
            await service.clearWorkspaceContent()
            errorMessage = nil
            return false
        }
    }
}

private struct LiveActivityRegistration {
    let token: String
    let environment: String
    let activityID: String
    let hostID: String
    let targetRef: String
}
