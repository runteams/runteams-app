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
    @Published private(set) var loginErrorMessage: String?
    @Published var errorMessage: String?
    @Published var commandErrorMessage: String?
    @Published private(set) var authState: AccountAuthState = .restoring
    @Published private(set) var isAuthenticating = false
    @Published private(set) var connectionNotice: String?
    @Published private(set) var isWaitingForDesktop = false
    @Published private(set) var availableWorkspaces: [MobileWorkspace] = []
    @Published private(set) var workspaceAccessEnded = false
    @Published private(set) var selectedWorkspaceID = ""
    private var workspaceRequestID = UUID()
    @Published private(set) var accountEntitlements: AccountEntitlements?
    @Published private(set) var isCheckingEntitlements = false

    @Published private var pairedDevice: RelayMobileService?
    private var accountClient: any RunTeamsServing

    private var service: any RunTeamsServing {
        if isDeviceSession, let pairedDevice { return pairedDevice }
        return accountClient
    }
    private let authService: (any AccountAuthenticating)?
    private let accountService: (AccountIdentity, (any AccountAuthenticating)?) -> any RunTeamsServing
    private let deviceService: (AccountIdentity) -> RelayMobileService
    private var refreshScope: UUID?
    private var pendingPushToken: (token: String, environment: String)?
    private var registeredPushToken: String?
    private var lastPushAttempt = Date.distantPast
    private var pendingPushToStartToken: (token: String, environment: String)?
    private var pendingLiveActivityTokens: [String: LiveActivityRegistration] = [:]
    private var lastEntitlementRead = Date.distantPast
    private var entitlementRequestID = UUID()
    private let usesInjectedService: Bool
    private static let deviceSessionKey = "runteams.mobile.device-session"
    private static let deviceAccount = AccountIdentity(id: "paired-device", email: "", name: "已配对设备", plan: "")

    init(
        service: (any RunTeamsServing)? = nil,
        authService: (any AccountAuthenticating)? = nil,
        accountService: @escaping (AccountIdentity, (any AccountAuthenticating)?) -> any RunTeamsServing = AppEdition.accountService,
        deviceService: @escaping (AccountIdentity) -> RelayMobileService = { RelayMobileService(account: $0) }
    ) {
        self.authService = authService ?? AppEdition.accountAuth()
        self.accountService = accountService
        self.deviceService = deviceService
        self.usesInjectedService = service != nil
        if let service {
            self.accountClient = service
            return
        }

        self.accountClient = SignedOutRunTeamsService()
    }

    var hasMobileAppAccess: Bool {
        if usesInjectedService || isDeviceSession { return true }
        return accountEntitlements?.includes("mobile.view") == true
    }

    var isMobileAccessPending: Bool {
        signedInAccount != nil && !usesInjectedService && !isDeviceSession && accountEntitlements == nil
    }

    var lacksWorkspaceReadAccess: Bool {
        signedInAccount != nil && !isMobileAccessPending && !hasMobileAppAccess
    }

    var canUseLiveActivities: Bool {
        guard hasMobileAppAccess else { return false }
        if isDeviceSession { return snapshot?.companionHostID != nil }
        guard let entitlements = accountEntitlements else {
            return usesInjectedService
        }
        return (service.supportsControl || snapshot?.companionHostID != nil) && entitlements.includes("mobile.live_activity")
    }

    var signedInAccount: AccountIdentity? {
        guard case .signedIn(let account) = authState else { return nil }
        return account
    }

    private var hasUpgradedAccountAccess: Bool {
        guard signedInAccount != nil else { return usesInjectedService }
        if usesInjectedService { return true }
        guard let entitlements = accountEntitlements else { return false }
        return entitlements.includes("mobile.control") || entitlements.includes("mobile.live_activity")
    }

    private var pairedAccountRelay: RelayMobileService? {
        guard !isDeviceSession, selectedWorkspaceID.isEmpty,
              let relay = accountClient as? RelayMobileService,
              relay.hasPairedComputer else { return nil }
        return relay
    }

    var hasPairedDevice: Bool { pairedDevice != nil || pairedAccountRelay != nil }
    var isDeviceSession: Bool { pairedDevice != nil && selectedWorkspaceID.isEmpty && !hasUpgradedAccountAccess }
    var dashboardSessionID: String? { isDeviceSession ? Self.deviceAccount.id : signedInAccount?.id }
    var isRestoringAccount: Bool { !isDeviceSession && authState == .restoring }

    var canLogIn: Bool {
        guard authService != nil else { return false }
        switch authState {
        case .signedOut, .codeSent: return true
        case .restoring, .signedIn: return false
        }
    }

    var canScanComputer: Bool {
        guard !isAuthenticating, selectedWorkspaceID.isEmpty else { return false }
        if isDeviceSession { return true }
        switch authState {
        case .signedOut: return true
        case .signedIn: return hasMobileAppAccess
        case .restoring, .codeSent: return false
        }
    }

    func load(reportErrors: Bool = true) async {
        guard hasMobileAppAccess else { return }
        let workspace = workspaceRequestID
        guard refreshScope != workspace else { return }
        refreshScope = workspace
        isLoading = snapshot == nil
        defer {
            if refreshScope == workspace {
                isLoading = false
                refreshScope = nil
            }
        }
        let actor = dashboardSessionID
        do {
            let fetched = try await service.fetchDashboard()
            guard actor == dashboardSessionID, workspace == workspaceRequestID, hasMobileAppAccess else { return }
            snapshot = fetched
            errorMessage = nil
            connectionNotice = nil
            isWaitingForDesktop = false
            await syncPendingPushToken()
        } catch RunTeamsServiceError.deviceRevoked {
            guard actor == dashboardSessionID, workspace == workspaceRequestID else { return }
            await service.clearWorkspaceContent()
            LiveActivityKeyStore.clearAll()
            snapshot = nil
            isWaitingForDesktop = true
            connectionNotice = RunTeamsServiceError.deviceRevoked.localizedDescription
            errorMessage = nil
        } catch RunTeamsServiceError.unauthorized {
            guard actor == dashboardSessionID, workspace == workspaceRequestID else { return }
            snapshot = nil
            if isDeviceSession {
                connectionNotice = RunTeamsServiceError.unauthorized.localizedDescription
            } else {
                accountEntitlements = nil
                lastEntitlementRead = .distantPast
                connectionNotice = "请重新确认账号及移动端权益。"
            }
        } catch RunTeamsServiceError.desktopUnavailable {
            guard actor == dashboardSessionID, workspace == workspaceRequestID else { return }
            errorMessage = nil
            connectionNotice = nil
            isWaitingForDesktop = true
        } catch RunTeamsServiceError.snapshotPending {
            guard actor == dashboardSessionID, workspace == workspaceRequestID else { return }
            errorMessage = nil
            connectionNotice = nil
            isWaitingForDesktop = true
        } catch is CancellationError {
            // SwiftUI may cancel view-bound work during normal lifecycle changes.
            // Cancellation is control flow, not a user-facing connection failure.
        } catch let error as URLError where error.code == .cancelled {
            // URLSession commonly represents task cancellation as URLError.cancelled.
        } catch {
            guard actor == dashboardSessionID, workspace == workspaceRequestID else { return }
            if reportErrors {
                errorMessage = error.localizedDescription
            } else if snapshot != nil {
                connectionNotice = "暂时无法更新，正在显示上次同步的数据。"
            }
        }
    }

    func refreshInBackground() async {
        let refreshedAccount = await refreshAccountEntitlements(force: false)
        guard hasMobileAppAccess, refreshedAccount || isDeviceSession else { return }
        await load(reportErrors: false)
    }

    func bootstrap() async {
        guard authState == .restoring, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        if !usesInjectedService, pairedDevice == nil,
           UserDefaults.standard.bool(forKey: Self.deviceSessionKey) {
            pairedDevice = deviceService(Self.deviceAccount)
        }
        guard let authService else {
            authState = .signedOut
            if isDeviceSession { await load() }
            return
        }
        do {
            if let account = try await authService.restoreSession() {
                await activateAccount(account)
            } else {
                authState = .signedOut
                if isDeviceSession { await load() }
            }
        } catch {
            // A transient failure must keep the durable account session for retry.
            if isDeviceSession {
                await load()
            } else {
                connectionNotice = "暂时无法连接登录服务。"
                errorMessage = nil
            }
        }
    }

    func requestLoginCode(email: String) async -> Bool {
        guard let authService, canLogIn, !isAuthenticating else { return false }
        loginErrorMessage = nil
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            let normalizedEmail = try await authService.requestOTP(email: email)
            authState = .codeSent(email: normalizedEmail)
            return true
        } catch {
            loginErrorMessage = error.localizedDescription
            return false
        }
    }

    func verifyLoginCode(_ code: String) async -> Bool {
        guard case .codeSent(let email) = authState, let authService, !isAuthenticating else { return false }
        loginErrorMessage = nil
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            let account = try await authService.verifyOTP(email: email, code: code)
            await activateAccount(account)
            return true
        } catch {
            loginErrorMessage = error.localizedDescription
            return false
        }
    }

    func clearLoginError() { loginErrorMessage = nil }

    func changeLoginEmail() {
        guard case .codeSent = authState, !isAuthenticating else { return }
        loginErrorMessage = nil
        authState = .signedOut
    }

    func signOut() async {
        guard signedInAccount != nil, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let keepDashboard = isDeviceSession
        try? await accountClient.selectWorkspace("")
        try? await accountClient.revokeDevice()
        await authService?.logout()
        accountClient = SignedOutRunTeamsService()
        availableWorkspaces = []
        workspaceAccessEnded = false
        selectedWorkspaceID = ""
        entitlementRequestID = UUID()
        isCheckingEntitlements = false
        accountEntitlements = nil
        lastEntitlementRead = .distantPast
        authState = .signedOut
        if !keepDashboard {
            resetDashboard()
            if isDeviceSession { await load() }
        }
    }

    func disconnectComputer() async {
        let accountRelay = pairedAccountRelay
        guard (pairedDevice != nil || accountRelay != nil), !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let wasDevice = isDeviceSession
        if let accountRelay {
            try? await accountRelay.revokeDevice()
        }
        if let pairedDevice {
            try? await pairedDevice.revokeDevice()
            self.pairedDevice = nil
            UserDefaults.standard.removeObject(forKey: Self.deviceSessionKey)
        }
        objectWillChange.send()
        if wasDevice {
            resetDashboard()
            if hasMobileAppAccess { await load() }
        } else if accountRelay != nil {
            resetDashboard()
            isWaitingForDesktop = true
        }
    }

    private func resetDashboard() {
        workspaceRequestID = UUID()
        refreshScope = nil
        isLoading = false
        LiveActivityKeyStore.clearAll()
        pendingLiveActivityTokens.removeAll()
        pendingPushToStartToken = nil
        registeredPushToken = nil
        lastPushAttempt = .distantPast
        commandErrorMessage = nil
        errorMessage = nil
        connectionNotice = nil
        snapshot = nil
        isWaitingForDesktop = false
    }

    var canAnswerDesktop: Bool {
        if usesInjectedService { return service.supportsControl }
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

    func controlTask(_ action: DesktopTaskControl.Action, run: WorkflowSummary) async throws {
        let scope = workspaceRequestID
        guard canAnswerDesktop, let control = run.taskControl, control.action == action,
              let token = control.token, snapshot?.workflows.first(where: { $0.id == run.id })?.taskControl == control else {
            throw RunTeamsServiceError.nativeProgressUnavailable
        }
        try await service.controlTask(action, workflow: run.id, token: token)
        guard scope == workspaceRequestID else { throw CancellationError() }
        await refreshSnapshotAfterCommand()
    }

    /// 审批要能读到在批什么：正文按需取，不进快照同步。
    func readTaskAvatar(_ reference: TaskAvatarReference) async -> Data? {
        guard hasMobileAppAccess, let desktop = service as? RelayMobileService else { return nil }
        let host = snapshot?.companionHostID
        let workspace = workspaceRequestID
        let image = try? await desktop.readAvatar(reference)
        guard host == snapshot?.companionHostID, workspace == workspaceRequestID,
              hasMobileAppAccess else { return nil }
        return image
    }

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

    func readTaskPanel(workflow: String, before: String? = nil) async throws -> MobileTaskPanel {
        guard hasMobileAppAccess, let desktop = service as? RelayMobileService else {
            throw RunTeamsServiceError.desktopUnavailable
        }
        let scope = workspaceRequestID
        let result = try await desktop.readTaskPanel(workflow: workflow, before: before)
        guard scope == workspaceRequestID, hasMobileAppAccess else { throw RunTeamsServiceError.deviceRevoked }
        return result
    }

    func listTaskFiles(workflow: String, before: String?) async throws -> (items: [TaskDocument], hasMore: Bool) {
        guard hasMobileAppAccess, let desktop = service as? RelayMobileService else {
            throw RunTeamsServiceError.desktopUnavailable
        }
        let scope = workspaceRequestID
        let result = try await desktop.listTaskFiles(workflow: workflow, before: before)
        guard scope == workspaceRequestID, hasMobileAppAccess else { throw RunTeamsServiceError.deviceRevoked }
        return result
    }

    func downloadTaskFile(_ document: TaskDocument, progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> DownloadedTaskFile {
        guard hasMobileAppAccess, let desktop = service as? RelayMobileService else {
            throw RunTeamsServiceError.desktopUnavailable
        }
        let scope = workspaceRequestID
        let result = try await desktop.downloadTaskFile(document, progress: progress)
        guard scope == workspaceRequestID, hasMobileAppAccess else { throw RunTeamsServiceError.deviceRevoked }
        return result
    }

    private func refreshSnapshotAfterCommand() async {
        let scope=workspaceRequestID
        guard let refreshed = try? await service.fetchDashboard() else { return }
        guard scope == workspaceRequestID, hasMobileAppAccess else { return }
        if refreshed.snapshotVersion >= (snapshot?.snapshotVersion ?? .min) {
            snapshot = refreshed
        }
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
        guard hasMobileAppAccess, snapshot != nil else { return }
        try? await service.acknowledgeLiveActivities()
    }

    var selectedWorkspaceName: String {
        availableWorkspaces.first(where: { $0.id == selectedWorkspaceID })?.name ?? "选择工作区"
    }

    func selectWorkspace(_ id: String) async {
        guard signedInAccount != nil, id != selectedWorkspaceID, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            try await accountClient.selectWorkspace(id)
            resetDashboard()
            entitlementRequestID = UUID()
            accountEntitlements = nil
            selectedWorkspaceID = id
            workspaceAccessEnded = false
            let refreshedAccount = await refreshAccountEntitlements()
            if hasMobileAppAccess, refreshedAccount || isDeviceSession { await load() }
        } catch {
            connectionNotice = error.localizedDescription
        }
    }

    func connectComputer(_ qrPayload: String) async -> Bool {
        guard canScanComputer else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let mobile: RelayMobileService
        let guest = signedInAccount == nil || isDeviceSession
        if guest {
            mobile = pairedDevice ?? deviceService(Self.deviceAccount)
        } else {
            guard let client = accountClient as? RelayMobileService else { return false }
            mobile = client
        }
        do {
            try await mobile.connect(qrPayload)
            resetDashboard()
            if guest {
                UserDefaults.standard.set(true, forKey: Self.deviceSessionKey)
                pairedDevice = mobile
            }
            await load()
            return true
        } catch {
            commandErrorMessage = error.localizedDescription
            return false
        }
    }

    private func syncPendingPushToken() async {
        guard hasMobileAppAccess, snapshot != nil, selectedWorkspaceID.isEmpty,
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
        guard hasMobileAppAccess, !isDeviceSession else { return }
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

    private func activateAccount(_ account: AccountIdentity) async {
        let wasDevice = isDeviceSession
        if !usesInjectedService { accountClient = accountService(account, authService) }
        authState = .signedIn(account)
        let refreshedAccount = await refreshAccountEntitlements()
        if wasDevice && !isDeviceSession { resetDashboard() }
        if hasMobileAppAccess, refreshedAccount || isDeviceSession {
            await load()
            await syncPendingLiveActivityTokens()
        }
    }

    @discardableResult
    func refreshAccountEntitlements(force: Bool = true) async -> Bool {
        guard !usesInjectedService, signedInAccount != nil else { return true }
        if !force && accountEntitlements != nil && Date().timeIntervalSince(lastEntitlementRead) < 45 { return true }
        let actor = signedInAccount?.id
        let requestID = UUID()
        entitlementRequestID = requestID
        isCheckingEntitlements = true
        defer { if entitlementRequestID == requestID { isCheckingEntitlements = false } }
        do {
            let spaces = try await accountClient.fetchWorkspaces()
            guard actor == signedInAccount?.id, entitlementRequestID == requestID else { return false }
            availableWorkspaces = spaces
            workspaceAccessEnded = !selectedWorkspaceID.isEmpty && !spaces.contains(where: { $0.id == selectedWorkspaceID })
            guard !workspaceAccessEnded else { throw RunTeamsServiceError.unauthorized }
            let fetched = try await accountClient.fetchEntitlements()
            guard actor == signedInAccount?.id, entitlementRequestID == requestID else { return false }
            lastEntitlementRead = Date()
            accountEntitlements = fetched
            if !isDeviceSession {
                connectionNotice = nil
                errorMessage = nil
                if !hasMobileAppAccess {
                    await accountClient.clearWorkspaceContent()
                    snapshot = nil
                }
            }
            return accountEntitlements != nil
        } catch is CancellationError {
            return false
        } catch let error as URLError where error.code == .cancelled {
            return false
        } catch {
            guard actor == signedInAccount?.id, entitlementRequestID == requestID else { return false }
            accountEntitlements = nil
            if !isDeviceSession {
                connectionNotice = workspaceAccessEnded ? "组织访问已结束，请切换工作区。" : "暂时无法确认账号权益，请稍后重试。"
                snapshot = nil
                await accountClient.clearWorkspaceContent()
                errorMessage = nil
            }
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
