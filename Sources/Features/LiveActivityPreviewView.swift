import SwiftUI

struct LiveActivityPreviewView: View {
    private enum Scenario: String, CaseIterable, Identifiable {
        case one = "1 岗"
        case two = "2 岗"
        case four = "4 岗"
        case overflow = "超量"
        case long = "长标题"

        var id: String { rawValue }
    }

    private enum PreviewTextSize: String, CaseIterable, Identifiable {
        case standard = "标准"
        case large = "大号"
        case accessibility = "辅助"

        var id: String { rawValue }
        var size: DynamicTypeSize {
            switch self {
            case .standard: return .large
            case .large: return .xxLarge
            case .accessibility: return .accessibility1
            }
        }
    }

    @State private var scenario: Scenario = .overflow
    @State private var textSize: PreviewTextSize = .standard

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("锁屏预览")
                        .font(.headline)
                    Text("使用与 Widget 完全相同的组件，并固定在系统最大高度 160pt 内。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                previewCard

                VStack(spacing: 12) {
                    Picker("数据", selection: $scenario) {
                        ForEach(Scenario.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Picker("字号", selection: $textSize) {
                        ForEach(PreviewTextSize.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                LabeledContent("画布", value: "最大 408 × 160 pt")
                    .font(.footnote)
                LabeledContent(
                    "当前内容",
                    value: "\(RunTeamsLiveActivityPosition.aggregate(sampleItems).count) 个工作中岗位"
                )
                    .font(.footnote)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Live Activity 预览")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var previewCard: some View {
        RunTeamsLiveActivityLockScreenView(state: sampleState, displayItems: sampleItems)
            .environment(\.dynamicTypeSize, textSize.size)
            .frame(maxWidth: 408, maxHeight: 160, alignment: .top)
            .frame(height: 160)
            .background(Color(red: 0.07, green: 0.08, blue: 0.10))
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .stroke(.white.opacity(0.08))
            }
            .clipped()
            .environment(\.colorScheme, .dark)
    }

    private var sampleState: RunTeamsActivityAttributes.ContentState {
        let active = sampleItems.filter { !["completed", "failed", "cancelled"].contains($0.status) }.count
        let completed = sampleItems.count - active
        return RunTeamsActivityAttributes.ContentState(
            status: sampleItems.first?.status ?? "running",
            updatedAt: Int(Date().timeIntervalSince1970),
            snapshotVersion: 1,
            activeCount: active,
            completedCount: completed,
            overflowCount: max(0, sampleItems.count - 3),
            localItems: sampleItems
        )
    }

    private var sampleItems: [RunTeamsActivityDisplayItem] {
        let normal = [
            item("梳理移动端验收清单", "产品智能体团队", "需求分析", "running", 1),
            item("确认产品边界", "产品智能体团队", "需求分析", "running", 2),
            item("补充验收标准", "产品智能体团队", "需求分析", "running", 3),
            item("实现岗位网格", "App 智能体团队", "iOS 开发", "running", 4),
            item("完善自适应布局", "App 智能体团队", "iOS 开发", "running", 5),
            item("执行真机回归", "发布智能体团队", "质量检查", "running", 6),
            item("准备商店截图", "发布智能体团队", "素材制作", "running", 7),
            item("准备宣传文案", "发布智能体团队", "素材制作", "running", 8),
        ]
        switch scenario {
        case .one: return Array(normal.prefix(3))
        case .two: return Array(normal.prefix(5))
        case .four: return normal
        case .overflow:
            return normal + [
                item("整理帮助中心", "增长智能体团队", "文档撰写", "running", 9),
                item("检查落地页", "增长智能体团队", "页面审核", "running", 10),
                item("跟进用户反馈", "反馈智能体团队", "需求归纳", "running", 11),
                item("验证支付流程", "商业化智能体团队", "支付测试", "running", 12),
            ]
        case .long:
            return [
                item("检查锁屏在大号字体下的布局稳定性", "名称同样很长的移动端回归测试智能体团队", "非常长的真机验收岗位名称", "running", 1),
                item("再次检查布局", "另一个同样很长的智能体团队", "非常长的真机验收岗位名称", "running", 2),
                normal[0], normal[1], normal[3], normal[4], normal[5],
            ]
        }
    }

    private func item(
        _ title: String, _ pipeline: String, _ stage: String, _ status: String, _ id: Int
    ) -> RunTeamsActivityDisplayItem {
        RunTeamsActivityDisplayItem(
            id: "preview-\(id)", title: title, pipeline: pipeline, stage: stage, status: status
        )
    }
}
