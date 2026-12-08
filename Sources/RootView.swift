import SwiftUI
import UIKit

enum AppSection: String, CaseIterable, Identifiable {
    case tasks
    case board
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tasks: return MobileLocalization.text("navigation.tasks", "任务")
        case .board: return MobileLocalization.text("navigation.board", "看板")
        case .settings: return MobileLocalization.text("navigation.me", "我的")
        }
    }

    static var taskDetailTitle: String { MobileLocalization.text("navigation.taskDetail", "任务详情") }

    var symbol: String {
        switch self {
        case .tasks: return "checklist"
        case .board: return "rectangle.split.3x1"
        case .settings: return "person.crop.circle"
        }
    }
}

private struct PushDestination: Identifiable {
    let id: String
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var notifications: NotificationManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @State private var selection: AppSection = .tasks
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var activityPath = NavigationPath()
    @State private var boardPath: [String] = []
    @State private var activityNavigationID = UUID()
    @State private var boardNavigationID = UUID()
    @State private var activityOpenEvent: String?
    @State private var lastForegroundEvent: String?
    @State private var foregroundPush: PushRoute?
    @State private var pushDestination: PushDestination?
    @State private var pendingOpenPush: PushRoute?

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                tabletLayout
            } else {
                phoneLayout
            }
        }
        .tint(Color.accentColor)
        .alert(MobileLocalization.text("navigation.l146", "出现问题"), isPresented: errorBinding) {
            Button(MobileLocalization.text("navigation.l147", "好"), role: .cancel) { model.errorMessage = nil; model.commandErrorMessage = nil }
        } message: {
            Text(model.commandErrorMessage ?? model.errorMessage ?? MobileLocalization.text("navigation.l148", "未知错误"))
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
                RunDetailView(workflowID: destination.id)
            }
        }
        .onChange(of: model.selectedWorkspaceID) { _, _ in
            resetTaskNavigation()
        }
        .onChange(of: model.dashboardSessionID) { previous, current in
            if previous != nil { resetTaskNavigation() }
            if current == nil { selection = .tasks }
        }
        .task(id: autoRefreshKey) {
            guard scenePhase == .active,
                  model.dashboardSessionID != nil else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(model.hasMobileAppAccess ? 8 : 45))
                } catch {
                    return
                }
                await model.refreshInBackground()
            }
        }
        .task(id: "account:\(model.dashboardSessionID ?? "signed-out"):\(model.hasMobileAppAccess)") {
            guard !MobileDeployment.pushEnvironment.isEmpty, model.dashboardSessionID != nil, model.hasMobileAppAccess else { return }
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
            let environment = MobileDeployment.pushEnvironment
            guard !environment.isEmpty, let token = note.object as? String else { return }
            Task { await model.updatePushToken(token, environment: environment) }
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
        RTCenteredState {
            VStack(spacing: 18) {
                BrandMark(size: 52)
                ProgressView()
                    .controlSize(.small)
                    .tint(RTTheme.sub)
                    .accessibilityLabel(MobileLocalization.text("account.restore.l149", "正在恢复登录"))
                    .accessibilityIdentifier("login-session-progress")
                if let notice = model.connectionNotice {
                    Text(notice)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(MobileLocalization.text("account.restore.l150", "立即重试")) {
                        Task { await model.bootstrap() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isAuthenticating)
                }
            }
        }
        .background(RTTheme.page)
    }

    private var desktopConnectionView: some View {
        let hasSession = model.dashboardSessionID != nil
        let needsPairing = !hasSession || (model.isDeviceSession && model.connectionNotice != nil)
        return RTCenteredState {
            VStack(spacing: 16) {
                RTEmptyArtwork(illustration: .desktop, width: 192)
                Text(needsPairing ? MobileLocalization.text("connection.l151", "连接电脑") : MobileLocalization.text("connection.l152", "等待电脑上线"))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(RTTheme.ink)
                if hasSession, let notice = model.connectionNotice {
                    Text(notice)
                        .font(.subheadline)
                        .foregroundStyle(RTTheme.sub)
                }
            }
        }
        .background(RTTheme.page)
    }

    @ViewBuilder
    private var mobileAccessCheckView: some View {
        if model.workspaceAccessEnded {
            workspaceUnavailableView(
                title: MobileLocalization.text("access.l153", "组织访问已结束"),
                illustration: .organization
            )
        } else {
            RTCenteredState {
                VStack(spacing: 18) {
                    BrandMark(size: 52)
                    if model.isCheckingEntitlements && model.connectionNotice == nil {
                        ProgressView()
                            .controlSize(.small)
                            .tint(RTTheme.sub)
                            .accessibilityLabel(MobileLocalization.text("access.l154", "正在检查账号"))
                            .accessibilityIdentifier("login-access-progress")
                    } else {
                        RTLoadFailure(title: MobileLocalization.text("access.l155", "暂时无法确认账号权益"), busy: model.isCheckingEntitlements) {
                            if await model.refreshAccountEntitlements(), model.hasMobileAppAccess {
                                await model.load()
                            }
                        }
                    }
                }
            }
            .background(RTTheme.page)
        }
    }

    private func workspaceUnavailableView(
        title: String,
        illustration: RTEmptyArtwork.Illustration = .mobileAccess
    ) -> some View {
        RTCenteredState {
            VStack(spacing: 12) {
                RTEmptyArtwork(illustration: illustration)
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RTTheme.ink)
                Button(MobileLocalization.text("access.l156", "前往「我的」")) { selection = .settings }
                    .buttonStyle(RTActionStyle(kind: .primary))
                    .frame(maxWidth: 184)
                    .padding(.top, 24)
            }
        }
        .background(RTTheme.page)
    }

    @ViewBuilder
    private func taskAccess<Content: View>(
        in section: AppSection,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if model.isRestoringAccount {
            restoringAccountView
        } else if model.dashboardSessionID == nil {
            if section == .tasks {
                desktopConnectionView
            } else {
                content()
            }
        } else if model.isMobileAccessPending {
            mobileAccessCheckView
        } else if model.lacksWorkspaceReadAccess {
            workspaceUnavailableView(title: MobileLocalization.text("access.l157", "无法查看当前工作区"))
        } else if model.snapshot == nil && !model.selectedWorkspaceID.isEmpty {
            workspaceUnavailableView(title: MobileLocalization.text("access.l158", "无法查看当前工作区"))
        } else if model.snapshot == nil {
            if model.isLoading && !model.isWaitingForDesktop {
                RTCenteredState { ProgressView(MobileLocalization.text("access.l159", "正在同步任务")) }
                    .background(RTTheme.page)
            } else {
                desktopConnectionView
            }
        } else {
            content()
        }
    }

    @ViewBuilder
    private func sectionStack(_ section: AppSection) -> some View {
        switch section {
        case .tasks:
            NavigationStack(path: $activityPath) {
                taskListRoot
                    .taskBackButtonSpacing()
                    .navigationTitle(AppSection.tasks.title)
                    .navigationBarHidden(true)
                    .navigationDestination(for: String.self) { RunDetailView(workflowID: $0) }
            }
        case .board:
            NavigationStack(path: $boardPath) {
                taskAccess(in: .board) { PipelineBoardView() }
                    .taskBackButtonSpacing()
                    .navigationTitle(AppSection.board.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(for: String.self) { RunDetailView(workflowID: $0) }
            }
        case .settings:
            NavigationStack { SettingsView(onComputerConnected: showPairedTasks) }
        }
    }

    private var taskListRoot: some View {
        VStack(spacing: 0) {
            tasksHeader
            taskAccess(in: .tasks) { ActivityView(openEvent: activityOpenEvent) }
        }
        .background(RTTheme.page)
    }

    private var tasksHeader: some View {
        HStack(spacing: 8) {
            BrandMark(size: 28)
                .accessibilityHidden(true)
            Text(AppSection.tasks.title)
                .font(.system(size: 26, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(RTTheme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            ComputerLinkButton(onConnected: showPairedTasks) { isBusy in
                Group {
                    if isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 20, weight: .medium))
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .padding(.trailing, -8)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 3)
    }

    private func showPairedTasks() {
        resetTaskNavigation()
        selection = .tasks
    }

    private func resetActivityNavigation() {
        activityPath = NavigationPath()
        activityNavigationID = UUID()
    }

    private func resetTaskNavigation() {
        resetActivityNavigation()
        boardPath = []
        boardNavigationID = UUID()
        pushDestination = nil
    }

    private var phoneLayout: some View {
        PhoneTabs(selection: $selection, model: model, locale: locale,
                  activityNavigationID: activityNavigationID, boardNavigationID: boardNavigationID) { section in
            switch section {
            case .tasks:
                AnyView(taskListRoot.environmentObject(model).tint(Color.accentColor))
            case .board:
                AnyView(taskAccess(in: .board) { PipelineBoardView() }
                    .environmentObject(model).tint(Color.accentColor))
            case .settings:
                AnyView(sectionStack(.settings).environmentObject(model).tint(Color.accentColor))
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .safeAreaInset(edge: .top, spacing: 0) { offlineBanner }
        .background { RTTheme.page.ignoresSafeArea() }
    }

    private var tabletLayout: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: sidebarSelection) {
                ForEach(AppSection.allCases) { section in
                    HStack {
                        Label(section.title, systemImage: section.symbol)
                        Spacer()
                        if section == .tasks, let count = model.snapshot?.tasksNeedingAttention, count > 0 {
                            Text("\(count)")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(section)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 184, ideal: 234, max: 260)
            .navigationTitle("RunTeams")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    BrandMark(size: 28)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let host = model.snapshot?.host {
                    VStack(alignment: .leading, spacing: 12) {
                        Divider()
                        HostStatusLabel(host: host)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                    .background(.bar)
                }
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
        if let snapshot = model.snapshot,
           let message = snapshot.host.isOnline ? model.connectionNotice : MobileLocalization.text("connection.l160", "电脑离线。显示上次同步的内容。") {
            Text(message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(RTTheme.run)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(RTTheme.runWeak)
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil || model.commandErrorMessage != nil }, set: { if !$0 { model.errorMessage = nil; model.commandErrorMessage = nil } })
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
        return "\(phase):\(model.dashboardSessionID ?? "signed-out")"
    }


    private func openPush(_ route: PushRoute) {
        guard model.dashboardSessionID != nil else {
            pendingOpenPush = route
            return
        }
        selection = .tasks
        if route.kind == "live" {
            resetActivityNavigation()
            activityOpenEvent = route.eventId
        }
        if route.kind == "update" {
            // A generic notice opens the list even when the next snapshot is still in flight.
            pendingOpenPush = nil
            PushRouteStore.clear(eventId: route.eventId)
            pushDestination = nil
            resetActivityNavigation()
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
        await model.refreshInBackground()
        guard let snapshot = model.snapshot,
              route.hostId == nil || route.hostId == snapshot.companionHostID else {
            pendingOpenPush = route
            return
        }
        if let item = route.matchingIntervention(in: snapshot), let id = item.workflowID {
            pendingOpenPush = nil
            PushRouteStore.clear(eventId: route.eventId)
            pushDestination = PushDestination(id: id)
            return
        }
        if let run = route.matchingRun(in: snapshot) {
            pendingOpenPush = nil
            PushRouteStore.clear(eventId: route.eventId)
            pushDestination = PushDestination(id: run.id)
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

private struct PhoneTabs: UIViewControllerRepresentable {
    @Binding var selection: AppSection
    @ObservedObject var model: AppModel
    let locale: Locale
    let activityNavigationID: UUID
    let boardNavigationID: UUID
    let content: (AppSection) -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UITabBarController {
        let controller = UITabBarController()
        controller.viewControllers = context.coordinator.makeTabs()
        controller.delegate = context.coordinator
        controller.view.tintColor = UIColor(RTTheme.ink)
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(RTTheme.page)
        appearance.shadowColor = UIColor(RTTheme.line)
        let itemLayouts = [
            appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance,
        ]
        for items in itemLayouts {
            items.normal.iconColor = UIColor(RTTheme.sub)
            items.selected.iconColor = UIColor(RTTheme.ink)
            items.normal.badgeBackgroundColor = UIColor(RTTheme.block)
            items.selected.badgeBackgroundColor = UIColor(RTTheme.block)
        }
        let badgeOffset = UIOffset(horizontal: -4, vertical: -2)
        appearance.stackedLayoutAppearance.normal.badgePositionAdjustment = badgeOffset
        appearance.stackedLayoutAppearance.selected.badgePositionAdjustment = badgeOffset
        controller.tabBar.standardAppearance = appearance
        return controller
    }

    func updateUIViewController(_ controller: UITabBarController, context: Context) {
        context.coordinator.update(from: self, controller: controller)
    }

    final class Coordinator: NSObject, UITabBarControllerDelegate {
        private let taskRoot = UIHostingController(rootView: AnyView(EmptyView()))
        private let boardRoot = UIHostingController(rootView: AnyView(EmptyView()))
        private let settingsRoot = UIHostingController(rootView: AnyView(EmptyView()))
        private lazy var tasks = PhoneTaskStack(root: taskRoot)
        private lazy var board = PhoneTaskStack(root: boardRoot)
        private var selection: Binding<AppSection>?
        private weak var model: AppModel?
        private var activityNavigationID: UUID?
        private var boardNavigationID: UUID?
        private var appliedLocale: Locale?

        func makeTabs() -> [UIViewController] {
            taskRoot.navigationItem.title = AppSection.tasks.title
            boardRoot.navigationItem.title = AppSection.board.title
            let tabs: [UIViewController] = [tasks, board, settingsRoot]
            for (section, controller) in zip(AppSection.allCases, tabs) {
                controller.tabBarItem = UITabBarItem(
                    title: section.title, image: UIImage(named: "Tab-\(section.rawValue)"), selectedImage: nil
                )
            }
            return tabs
        }

        func update(from view: PhoneTabs, controller: UITabBarController) {
            model = view.model
            selection = view.$selection
            if activityNavigationID != view.activityNavigationID {
                activityNavigationID = view.activityNavigationID
                tasks.popToRootViewController(animated: false)
            }
            if boardNavigationID != view.boardNavigationID {
                boardNavigationID = view.boardNavigationID
                board.popToRootViewController(animated: false)
            }
            taskRoot.rootView = AnyView(view.content(.tasks).environment(\.pushRunDetail, { [weak self] id in
                guard let self else { return }
                self.pushRun(id, on: self.tasks)
            }).environment(\.locale, view.locale))
            boardRoot.rootView = AnyView(view.content(.board).environment(\.pushRunDetail, { [weak self] id in
                guard let self else { return }
                self.pushRun(id, on: self.board)
            }).environment(\.locale, view.locale))
            settingsRoot.rootView = AnyView(view.content(.settings).environment(\.locale, view.locale))
            if appliedLocale != view.locale {
                appliedLocale = view.locale
                updateTitles(in: controller)
            }
            let count = view.model.snapshot?.tasksNeedingAttention ?? 0
            tasks.tabBarItem.badgeValue = count == 0 ? nil : String(count)
            if let index = AppSection.allCases.firstIndex(of: view.selection), controller.selectedIndex != index {
                controller.selectedIndex = index
            }
        }

        private func updateTitles(in controller: UITabBarController) {
            taskRoot.navigationItem.title = AppSection.tasks.title
            boardRoot.navigationItem.title = AppSection.board.title
            for stack in [tasks, board] {
                for detail in stack.viewControllers.dropFirst() {
                    detail.navigationItem.title = AppSection.taskDetailTitle
                }
            }
            guard let children = controller.viewControllers else { return }
            for (section, child) in zip(AppSection.allCases, children) {
                child.tabBarItem.title = section.title
            }
            if #available(iOS 18.0, *), controller.tabs.count == AppSection.allCases.count {
                for (section, tab) in zip(AppSection.allCases, controller.tabs) {
                    tab.title = section.title
                }
            }
            // Refresh UIKit’s tab presentation while keeping the navigation controllers.
            controller.setViewControllers(children, animated: false)
        }

        func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
            selection?.wrappedValue = AppSection.allCases[tabBarController.selectedIndex]
        }

        private func pushRun(_ id: String, on navigation: PhoneTaskStack) {
            guard let model, navigation.viewControllers.count == 1 else { return }
            let detail = UIHostingController(rootView: AnyView(EmptyView()))
            detail.hidesBottomBarWhenPushed = true
            detail.navigationItem.title = AppSection.taskDetailTitle
            let appearance = navigation.navigationBar.standardAppearance.copy()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(RTTheme.page)
            appearance.shadowColor = .clear
            detail.navigationItem.standardAppearance = appearance
            detail.navigationItem.scrollEdgeAppearance = appearance
            detail.navigationItem.compactAppearance = appearance
            detail.navigationItem.compactScrollEdgeAppearance = appearance
            detail.rootView = AnyView(RunDetailView(workflowID: id)
                .environmentObject(model)
                .modifier(MobileFormattingLocale())
                .tint(Color.accentColor))
            navigation.pushViewController(detail, animated: true)
        }
    }
}

private final class PhoneTaskStack: UINavigationController, UINavigationControllerDelegate {
    init(root: UIViewController) {
        super.init(rootViewController: root)
        delegate = self
        view.backgroundColor = UIColor(RTTheme.page)
        navigationBar.applyTaskBackIndicator()
        setNavigationBarHidden(true, animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(root:)") }

    func navigationController(_ navigationController: UINavigationController,
                              willShow viewController: UIViewController, animated: Bool) {
        setNavigationBarHidden(viewControllers.first === viewController, animated: animated)
    }
}

private extension View {
    func taskBackButtonSpacing() -> some View {
        background {
            TaskNavigationBar()
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

private struct TaskNavigationBar: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private weak var configuredBar: UINavigationBar?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            // Configure the stack on its root before any native push transition.
            guard let bar = navigationController?.navigationBar, bar !== configuredBar else { return }
            bar.applyTaskBackIndicator()
            configuredBar = bar
        }
    }
}

private extension UINavigationBar {
    func applyTaskBackIndicator() {
        standardAppearance = insetAppearance(standardAppearance)
        scrollEdgeAppearance = scrollEdgeAppearance.map(insetAppearance)
        compactAppearance = compactAppearance.map(insetAppearance)
        compactScrollEdgeAppearance = compactScrollEdgeAppearance.map(insetAppearance)
    }

    private func insetAppearance(_ source: UINavigationBarAppearance) -> UINavigationBarAppearance {
        let result = source.copy()
        result.setBackIndicatorImage(insetImage(source.backIndicatorImage),
                                     transitionMaskImage: insetImage(source.backIndicatorTransitionMaskImage))
        return result
    }

    private func insetImage(_ image: UIImage) -> UIImage {
        var alignment = image.alignmentRectInsets
        alignment.left -= 6
        return image.withAlignmentRectInsets(alignment)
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
            Text(route.title)
                .font(.subheadline.weight(.semibold))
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
            .accessibilityLabel(MobileLocalization.text("notification.l162", "关闭"))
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
        case "failed": return RTTheme.block
        default: return RTTheme.ok
        }
    }
}

struct MobileFormattingLocale: ViewModifier {
    func body(content: Content) -> some View {
        content.environment(\.locale, MobileLocalization.locale)
    }
}
