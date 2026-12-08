import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - 暖编辑室设计系统（对齐 design/src/mobile/rt.css tokens）

private func rgb(_ value: UInt) -> Color {
    Color(
        red: Double((value >> 16) & 0xFF) / 255,
        green: Double((value >> 8) & 0xFF) / 255,
        blue: Double(value & 0xFF) / 255
    )
}

enum RTTheme {
    // 底色 / 面板
    static let page = rgb(0xF2F0EC)      // 暖纸底
    static let panel = rgb(0xFFFFFF)     // 卡片
    static let sectionHeader = rgb(0xEAE6E0)
    static let card = rgb(0xF8F5EF)
    static let field = rgb(0xF6F4F1)     // 输入框/图标底
    static let line = rgb(0xE6E3DE)      // 发丝线
    static let line2 = rgb(0xE0DCD5)
    static let workRecordBadge = rgb(0xF2F4F7)
    static let workRecordHighlight = rgb(0xEDEEF1)
    static let workRecordMetadata = rgb(0x4B5565)

    // 墨色层级
    static let ink = rgb(0x282623)
    static let ink2 = rgb(0x55524C)
    static let sub = rgb(0x7A766E)
    static let faint = rgb(0xA6A199)

    // 语义状态色（唯一的彩色嗓门）
    static let run = rgb(0xA9760F)       // 运行/等待 · 琥珀
    static let runWeak = rgb(0xF4EDDB)
    static let ok = rgb(0x3F7D4E)        // 完成 · 绿
    static let block = rgb(0xBD4A3D)     // 需要你/阻塞 · 红
    static let blockWeak = rgb(0xF6E9E5)


    // 主按钮 / 反白
    static let onInk = rgb(0xFDFCFA)

    static let brandBackground = rgb(0x1D2430)
    static let brandForeground = rgb(0xF2F5FA)

    static func color(for tone: StatusTone) -> Color {
        switch tone {
        case .neutral: return sub
        case .running: return run
        case .waiting: return run
        case .success: return ok
        case .failure: return block
        }
    }
}

/// 等宽字体（数字/ID/时间戳/状态）—— 近似 IBM Plex Mono，用 SF Mono。
enum RTFont {
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// 主按钮和次要按钮共用的样式。
struct RTActionStyle: ButtonStyle {
    enum Kind { case primary, ghost }
    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let bg: Color
        let fg: Color
        let border: Color
        switch kind {
        case .primary: bg = RTTheme.ink; fg = RTTheme.onInk; border = .clear
        case .ghost: bg = RTTheme.field; fg = RTTheme.ink2; border = RTTheme.line2
        }
        return configuration.label
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: 50)
            .foregroundStyle(fg)
            .background(bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.55)
    }
}

struct BrandMark: View {
    var size: CGFloat = 34

    var body: some View {
        RunTeamsSymbol()
            .frame(width: size, height: size)
            .foregroundStyle(RTTheme.brandForeground)
            .background(
                RTTheme.brandBackground,
                in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            )
    }
}

struct RTTaskAvatar: View {
    let reference: TaskAvatarReference?
    var fallbackSymbol = "person.crop.circle"
    let size: CGFloat
    @EnvironmentObject private var model: AppModel
    @State private var loadedReference: TaskAvatarReference?
    @State private var thumbnail: UIImage?

    private var preset: UIImage? {
        guard let id = reference?.avatar.preset else { return nil }
        return UIImage(named: "task-avatar-" + id.replacingOccurrences(of: ":", with: "-"))
    }

    var body: some View {
        Group {
            if let image = preset ?? (loadedReference == reference ? thumbnail : nil) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.62, weight: .medium))
                    .foregroundStyle(RTTheme.ink2)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: reference) {
            guard let reference, reference.avatar.digest != nil else { return }
            let image = await model.readTaskAvatar(reference).flatMap { UIImage(data: $0) }
            guard !Task.isCancelled else { return }
            thumbnail = image
            loadedReference = reference
        }
    }
}

struct RTAvatarHeader<Content: View>: View {
    let avatar: TaskAvatarReference?
    @ViewBuilder let content: () -> Content

    var body: some View {
        AvatarHeaderLayout {
            GeometryReader { geometry in
                RTTaskAvatar(reference: avatar, fallbackSymbol: "square.2.layers.3d", size: geometry.size.height)
            }
            content()
        }
    }
}

private struct AvatarHeaderLayout: Layout {
    private let spacing: CGFloat = 9

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Size the square avatar to the height of the adjacent content.
        let text = subviews[1].sizeThatFits(.unspecified)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        return CGSize(width: width ?? text.width + spacing + text.height, height: text.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let side = bounds.height
        subviews[0].place(
            at: bounds.origin, anchor: .topLeading,
            proposal: ProposedViewSize(width: side, height: side)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + side + spacing, y: bounds.minY), anchor: .topLeading,
            proposal: ProposedViewSize(width: max(0, bounds.width - side - spacing), height: side)
        )
    }
}

/// 一个安静的行内状态点 + 文案。
struct StatusLabel: View {
    let text: String
    let tone: StatusTone
    var emphasized = false

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(RTTheme.color(for: tone))
                .frame(width: 7, height: 7)
            Text(text)
                .font(emphasized ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
        }
        .foregroundStyle(emphasized ? RTTheme.color(for: tone) : RTTheme.sub)
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct HostStatusLabel: View {
    let host: HostStatus

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "desktopcomputer")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(RTTheme.ink2)
                .frame(width: 28, height: 28)
                .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(host.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RTTheme.ink)
                    .lineLimit(1)
                StatusLabel(
                    text: host.isOnline ? MobileLocalization.text("common.l199", "桌面端在线") : MobileLocalization.text("common.l200", "桌面端离线"),
                    tone: host.isOnline ? .success : .neutral
                )
            }
        }
    }
}

struct RTTaskStatusBadge: View {
    let status: String
    let label: String
    var compact = false
    var showsActivity = false

    // The desktop work-record badges use the default light platform palette.
    private var palette: (text: Color, background: Color) {
        switch status {
        case "waiting", "needs_input", "blocked", "information", "approval": return (rgb(0x785100), rgb(0xFFF4DA))
        case "succeeded": return (rgb(0x2D6B4A), rgb(0xEAF5ED))
        case "failed": return (rgb(0xAD3B46), rgb(0xFCECEF))
        default: return (RTTheme.workRecordMetadata, RTTheme.workRecordBadge)
        }
    }

    var body: some View {
        let palette = palette
        HStack(spacing: 4) {
            Text(label)
                .font(compact ? .caption2 : .caption.weight(.medium))
                .accessibilityLabel(MobileLocalization.text("common.l201", "当前状态 · %@", label))
            if showsActivity {
                RTTaskStatusIcon(state: .running, compact: true)
            }
        }
        .foregroundStyle(palette.text)
        .padding(.horizontal, 6)
        .padding(.vertical, compact ? 1 : 3)
        .background(palette.background, in: RoundedRectangle(cornerRadius: 5))
    }
}

struct RTTaskTags: View {
    var pipeline = ""
    var project = ""
    let position: String
    var employeeAvatar: TaskAvatarReference?
    var compact = false
    var showsProjectIcon = false

    var body: some View {
        if compact {
            HStack(spacing: 5) { tags }
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { tags }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 5) { tags }
            }
        }
    }

    @ViewBuilder private var tags: some View {
        if !pipeline.isEmpty {
            identityTag(pipeline, kind: MobileLocalization.text("common.l202", "团队"))
        } else if !project.isEmpty {
            identityTag(project, kind: MobileLocalization.text("common.l203", "项目"), symbol: showsProjectIcon ? "folder" : nil)
        }
        if !position.isEmpty {
            identityTag(position, kind: MobileLocalization.text("common.l204", "岗位"), avatar: employeeAvatar)
        }
    }

    private func identityTag(_ title: String, kind: String, avatar: TaskAvatarReference? = nil, symbol: String? = nil) -> some View {
        HStack(spacing: 4) {
            if let avatar {
                RTTaskAvatar(reference: avatar, size: 17)
            } else if let symbol {
                Image(systemName: symbol).font(.caption).foregroundStyle(RTTheme.ink2).accessibilityHidden(true)
            }
            Text(title)
                .font((compact ? Font.caption2 : .caption).weight(.medium))
                .foregroundStyle(RTTheme.ink2)
                .minimumScaleFactor(compact ? 0.82 : 1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, compact ? 2 : 3)
        .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MobileLocalization.text("common.identity.accessibility", "%@ · %@", kind, title))
    }
}

struct RTTaskStatusIcon: View {
    private let symbol: RTTaskStatusMotion.Symbol
    private let nominalSize: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .caption) private var scale: CGFloat = 1
    private var size: CGFloat { nominalSize * scale }

    private var color: Color {
        switch symbol {
        case .warning: return rgb(0xBC4D00)
        case .check: return rgb(0x2D6B4A)
        case .pauseDot: return rgb(0x78879B)
        default: return rgb(0x344154)
        }
    }

    init(state: TaskListState, compact: Bool = false) {
        nominalSize = compact ? 12 : 16
        switch state {
        case .attention: symbol = .bell
        case .blocked: symbol = .warning
        case .running: symbol = .dots
        case .ready: symbol = .clock
        case .paused: symbol = .pauseDot
        case .completed: symbol = .check
        }
    }

    var body: some View {
        RTTaskStatusMotion(symbol: symbol, animates: !reduceMotion && scenePhase == .active)
            .id(symbol)
            .frame(width: size, height: size)
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

extension Date {
    var rtRelative: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = MobileLocalization.locale
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}

struct RTEmptyArtwork: View {
    enum Illustration: String {
        case activity = "EmptyActivity"
        case teams = "EmptyTeams"
        case run = "EmptyRun"
        case desktop = "EmptyDesktop"
        case organization = "EmptyOrganization"
        case mobileAccess = "EmptyMobileAccess"
    }

    let illustration: Illustration
    var width: CGFloat = 168

    var body: some View {
        RTIllustration(asset: illustration.rawValue, width: width)
    }
}

struct RTIllustrationPalette {
    var seed = Color(red: 100.0 / 255, green: 133.0 / 255, blue: 175.0 / 255)
    var surface = RTTheme.panel
    var ink = RTTheme.ink
}

private struct RTIllustrationPaletteKey: EnvironmentKey {
    static let defaultValue = RTIllustrationPalette()
}

extension EnvironmentValues {
    var illustrationPalette: RTIllustrationPalette {
        get { self[RTIllustrationPaletteKey.self] }
        set { self[RTIllustrationPaletteKey.self] = newValue }
    }
}

private struct RTIllustration: View {
    @Environment(\.self) private var environment
    let asset: String
    let width: CGFloat

    var body: some View {
        let palette = environment.illustrationPalette
        let colors = [palette.seed, palette.surface, palette.ink].map { $0.resolve(in: environment) }
        Group {
            if let image = RTIllustrationRenderer.image(asset, scale: environment.displayScale, colors: colors) {
                Image(uiImage: image).resizable().scaledToFit()
            }
        }
        .frame(width: width, height: width * 184 / 280)
        .accessibilityHidden(true)
    }
}

@MainActor
private enum RTIllustrationRenderer {
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let context = CIContext(options: [.workingColorSpace: space, .outputColorSpace: space])
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    static func image(_ asset: String, scale: CGFloat, colors: [Color.Resolved]) -> UIImage? {
        let components = colors.map { color in
            [color.red, color.green, color.blue].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        }
        let key = "\(asset):\(scale):\(components)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let template = UIImage(named: asset) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        let mask = UIGraphicsImageRenderer(size: template.size, format: format).image { _ in
            template.draw(at: .zero)
        }
        guard let source = mask.cgImage else { return nil }

        // The three channels store the SVG's contribution from seed, surface,
        // and ink. Applying the matrix preserves the artwork's ordered alpha.
        func channel(_ index: Int) -> CIVector {
            CIVector(x: CGFloat(components[0][index]) / 255,
                     y: CGFloat(components[1][index]) / 255,
                     z: CGFloat(components[2][index]) / 255, w: 0)
        }
        let filter = CIFilter.colorMatrix()
        filter.inputImage = CIImage(cgImage: source)
        filter.rVector = channel(0)
        filter.gVector = channel(1)
        filter.bVector = channel(2)
        guard let output = filter.outputImage,
              let rendered = context.createCGImage(output, from: output.extent) else { return nil }
        let image = UIImage(cgImage: rendered, scale: scale, orientation: .up)
        cache.setObject(image, forKey: key, cost: rendered.bytesPerRow * rendered.height)
        return image
    }
}

struct RTCenteredState<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                content
                    .frame(maxWidth: 440)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height)
            }
        }
    }
}

struct RTUnavailableState: View {
    let title: String
    let illustration: RTEmptyArtwork.Illustration

    var body: some View {
        RTCenteredState {
            VStack(spacing: 10) {
                RTEmptyArtwork(illustration: illustration)
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RTTheme.ink)
            }
        }
    }
}

/// Shared read recovery. The caller retains ownership of data, permissions and navigation.
struct RTLoadFailure: View {
    let title: String
    var busy = false
    let retry: () async -> Void
    @State private var pending = false

    var body: some View {
        VStack(spacing: 16) {
            RTIllustration(asset: "LoadFailure", width: 192)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(RTTheme.ink)
                .multilineTextAlignment(.center)
            Button {
                guard !pending && !busy else { return }
                pending = true
                Task {
                    await retry()
                    pending = false
                }
            } label: {
                HStack {
                    if pending || busy { ProgressView().controlSize(.small).tint(RTTheme.onInk) }
                    Text(pending || busy ? MobileLocalization.text("common.l205", "正在重试") : MobileLocalization.text("common.l206", "重试"))
                }
            }
            .buttonStyle(RTActionStyle(kind: .primary))
            .disabled(pending || busy)
            .frame(maxWidth: 144)
            .padding(.top, 18)
        }
        .accessibilityElement(children: .contain)
    }
}
