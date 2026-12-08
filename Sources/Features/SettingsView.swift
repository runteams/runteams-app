import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingLogin = false
    @State private var legalDocument: LegalDocument?
    let onComputerConnected: () -> Void

    var body: some View {
        Form {
            Group {
                if let account = model.signedInAccount {
                    Section {
                        LabeledContent {
                            Text(account.email)
                        } label: {
                            settingsLabel(MobileLocalization.text("settings.account.l089", "邮箱"), icon: "envelope")
                        }
                        LabeledContent {
                            Text(model.accountEntitlements?.displayName ?? account.plan)
                        } label: {
                            settingsLabel(MobileLocalization.text("settings.account.l090", "套餐"), icon: "creditcard")
                        }
                        if model.availableWorkspaces.count > 1 || model.workspaceAccessEnded {
                            workspacePicker
                        }
                    }
                } else if model.canLogIn {
                    Section {
                        Button {
                            showingLogin = true
                        } label: {
                            settingsChevronRow(MobileLocalization.text("settings.account.l091", "登录"), icon: "person.crop.circle")
                        }
                        .disabled(model.isAuthenticating)
                    }
                }

                Section {
                    ComputerLinkButton(onConnected: onComputerConnected) { isBusy in
                        settingsChevronRow(MobileLocalization.text("settings.form.l092", "扫描二维码"), icon: "qrcode.viewfinder", isBusy: isBusy)
                    }
                }

                Section {
                    languagePicker
                }

                Section {
                    if let appVersion {
                        LabeledContent {
                            Text(appVersion)
                        } label: {
                            settingsLabel(MobileLocalization.text("settings.form.l093", "应用版本"), icon: "info.circle")
                        }
                    }
                    legalDocumentRow(.privacy, icon: "hand.raised")
                    legalDocumentRow(.terms, icon: "doc.text")
                }

                if model.hasPairedDevice || model.signedInAccount != nil {
                    Section {
                        if model.hasPairedDevice {
                            Button(role: .destructive) {
                                Task { await model.disconnectComputer() }
                            } label: {
                                settingsLabel(MobileLocalization.text("settings.session.l094", "断开连接"), icon: "xmark.circle")
                            }
                        }
                        if model.signedInAccount != nil {
                            Button(role: .destructive) {
                                Task { await model.signOut() }
                            } label: {
                                settingsLabel(MobileLocalization.text("settings.session.l095", "退出登录"), icon: "rectangle.portrait.and.arrow.right")
                            }
                        }
                    }
                    .disabled(model.isAuthenticating)
                }
            }
            .listRowBackground(RTTheme.card)
            .listRowSeparatorTint(RTTheme.line)
        }
        .listSectionSpacing(14)
        .scrollContentBackground(.hidden)
        .background(RTTheme.page)
        .navigationTitle(MobileLocalization.text("navigation.me", "我的"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingLogin, onDismiss: {
            model.changeLoginEmail()
            model.clearLoginError()
        }) {
            NavigationStack {
                AppEdition.loginView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(MobileLocalization.text("settings.session.l097", "关闭登录"), systemImage: "xmark") { showingLogin = false }
                                .labelStyle(.iconOnly)
                                .disabled(model.isAuthenticating)
                        }
                    }
            }
            .interactiveDismissDisabled(model.isAuthenticating)
        }
        .onChange(of: model.signedInAccount?.id) { _, account in
            if account != nil { showingLogin = false }
        }
        .sheet(item: $legalDocument) { document in
            LegalDocumentSheet(document: document)
        }
    }

    private func legalDocumentRow(_ document: LegalDocument, icon: String) -> some View {
        Button {
            legalDocument = document
        } label: {
            settingsChevronRow(document.title, icon: icon)
        }
    }


    private var languagePicker: some View {
        let localization = MobileLocalization.shared
        return Picker(selection: Binding(
            get: { localization.choice },
            set: { localization.choice = $0 }
        )) {
            ForEach(MobileLocalization.Choice.allCases) { choice in
                Text(choice.title).tag(choice)
            }
        } label: {
            settingsLabel(MobileLocalization.text("settings.language", "语言"), icon: "globe")
        }
        .pickerStyle(.menu)
    }

    private var workspacePicker: some View {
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
            LabeledContent {
                Text(model.selectedWorkspaceName)
            } label: {
                settingsLabel(MobileLocalization.text("settings.workspace", "工作区"), icon: "square.grid.2x2")
            }
        }
    }

    private var appVersion: String? {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return nil
        }
        guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              !build.isEmpty, build != version else { return version }
        return "\(version) (\(build))"
    }
}

private func settingsLabel(_ title: String, icon: String) -> some View {
    HStack(spacing: 8) {
        Image(systemName: icon)
            .frame(minWidth: 22)
            .accessibilityHidden(true)
        Text(title)
    }
}

private func settingsChevronRow(_ title: String, icon: String, isBusy: Bool = false) -> some View {
    HStack {
        settingsLabel(title, icon: icon)
        Spacer(minLength: 12)
        if isBusy {
            ProgressView().controlSize(.small)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(RTTheme.sub)
                .accessibilityHidden(true)
        }
    }
    .foregroundStyle(RTTheme.ink)
    .contentShape(Rectangle())
}
