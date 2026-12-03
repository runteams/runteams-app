import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case tasks
    case board
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tasks: return "任务"
        case .board: return "看板"
        case .settings: return "我的"
        }
    }

    var symbol: String {
        switch self {
        case .tasks: return "checklist"
        case .board: return "rectangle.split.3x1"
        case .settings: return "person.crop.circle"
        }
    }
}

private enum PushDestination: Identifiable {
    case intervention(Intervention)
    case run(String)

    var id: String {
        switch self {
        case .intervention(let item): return "intervention:\(item.id)"
        case .run(let id): return "run:\(id)"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var notifications: NotificationManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppSection = .tasks
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var activityPath = NavigationPath()
    @State private var activityOpenEvent: String?
    @State private var lastForegroundEvent: String?
    @State private var foregroundPush: PushRoute?
    @State private var pushDestination: PushDestination?
    @State private var pendingOpenPush: PushRoute?

    var body: some View {
        Group {
            switch model.authState {
            case .restoring:
                restoringAccountView
            case .signedOut, .codeSent:
                AppEdition.entryView()
            case .signedIn:
                if horizontalSizeClass == .regular {
                    tabletLayout
                } else {
                    phoneLayout
                }
            }
        }
        .tint(Color.accentColor)
        .alert("出现问题", isPresented: errorBinding) {
            Button("好", role: .cancel) { model.errorMessage = nil; model.commandErrorMessage = nil }
        } message: {
            Text(model.commandErrorMessage ?? model.errorMessage ?? "未知错误")
        }
        .alert("已完成", isPresented: confirmationBinding) {
            Button("好", role: .cancel) { model.confirmationMessage = nil }
        } message: {
            Text(model.confirmationMessage ?? "操作已完成")
        }
        .overlay(alignment: .top) {
            if let foregroundPush {
                ForegroundPushBanner(
                    route: foregroundPush,
                    open: {
                        self.foregroundPush = nil
                        openPush(foregroundPush)
                    },
                    dismiss: {
                        self.foregroundPush = nil
                    }
                )
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .transition(.identity)
                .zIndex(20)
            }
        }
        .sheet(item: $pushDestination) { destination in
            NavigationStack {
                switch destination {
                case .intervention(let item):
                    InterventionDetailView(intervention: item)
                case .run(let workflowID):
                    RunDetailView(workflowID: workflowID)
                }
            }
        }
        .onChange(of: model.selectedWorkspaceID) { _, _ in
            activityPath = NavigationPath()
            pushDestination = nil
        }
        .onChange(of: model.signedInAccount?.id) { _, account in
            if account == nil {
                selection = .tasks
                activityPath = NavigationPath()
                pushDestination = nil
            }
        }
        .task(id: autoRefreshKey) {
            guard scenePhase == .active,
                  model.signedInAccount != nil,
                  !model.isDemoMode else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(model.hasMobileAppAccess ? 8 : 45))
                } catch {
                    return
                }
                await model.refreshInBackground()
            }
        }
        .task(id: "account:\(model.signedInAccount?.id ?? "signed-out"):\(model.hasMobileAppAccess)") {
            guard !MobileDeployment.pushEnvironment.isEmpty, model.signedInAccount != nil, model.hasMobileAppAccess else { return }
            await notifications.refresh()
            if notifications.authorizationStatus == .notDetermined {
                await notifications.requestAuthorization()
            }
            if notifications.isAuthorized, let token = PushTokenStore.current {
                await model.updatePushToken(token, environment: MobileDeployment.pushEnvironment)
            }
            if let route = pendingOpenPush ?? PushRouteStore.current {
                openPush(route)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .runTeamsDidRegisterPushToken)) { note in
            guard let token = note.object as? String else { return }
            Task { await model.updatePushToken(token, environment: MobileDeployment.pushEnvironment) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .runTeamsDidReceivePush).receive(on: DispatchQueue.main)) { note in
            guard let route = note.object as? PushRoute else { return }
            if scenePhase == .active, lastForegroundEvent != route.eventId {
                lastForegroundEvent = route.eventId
                foregroundPush = route
            }
            Task { await model.refreshInBackground() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .runTeamsDidOpenPush).receive(on: DispatchQueue.main)) { note in
            guard let route = note.object as? PushRoute else { return }
            foregroundPush = nil
            openPush(route)
        }
        .onOpenURL { url in
            guard let route = PushRoute(url: url) else { return }
            PushRouteStore.save(route)
            openPush(route)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await notifications.clearBadge()
                await model.refreshInBackground()
            }
        }
        .onChange(of: model.snapshot?.snapshotVersion) { _, _ in
            guard let route = pendingOpenPush ?? PushRouteStore.current else { return }
            openPush(route)
        }
    }

    private var restoringAccountView: some View {
        VStack(spacing: 18) {
            BrandMark(size: 52)
            ProgressView()
            Text("正在恢复登录…")
                .font(.headline)
            if let notice = model.connectionNotice {
                Text(notice)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("立即重试") {
                    Task { await model.bootstrap() }
                }
                .buttonStyle(.bordered)
                .disabled(model.isAuthenticating)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RTTheme.page)
    }

    private var desktopConnectionView: some View {
        VStack(spacing: 0) {
            RTEmptyArtwork(illustration: .desktop, width: 224)
                .padding(.bottom, 26)
            Text(model.isDeviceSession ? "连接执行任务的电脑" : "等待电脑上线")
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(RTTheme.ink)
                .padding(.bottom, 9)
            if model.selectedWorkspaceID.isEmpty {
                if let notice = model.connectionNotice { Text(notice).font(.footnote) }
                if model.isDeviceSession {
                    ComputerLinkForm()
                } else {
                    Text("请在官方桌面端登录同一 RunTeams 账号，并保持电脑在线。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    DisclosureGroup("连接公开版桌面") { ComputerLinkForm() }
                        .padding(.top, 12)
                }
            } else {
                Text("请在「我的」里切换到个人空间，连接保存任务的电脑。")
            }
            Button("立即重试") { Task { await model.load() } }
                .buttonStyle(RTActionStyle(kind: .ghost))
                .disabled(model.isLoading)
                .padding(.top, 20)
            if let account = model.signedInAccount {
                Button("退出账号 " + account.email) { Task { await model.signOut() } }
                    .font(.footnote)
            }
        }
        .frame(maxWidth: 420)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RTTheme.page)
    }

    private var mobileAccessCheckView: some View {
        VStack(spacing: 18) {
            BrandMark(size: 52)
            if model.workspaceAccessEnded {
                RTUnavailableState(
                    title: "组织访问已结束",
                    message: "请在「我的」里选择其他工作区。",
                    illustration: .organization
                )
            } else if model.isCheckingEntitlements && model.connectionNotice == nil {
                ProgressView()
                Text("正在确认账号权益…")
                    .font(.headline)
            } else {
                RTLoadFailure(title: "暂时无法确认账号权益", size: .modal, busy: model.isCheckingEntitlements) {
                    if await model.refreshAccountEntitlements(), model.hasMobileAppAccess {
                        await model.load()
                    }
                }
            }
        }
        .frame(maxWidth: 420)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RTTheme.page)
    }

    private var workspaceReadUnavailableView: some View {
        VStack(spacing: 22) {
            RTEmptyArtwork(illustration: .mobileAccess, width: 196)
            VStack(spacing: 8) {
                Text("当前工作区无法查看任务")
                    .font(.title2.weight(.bold))
                Text("请在「我的」切换到配对电脑所在的个人空间。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("重新检查权益") {
                Task {
                    if await model.refreshAccountEntitlements(), model.hasMobileAppAccess {
                        await model.load()
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            Button("退出登录", role: .destructive) {
                Task { await model.signOut() }
            }
            .buttonStyle(.borderless)
        }
        .frame(maxWidth: 440)
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RTTheme.page)
    }

    @ViewBuilder
    private func taskAccess<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if model.isMobileAccessPending {
            mobileAccessCheckView
        } else if model.lacksWorkspaceReadAccess {
            workspaceReadUnavailableView
        } else if model.snapshot == nil && (!model.isDemoMode || model.isLoading || model.isWaitingForDesktop) {
            desktopConnectionView
        } else {
            content()
        }
    }

    @ViewBuilder
    private func sectionStack(_ section: AppSection) -> some View {
        switch section {
        case .tasks:
            NavigationStack(path: $activityPath) {
                taskAccess { ActivityView(openEvent: activityOpenEvent) }
            }
        case .board:
            NavigationStack { taskAccess { PipelineBoardView() } }
        case .settings:
            NavigationStack { SettingsView() }
        }
    }

    private var phoneLayout: some View {
        TabView(selection: $selection) {
            ForEach(AppSection.allCases) { section in
                sectionStack(section)
                    .tabItem { Label(section.title, systemImage: section.symbol) }
                    .badge(section == .tasks ? model.snapshot?.interventions.count ?? 0 : 0)
                    .tag(section)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { offlineBanner }
    }

    private var tabletLayout: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: sidebarSelection) {
                ForEach(AppSection.allCases) { section in
                    HStack {
                        Label(section.title, systemImage: section.symbol)
                        Spacer()
                        if section == .tasks, let count = model.snapshot?.interventions.count, count > 0 {
                            Text("\(count)")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(section)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("RunTeams")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    BrandMark(size: 28)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    Divider()
                    HostStatusLabel(host: model.snapshot?.host)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .background(.bar)
            }
        } detail: {
            sectionStack(selection)
        }
        .navigationSplitViewStyle(.balanced)
        .safeAreaInset(edge: .top, spacing: 0) { offlineBanner }
    }

    private var sidebarSelection: Binding<AppSection?> {
        Binding(
            get: { selection },
            set: { if let value = $0 { selection = value } }
        )
    }

    @ViewBuilder
    private var offlineBanner: some View {
        if let snapshot = model.snapshot, !snapshot.host.isOnline {
            Label(
                "电脑离线，正在显示上次同步内容",
                systemImage: "desktopcomputer.trianglebadge.exclamationmark"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.12))
            .accessibilityLabel("电脑离线，正在显示上次同步内容")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil || model.commandErrorMessage != nil }, set: { if !$0 { model.errorMessage = nil; model.commandErrorMessage = nil } })
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(get: { model.confirmationMessage != nil }, set: { if !$0 { model.confirmationMessage = nil } })
    }

    private var autoRefreshKey: String {
        let phase: String
        switch scenePhase {
        case .active: phase = "active"
        case .inactive: phase = "inactive"
        case .background: phase = "background"
        @unknown default: phase = "unknown"
        }
        // Entitlement refresh must not cancel the task that is performing it.
        return "\(phase):\(model.signedInAccount?.id ?? "signed-out"):\(model.isDemoMode)"
    }


    private func openPush(_ route: PushRoute) {
        guard case .signedIn = model.authState else {
            pendingOpenPush = route
            return
        }
        selection = .tasks
        if route.kind == "live" {
            activityPath = NavigationPath()
            activityOpenEvent = route.eventId
        }
        if route.kind == "update" {
            // A generic notice opens the list even when the next snapshot is still in flight.
            pendingOpenPush = nil
            PushRouteStore.clear(eventId: route.eventId)
            pushDestination = nil
            activityPath = NavigationPath()
            activityOpenEvent = route.eventId
            Task {
                await notifications.clearBadge()
                await model.refreshInBackground()
            }
        } else {
            Task { await resolvePush(route) }
        }
    }

    private func resolvePush(_ route: PushRoute) async {
        await notifications.clearBadge()
        if let hostID = route.hostId, hostID != (model.snapshot?.companionHostID ?? model.selectedHostID) {
            await model.selectHost(hostID)
        } else {
            await model.refreshInBackground()
        }
        guard let snapshot = model.snapshot else {
            pendingOpenPush = route
            return
        }
        if let item = route.matchingIntervention(in: snapshot) {
            pendingOpenPush = nil
            PushRouteStore.clear(eventId: route.eventId)
            pushDestination = .intervention(item)
            return
        }
        if let run = route.matchingRun(in: snapshot) {
            pendingOpenPush = nil
            PushRouteStore.clear(eventId: route.eventId)
            pushDestination = .run(run.id)
            return
        }
        if route.kind == "live" {
            // The overview Activity intentionally represents several workflows, so its
            // opaque target is not expected to match one local run identifier.
            pendingOpenPush = nil
            PushRouteStore.clear(eventId: route.eventId)
            return
        }
        if route.targetRef == nil {
            pendingOpenPush = nil
            PushRouteStore.clear(eventId: route.eventId)
        } else {
            // The selected host may still be downloading/decrypting a newer
            // snapshot. Keep the opaque route and resolve it on the next version.
            pendingOpenPush = route
        }
    }
}

private struct ForegroundPushBanner: View {
    let route: PushRoute
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(route.title)
                    .font(.subheadline.weight(.semibold))
                Text(route.kind == "update" ? "打开查看最新任务进展" : "点击后直接打开对应事项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button(route.actionTitle, action: open)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("关闭")
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(RTTheme.line, lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
        .frame(maxWidth: 720)
        .accessibilityElement(children: .contain)
    }

    private var symbol: String {
        switch route.kind {
        case "update": return "bell.badge.fill"
        case "attention": return "exclamationmark.triangle.fill"
        case "failed": return "xmark.circle.fill"
        default: return "checkmark.circle.fill"
        }
    }

    private var tint: Color {
        switch route.kind {
        case "update": return RTTheme.ink2
        case "attention": return .orange
        case "failed": return RTTheme.failure
        default: return RTTheme.success
        }
    }
}

struct ScreenToolbar: ToolbarContent {
    @EnvironmentObject private var model: AppModel

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if model.isDemoMode {
                Text("演示")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Task { await model.load() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .disabled(model.isLoading)
            .accessibilityLabel("刷新")
        }
    }
}
