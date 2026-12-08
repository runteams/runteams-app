import SwiftUI

struct RTTaskStatusMotion: View {
    enum Symbol: Hashable {
        case dots, bell, clock, warning, pauseDot, check

        var hasMotion: Bool {
            switch self {
            case .dots, .bell, .clock: return true
            case .warning, .pauseDot, .check: return false
            }
        }
    }

    let symbol: Symbol
    let animates: Bool
    @State private var startedAt = Date.now

    var body: some View {
        TimelineView(.animation(paused: !animates || !symbol.hasMotion)) { timeline in
            let elapsed = animates ? max(0, timeline.date.timeIntervalSince(startedAt)) : 0
            Canvas { context, size in
                draw(in: context, size: size.width, elapsed: elapsed)
            }
        }
        .onChange(of: animates) { _, active in
            if active { startedAt = .now }
        }
    }

    private func draw(in context: GraphicsContext, size: CGFloat, elapsed: TimeInterval) {
        switch symbol {
        case .dots: drawDots(in: context, size: size, elapsed: elapsed)
        case .bell: Self.drawBell(in: context, size: size, frame: elapsed * 29.97)
        case .clock: Self.drawClock(in: context, size: size, frame: elapsed * 30)
        case .warning: Self.stroke(Self.warning, in: context, size: size, scale: 0.9, width: 1.75)
        case .pauseDot:
            let diameter = size * 7 / 16
            let origin = (size - diameter) / 2
            context.fill(Path(ellipseIn: CGRect(x: origin, y: origin, width: diameter, height: diameter)), with: .foreground)
        case .check: Self.stroke(Self.check, in: context, size: size, scale: 1, width: 2)
        }
    }

    // Match the desktop work-status.css geometry and clockwise pulse.
    private static let dotPeriod = 1.4
    private static let dotOffsets = [0.0, 1.05, 0.35, 0.7]
    private static let dotPulse: [Keyframe] = [
        .init(0, 0.28, 0.4, 0.2), .init(0.24, 1, 0.4, 0.2), .init(0.67, 0.28),
    ]

    private func drawDots(in context: GraphicsContext, size: CGFloat, elapsed: TimeInterval) {
        let unit = size / 16
        for (index, offset) in Self.dotOffsets.enumerated() {
            let phase = (elapsed + offset).truncatingRemainder(dividingBy: Self.dotPeriod) / Self.dotPeriod
            var dot = context
            dot.opacity = animates ? Self.value(at: phase, keyframes: Self.dotPulse) : 1
            let center = CGPoint(x: (4.5 + CGFloat(index % 2) * 7) * unit,
                                 y: (4.5 + CGFloat(index / 2) * 7) * unit)
            let diameter = 3.3 * unit
            dot.fill(Path(ellipseIn: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2,
                                           width: diameter, height: diameter)), with: .foreground)
        }
    }

    // Bell and clock paths and motion adapted from useAnimations.
    // See the bundled RTTaskStatusMotion-LICENSE.txt.
    private struct Keyframe {
        let frame: Double
        let value: Double
        let easing: UnitCurve

        init(_ frame: Double, _ value: Double, _ startX: CGFloat = 0.3,
             _ endX: CGFloat = 0.3, _ endY: CGFloat = 1) {
            self.frame = frame
            self.value = value
            easing = .bezier(startControlPoint: .init(x: startX, y: 0), endControlPoint: .init(x: endX, y: endY))
        }
    }

    private static let bellSwing: [Keyframe] = [
        .init(0, 0, 0.7, 0.455), .init(7, 18, 0.7, 0.279), .init(14, -18, 0.7, 0.334, 0.997),
        .init(23, 18, 0.7, 0.335), .init(31, -9, 0.7, 0.7), .init(38, 5, 0.3, 0.194, 1.949), .init(50, 0),
    ]
    private static let clapperSwing: [Keyframe] = [
        .init(0, 0), .init(6.944, -20), .init(13.89, 20), .init(20.834, -20, 0.3, 0.579),
        .init(26, 9.717), .init(37, -10, 0.35, 0.357, 1.262), .init(45, 0),
    ]
    private static let badgeEase = UnitCurve.bezier(
        startControlPoint: .init(x: 0.7, y: 0), endControlPoint: .init(x: 0.7, y: 1)
    )
    private static let bell = Path { path in
        path.move(to: .init(x: 10, y: 7.5))
        path.addLine(to: .init(x: -10, y: 7.5))
        path.addCurve(to: .init(x: -7, y: 4.5), control1: .init(x: -8.343, y: 7.5), control2: .init(x: -7, y: 6.157))
        path.addLine(to: .init(x: -7, y: -0.5))
        path.addCurve(to: .init(x: 0, y: -7.5), control1: .init(x: -7, y: -4.366), control2: .init(x: -3.866, y: -7.5))
        path.addCurve(to: .init(x: 7, y: -0.5), control1: .init(x: 3.866, y: -7.5), control2: .init(x: 7, y: -4.366))
        path.addLine(to: .init(x: 7, y: 4.5))
        path.addCurve(to: .init(x: 10, y: 7.5), control1: .init(x: 7, y: 6.157), control2: .init(x: 8.343, y: 7.5))
        path.closeSubpath()
    }
    private static let clapper = Path { path in
        path.move(to: .init(x: 1.73, y: -0.641))
        path.addCurve(to: .init(x: -1.004, y: 0.085), control1: .init(x: 1.176, y: 0.314), control2: .init(x: -0.048, y: 0.64))
        path.addCurve(to: .init(x: -1.73, y: -0.641), control1: .init(x: -1.305, y: -0.089), control2: .init(x: -1.555, y: -0.34))
    }

    private static func value(at frame: Double, keyframes: [Keyframe]) -> Double {
        for (start, end) in zip(keyframes, keyframes.dropFirst()) where frame < end.frame {
            let fraction = start.easing.value(at: (frame - start.frame) / (end.frame - start.frame))
            return start.value + (end.value - start.value) * fraction
        }
        return keyframes.last?.value ?? 0
    }

    private static func drawBell(in context: GraphicsContext, size: CGFloat, frame: Double) {
        let frame = frame.truncatingRemainder(dividingBy: 60)
        let stroke = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        var icon = normalized(context, size: size, units: 32, scale: 1.13)

        var swinging = icon
        swinging.translateBy(x: 15.312, y: 7.625)
        swinging.rotate(by: .degrees(value(at: frame, keyframes: bellSwing)))

        var outline = swinging
        outline.translateBy(x: -0.071, y: 6.52)
        outline.stroke(bell, with: .foreground, style: stroke)

        var movingClapper = swinging
        movingClapper.translateBy(x: 0.083, y: 0.603)
        movingClapper.rotate(by: .degrees(value(at: frame, keyframes: clapperSwing)))
        movingClapper.translateBy(x: -0.154, y: 18.057)
        movingClapper.stroke(clapper, with: .foreground, style: stroke)

        let badgeProgress = min(1, max(0, (frame - 34) / 9))
        let scale = badgeEase.value(at: badgeProgress)
        let radius = 6 * scale
        icon.opacity = badgeProgress
        icon.fill(Path(ellipseIn: CGRect(x: 23 - radius, y: 7.125 - 0.125 * scale - radius,
                                         width: radius * 2, height: radius * 2)), with: .foreground)
    }

    private static let hourHand: [Keyframe] = [
        .init(0, 0, 0, 0.58), .init(4, -15, 0.42, 0.58), .init(24, 370, 0.42, 0.58), .init(30, 360),
    ]
    private static let minuteHand: [Keyframe] = [
        .init(0, 0, 0.42, 0.58), .init(24, 0, 0, 0.58), .init(27, 6, 0.42, 0.58), .init(32, 0),
    ]
    private static let clockFace = Path(ellipseIn: CGRect(x: 6, y: 6, width: 20, height: 20))
    private static let hourLine = Path { path in
        path.move(to: .init(x: 0, y: -6))
        path.addLine(to: .zero)
    }
    private static let minuteLine = Path { path in
        path.move(to: .zero)
        path.addLine(to: .init(x: 4, y: 2))
    }

    private static func drawClock(in context: GraphicsContext, size: CGFloat, frame: Double) {
        let frame = frame.truncatingRemainder(dividingBy: 40)
        let style = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        var face = normalized(context, size: size, units: 32, scale: 1.15)
        face.stroke(clockFace, with: .foreground, style: style)
        face.translateBy(x: 16, y: 16)

        var minute = face
        minute.rotate(by: .degrees(value(at: frame, keyframes: minuteHand)))
        minute.stroke(minuteLine, with: .foreground, style: style)

        var hour = face
        hour.rotate(by: .degrees(value(at: frame, keyframes: hourHand)))
        hour.stroke(hourLine, with: .foreground, style: style)
    }

    private static let warning = Path { path in
        path.addEllipse(in: CGRect(x: 2, y: 2, width: 20, height: 20))
        path.move(to: .init(x: 12, y: 7))
        path.addLine(to: .init(x: 12, y: 13))
        path.move(to: .init(x: 12, y: 17))
        path.addLine(to: .init(x: 12.01, y: 17))
    }
    private static let check = Path { path in
        path.addLines([.init(x: 20, y: 6), .init(x: 9, y: 17), .init(x: 4, y: 12)])
    }
    private static func stroke(_ path: Path, in context: GraphicsContext, size: CGFloat, scale: CGFloat, width: CGFloat) {
        normalized(context, size: size, units: 24, scale: scale)
            .stroke(path, with: .foreground, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private static func normalized(_ context: GraphicsContext, size: CGFloat, units: CGFloat, scale: CGFloat) -> GraphicsContext {
        let padding = size * (1 - scale) / 2
        let unit = size * scale / units
        var icon = context
        icon.translateBy(x: padding, y: padding)
        icon.scaleBy(x: unit, y: unit)
        return icon
    }
}
