import SwiftUI

/// A stable, data-rich surface for visual iteration without signing in or shipping a build.
/// Launch with `--ui-preview` and use the real simulator size/orientation controls.
struct UIShowcaseView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selection: AppSection
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    init() {
        let prefix = "--ui-preview-section="
        let requested = ProcessInfo.processInfo.arguments
            .first(where: { $0.hasPrefix(prefix) })
            .map { String($0.dropFirst(prefix.count)) }
            .map { AppSection(rawValue: $0) ?? .tasks }
        _selection = State(initialValue: requested ?? .tasks)
    }

    var body: some View {
        Group {
            if model.snapshot == nil {
                ProgressView("正在准备界面预览…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RTTheme.page)
            } else if horizontalSizeClass == .regular {
                tabletLayout
            } else {
                phoneLayout
            }
        }
        .task { await model.useDemoMode() }
    }

    private var phoneLayout: some View {
        TabView(selection: $selection) {
            ForEach(AppSection.allCases) { section in
                NavigationStack { destination(for: section) }
                    .tabItem { Label(section.title, systemImage: section.symbol) }
                    .badge(section == .tasks ? model.snapshot?.interventions.count ?? 0 : 0)
                    .tag(section)
            }
        }
    }

    private var tabletLayout: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: sidebarSelection) {
                ForEach(AppSection.allCases) { section in
                    HStack {
                        Label(section.title, systemImage: section.symbol)
                        Spacer()
                        if section == .tasks,
                           let count = model.snapshot?.interventions.count,
                           count > 0 {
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
                ToolbarItem(placement: .topBarLeading) { BrandMark(size: 28) }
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
            NavigationStack { destination(for: selection) }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var sidebarSelection: Binding<AppSection?> {
        Binding(
            get: { selection },
            set: { if let value = $0 { selection = value } }
        )
    }

    @ViewBuilder
    private func destination(for section: AppSection) -> some View {
        switch section {
        case .tasks: ActivityView()
        case .board: PipelineBoardView()
        case .settings: SettingsView()
        }
    }
}
