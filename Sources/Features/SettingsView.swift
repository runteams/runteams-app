import SwiftUI
import UserNotifications
import VisionKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var notifications: NotificationManager

    var body: some View {
        Form {
            if let account = model.signedInAccount, !model.isDeviceSession {
                Section("账号") {
                    LabeledContent("邮箱", value: account.email)
                    LabeledContent("订阅等级", value: model.accountEntitlements?.displayName ?? account.plan)
                }
                .listRowBackground(RTTheme.panel)

                if model.availableWorkspaces.count > 1 || model.workspaceAccessEnded {
                    Section {
                        Menu {
                            ForEach(model.availableWorkspaces) { workspace in
                                Button {
                                    guard workspace.id != model.selectedWorkspaceID else { return }
                                    Task { await model.selectWorkspace(workspace.id) }
                                } label: {
                                    if workspace.id == model.selectedWorkspaceID {
                                        Label(workspace.name, systemImage: "checkmark")
                                    } else {
                                        Text(workspace.name)
                                    }
                                }
                            }
                        } label: {
                            LabeledContent("工作区", value: model.selectedWorkspaceName)
                        }
                    }
                    .listRowBackground(RTTheme.panel)
                }
            }

            Section("桌面端") {
                if !model.isDemoMode && model.selectedWorkspaceID.isEmpty {
                    if let host = model.snapshot?.host { HostStatusLabel(host: host) }
                    if model.hasMobileAppAccess { ComputerLinkForm() }
                } else if model.availableHosts.isEmpty {
                    Text("当前工作区没有已连接的电脑。")
                } else {
                    ForEach(model.availableHosts) { connection in
                        Button {
                            Task { await model.selectHost(connection.hostId) }
                        } label: {
                            HStack {
                                if model.snapshot?.host.name.isEmpty == false,
                                   model.availableHosts.count == 1 {
                                    HostStatusLabel(host: model.snapshot?.host)
                                } else {
                                    Label(
                                        "RunTeams 电脑 \(connection.hostId.prefix(6))",
                                        systemImage: "desktopcomputer"
                                    )
                                }
                                Spacer()
                                if connection.hostId == model.selectedHostID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listRowBackground(RTTheme.panel)

            Section("通知") {
                HStack {
                    Label("关键进展通知", systemImage: "bell.badge")
                    Spacer()
                    Text(notificationLabel).foregroundStyle(.secondary)
                }
                if notifications.authorizationStatus == .notDetermined {
                    Button("允许通知") {
                        Task { await notifications.requestAuthorization() }
                    }
                } else if notifications.authorizationStatus == .denied {
                    Button("前往系统设置") {
                        notifications.openSystemNotificationSettings()
                    }
                }
                Text("只通知待你处理、任务完成和严重异常；普通进度不会打扰你。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(RTTheme.panel)

            Section("安全") {
                Label("电脑连接密钥保存在本机钥匙串", systemImage: "key.fill")
                if !model.isDeviceSession {
                    Label("使用同一账号和电脑连接码配对", systemImage: "person.crop.circle.badge.checkmark")
                }
                Label("AES-256-GCM 快照在本机解密", systemImage: "lock.shield.fill")
                Label("任务仍在你的电脑上执行", systemImage: "desktopcomputer")
            }
            .listRowBackground(RTTheme.panel)

            #if DEBUG
            Section("界面预览") {
                NavigationLink {
                    LiveActivityPreviewView()
                } label: {
                    Label("Live Activity 预览", systemImage: "rectangle.inset.filled")
                }
                Text("固定在系统 160pt 高度内，直接切换任务数量、长标题和动态字体进行 UI 验收。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(RTTheme.panel)
            #endif

            Section {
                Button(model.isDeviceSession ? "断开配对" : "退出登录", role: .destructive) {
                    Task { await model.signOut() }
                }
                .disabled(model.isAuthenticating)
            } footer: {
                Text("再次连接时，可以在电脑上生成新的连接码。")
            }
            .listRowBackground(RTTheme.panel)

            Section {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 9) {
                        BrandMark(size: 28)
                        Text("RunTeams.ai").font(.headline).foregroundStyle(RTTheme.ink)
                    }
                    Text("移动伴侣 0.1.0 iPhone 与 iPad")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            .listRowBackground(RTTheme.panel)
        }
        .scrollContentBackground(.hidden)
        .background(RTTheme.page)
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .task { await notifications.refresh() }
    }

    private var notificationLabel: String {
        switch notifications.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return "已开启"
        case .denied: return "已关闭"
        case .notDetermined: return "未设置"
        @unknown default: return "未知"
        }
    }
}

struct ComputerLinkForm: View {
    @EnvironmentObject private var model: AppModel
    @State private var code = ""
    @State private var connecting = false
    @State private var scanning = false
    @State private var showManualCode = false
    @State private var scannerUnavailable = false
    var standalone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("在电脑上打开「设置 → 移动设备」，显示配对二维码。")
                .font(.footnote).foregroundStyle(.secondary)
            if !scannerUnavailable && DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                Button(connecting ? "正在连接…" : "扫描配对二维码", systemImage: "qrcode.viewfinder") {
                    scanning = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(connecting)
            }
            DisclosureGroup("输入连接码", isExpanded: $showManualCode) {
                SecureField("电脑连接码", text: $code)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                Button(connecting ? "正在连接…" : "连接电脑") { connect() }
                    .disabled(connecting || code.isEmpty)
                    .padding(.top, 4)
            }
            .tint(RTTheme.ink)
            .sheet(isPresented: $scanning) {
                NavigationStack {
                    ConnectionCodeScanner(onCode: { value in
                        code = value
                        scanning = false
                        connect()
                    }, onUnavailable: {
                        scannerUnavailable = true
                        scanning = false
                        showManualCode = true
                    })
                    .navigationTitle("扫描电脑连接码")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("取消") { scanning = false } }
                }
            }
        }
    }

    private func connect() {
        connecting = true
        Task {
            let connected = standalone ? await model.pairWithoutAccount(code) : await model.connectComputer(code)
            if connected { code = "" }
            connecting = false
        }
    }
}

private struct ConnectionCodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onUnavailable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode, onUnavailable: onUnavailable) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])])
        scanner.delegate = context.coordinator
        do {
            try scanner.startScanning()
        } catch {
            DispatchQueue.main.async(execute: onUnavailable)
        }
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        let onUnavailable: () -> Void

        init(onCode: @escaping (String) -> Void, onUnavailable: @escaping () -> Void) {
            self.onCode = onCode
            self.onUnavailable = onUnavailable
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            onUnavailable()
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in items {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue, value.hasPrefix("rt1.") {
                    scanner.stopScanning()
                    onCode(value)
                    return
                }
            }
        }
    }
}
