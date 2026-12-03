import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - 暖编辑室设计系统（对齐 design/src/mobile/rt.css tokens）

private extension UIColor {
    convenience init(rgb: UInt) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// 一个随浅/深色自动切换的颜色 token。
private func dyn(_ light: UInt, _ dark: UInt) -> Color {
    Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light)
    })
}

enum RTTheme {
    // 底色 / 面板
    static let page = dyn(0xF4F2EF, 0x171513)      // 暖纸底
    static let canvas = page
    static let panel = dyn(0xFFFFFF, 0x211F1D)     // 卡片
    static let raised = panel
    static let field = dyn(0xF6F4F1, 0x2A2825)     // 输入框/图标底
    static let subtle = field
    static let line = dyn(0xE6E3DE, 0x302D29)      // 发丝线
    static let line2 = dyn(0xE0DCD5, 0x3A3732)

    // 墨色层级
    static let ink = dyn(0x282623, 0xECE9E3)
    static let ink2 = dyn(0x55524C, 0xC3BFB6)
    static let sub = dyn(0x7A766E, 0x928D83)
    static let faint = dyn(0xA6A199, 0x635E55)
    static let secondaryInk = sub

    // 语义状态色（唯一的彩色嗓门）
    static let run = dyn(0xA9760F, 0xD9A04A)       // 运行/等待 · 琥珀
    static let runWeak = dyn(0xF4EDDB, 0x2A2213)
    static let ok = dyn(0x3F7D4E, 0x4BC383)        // 完成 · 绿
    static let okWeak = dyn(0xE8EFE6, 0x13241A)
    static let block = dyn(0xBD4A3D, 0xEC7A70)     // 需要你/阻塞 · 红
    static let blockWeak = dyn(0xF6E9E5, 0x2C1A16)

    // 旧命名别名（现有视图无需改动即自动换皮）
    static let running = run
    static let waiting = run
    static let success = ok
    static let failure = block

    // 主按钮 / 反白
    static let onInk = dyn(0xFDFCFA, 0x171513)

    static let brandBackground = dyn(0x1D2430, 0xF2F5FA)
    static let brandForeground = dyn(0xF2F5FA, 0x1D2430)

    static func color(for tone: StatusTone) -> Color {
        switch tone {
        case .neutral: return sub
        case .running: return run
        case .waiting: return run
        case .success: return ok
        case .failure: return block
        }
    }

    static func weak(for tone: StatusTone) -> Color {
        switch tone {
        case .neutral: return field
        case .running, .waiting: return runWeak
        case .success: return okWeak
        case .failure: return blockWeak
        }
    }
}

/// 等宽字体（数字/ID/时间戳/状态）—— 近似 IBM Plex Mono，用 SF Mono。
enum RTFont {
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

/// 按钮态：墨色实心 / 描边幽灵 / 红字幽灵 / 绿实心(放行) / 红实心(确认危险)。
struct RTActionStyle: ButtonStyle {
    enum Kind { case primary, ghost, destructive, approve, danger }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        let bg: Color
        let fg: Color
        let border: Color
        switch kind {
        case .primary: bg = RTTheme.ink; fg = RTTheme.onInk; border = .clear
        case .ghost: bg = .clear; fg = RTTheme.ink2; border = RTTheme.line2
        case .destructive: bg = .clear; fg = RTTheme.block; border = RTTheme.blockWeak
        case .approve: bg = RTTheme.ok; fg = RTTheme.onInk; border = .clear
        case .danger: bg = RTTheme.block; fg = RTTheme.onInk; border = .clear
        }
        return configuration.label
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .foregroundStyle(fg)
            .background(bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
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

struct SymbolTile: View {
    let symbol: String
    let tone: StatusTone
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.43, weight: .semibold))
            .foregroundStyle(RTTheme.color(for: tone))
            .frame(width: size, height: size)
            .background(RTTheme.weak(for: tone), in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
    }
}

struct Panel<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(RTTheme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(RTTheme.line, lineWidth: 1)
            )
    }
}

struct ScreenIntro: View {
    let eyebrow: String?
    let title: String
    let detail: String
    var symbol: String?

    init(eyebrow: String? = nil, title: String, detail: String, symbol: String? = nil) {
        self.eyebrow = eyebrow
        self.title = title
        self.detail = detail
        self.symbol = symbol
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                if let eyebrow {
                    Text(eyebrow.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(RTTheme.sub)
                        .tracking(0.7)
                }
                Text(title)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(RTTheme.ink)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(RTTheme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let symbol {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RTTheme.ink2)
                    .frame(width: 46, height: 46)
                    .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
        }
        .padding(.vertical, 4)
    }
}

struct HostStatusLabel: View {
    let host: HostStatus?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "desktopcomputer")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(RTTheme.ink2)
                .frame(width: 28, height: 28)
                .background(RTTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(host?.name ?? "尚未连接")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RTTheme.ink)
                    .lineLimit(1)
                StatusLabel(
                    text: host?.isOnline == true ? "桌面端在线" : "桌面端离线",
                    tone: host?.isOnline == true ? .success : .neutral
                )
            }
        }
    }
}

/// 照 15_confirm 的暖色底部确认弹层（替代原生 confirmationDialog）。
struct RTConfirmSheet: ViewModifier {
    @Binding var isPresented: Bool
    var title: String
    var message: String
    var confirmLabel: String
    var onConfirm: () -> Void

    func body(content: Content) -> some View {
        content.accessibilityHidden(isPresented).overlay {
            if isPresented {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .onTapGesture { dismiss() }
                    VStack(spacing: 0) {
                        Capsule().fill(RTTheme.line2).frame(width: 38, height: 5)
                            .padding(.top, 12).padding(.bottom, 20)
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(RTTheme.block)
                            .frame(width: 54, height: 54)
                            .background(RTTheme.blockWeak, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .padding(.bottom, 16)
                        Text(title)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(RTTheme.ink)
                            .padding(.bottom, 9)
                        Text(message)
                            .font(.system(size: 14.5))
                            .foregroundStyle(RTTheme.sub)
                            .multilineTextAlignment(.center)
                            .lineSpacing(2)
                            .frame(maxWidth: 300)
                            .padding(.bottom, 22)
                        Button(confirmLabel) { dismiss(); onConfirm() }
                            .accessibilityIdentifier("confirm-destructive-action")
                            .buttonStyle(RTActionStyle(kind: .danger))
                        Button("再想想") { dismiss() }
                            .buttonStyle(RTActionStyle(kind: .ghost))
                            .padding(.top, 10)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 0)
                    .padding(.bottom, 40)
                    .frame(maxWidth: .infinity)
                    .background(RTTheme.panel, in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous))
                    .transition(.move(edge: .bottom))
                    .ignoresSafeArea(edges: .bottom)
                }
                .animation(.snappy(duration: 0.28), value: isPresented)
                .zIndex(30)
            }
        }
    }

    private func dismiss() {
        withAnimation(.snappy(duration: 0.24)) { isPresented = false }
    }
}

extension View {
    func rtConfirmSheet(
        isPresented: Binding<Bool>,
        title: String,
        message: String,
        confirmLabel: String,
        onConfirm: @escaping () -> Void
    ) -> some View {
        modifier(RTConfirmSheet(isPresented: isPresented, title: title, message: message, confirmLabel: confirmLabel, onConfirm: onConfirm))
    }
}

extension Date {
    var rtRelative: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}

struct RTEmptyArtwork: View {
    enum Illustration: String {
        case activity = "EmptyActivity"
        case teams = "EmptyTeams"
        case missingAsset = "EmptyMissingAsset"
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

struct RTUnavailableState: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey? = nil
    let illustration: RTEmptyArtwork.Illustration

    var body: some View {
        ContentUnavailableView {
            VStack(spacing: 10) {
                RTEmptyArtwork(illustration: illustration)
                Text(title)
                    .font(.title3.weight(.semibold))
            }
        } description: {
            if let message {
                Text(message)
            }
        }
    }
}

/// Shared read recovery. The caller retains ownership of data, permissions and navigation.
struct RTLoadFailure: View {
    enum Size { case page, modal, local }
    let title: String
    var size: Size = .page
    var busy: Bool = false
    let retry: () async -> Void
    @State private var pending = false

    var body: some View {
        Group {
            if size == .local {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(RTTheme.sub)
                    Text(title).font(.system(size: 13)).foregroundStyle(RTTheme.ink2)
                    Spacer(minLength: 0)
                    retryButton
                }
            } else {
                VStack(spacing: 0) {
                    RTIllustration(asset: "LoadFailure", width: size == .page ? 224 : 168)
                    Text(title)
                        .font(.system(size: size == .page ? 20 : 16, weight: .medium))
                        .foregroundStyle(RTTheme.ink)
                        .multilineTextAlignment(.center)
                        .padding(.top, size == .page ? 16 : 12)
                    retryButton.padding(.top, size == .page ? 17 : 14)

                }
                .padding(.horizontal, 24).padding(.vertical, 28)
                .frame(maxWidth: 560)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var retryButton: some View {
        Button {
            guard !pending && !busy else { return }
            pending = true
            Task { await retry(); pending = false }
        } label: {
            HStack(spacing: 8) {
                if pending || busy { ProgressView().controlSize(.small).tint(size == .local ? RTTheme.ink : RTTheme.panel) }
                else { Image(systemName: "arrow.clockwise").font(.system(size: 14)) }
                Text(pending || busy ? "加载中" : size == .local ? "重试" : "重新加载")
                    .font(.system(size: 13, weight: .medium))
            }
            .frame(width: size == .local ? 96 : 120, height: size == .local ? 32 : 36)
            .foregroundStyle(size == .local ? RTTheme.ink : RTTheme.panel)
            .background(size == .local ? RTTheme.panel : RTTheme.ink, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(size == .local ? RTTheme.line : .clear, lineWidth: 1))
            .opacity(pending || busy ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(pending || busy)
        .accessibilityLabel(pending || busy ? "加载中" : size == .local ? "重试" : "重新加载")
    }
}
