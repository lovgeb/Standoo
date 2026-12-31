import Foundation
import StandooCore
import SwiftUI

/// Renders all 6 calm animated break backgrounds purely with TimelineView + Canvas (macOS 14+ safe).
/// Respects macOS Reduce Motion and in-app Pause Animations, rendering a static frame at t = 0 when reduced/paused.
struct AnimatedBackgroundView: View {
    let preset: AnimatedBackgroundPreset
    var isPaused: Binding<Bool>? = nil
    var isPausedValue: Bool = false
    var showsPauseControl: Bool = false

    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @ObservedObject private var motionPolicy = MotionPolicy.shared

    private var effectivePaused: Bool {
        isPaused?.wrappedValue ?? isPausedValue
    }

    private var shouldFreeze: Bool {
        motionPolicy.shouldReduceMotion(
            environmentReduceMotion: envReduceMotion,
            pauseAnimations: effectivePaused
        )
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if shouldFreeze {
                    Canvas { context, size in
                        drawPreset(context: &context, size: size, t: 0)
                    }
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        let t = timeline.date.timeIntervalSinceReferenceDate
                        Canvas { context, size in
                            drawPreset(context: &context, size: size, t: t)
                        }
                    }
                }
            }
            .ignoresSafeArea()
            .decorativeAccessibilityHidden()

            if showsPauseControl, let pauseBinding = isPaused {
                let paused = pauseBinding.wrappedValue
                Button {
                    pauseBinding.wrappedValue.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: paused ? "play.fill" : "pause.fill")
                            .font(.caption2.weight(.semibold))
                            .decorativeAccessibilityHidden()
                        Text(paused ? "Resume Motion" : "Pause Motion")
                            .font(DesignTokens.Typography.caption2Emphasis)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                    .minimumHitTarget(minSize: 24)
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 12))
                .accessibilityLabel(paused ? "Resume background animation" : "Pause background animation")
                .padding(8)
            }
        }
    }

    private func drawPreset(context: inout GraphicsContext, size: CGSize, t: Double) {
        switch preset {
        case .aurora:
            drawAurora(context: &context, size: size, t: t)
        case .vortex:
            drawVortex(context: &context, size: size, t: t)
        case .nebula:
            drawNebula(context: &context, size: size, t: t)
        case .galaxy:
            drawGalaxy(context: &context, size: size, t: t)
        case .oceanDrift:
            drawOceanDrift(context: &context, size: size, t: t)
        case .warmDusk:
            drawWarmDusk(context: &context, size: size, t: t)
        }
    }

    private func drawBaseGradient(context: inout GraphicsContext, size: CGSize, colors: [Color]) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: colors),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )
    }

    private func drawGlowOrb(context: inout GraphicsContext, center: CGPoint, radius: CGFloat, color: Color, opacity: Double) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: rect),
            with: .radialGradient(
                Gradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.25), .clear]),
                center: center,
                startRadius: 0,
                endRadius: radius
            )
        )
    }

    private func drawAurora(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.03, green: 0.08, blue: 0.14),
            Color(red: 0.04, green: 0.12, blue: 0.18),
            Color(red: 0.06, green: 0.07, blue: 0.16)
        ])
        let s = max(size.width, size.height)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.28 + 0.12 * sin(t * 0.22)), y: size.height * (0.32 + 0.10 * cos(t * 0.18))),
                    radius: s * 0.55,
                    color: Color(red: 0.12, green: 0.78, blue: 0.68), opacity: 0.34)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.74 + 0.11 * cos(t * 0.17)), y: size.height * (0.38 + 0.14 * sin(t * 0.21))),
                    radius: s * 0.50,
                    color: Color(red: 0.22, green: 0.52, blue: 0.92), opacity: 0.30)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.50 + 0.16 * sin(t * 0.14)), y: size.height * (0.78 + 0.08 * cos(t * 0.19))),
                    radius: s * 0.45,
                    color: Color(red: 0.38, green: 0.85, blue: 0.66), opacity: 0.22)
    }

    private func drawVortex(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.04, green: 0.04, blue: 0.10),
            Color(red: 0.08, green: 0.06, blue: 0.18)
        ])
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let maxR = hypot(size.width, size.height) * 0.52
        for ring in 0..<8 {
            let phase = t * 0.18 + Double(ring) * 0.78
            let radius = maxR * (0.18 + Double(ring) * 0.11)
            let dx = cos(phase) * radius * 0.08
            let dy = sin(phase * 0.9) * radius * 0.08
            var path = Path()
            let rect = CGRect(x: center.x + dx - radius, y: center.y + dy - radius, width: radius * 2, height: radius * 2)
            path.addEllipse(in: rect)
            let hue = 0.52 + 0.14 * sin(phase * 0.5)
            context.stroke(path, with: .color(Color(hue: hue, saturation: 0.62, brightness: 0.85, opacity: 0.12)), lineWidth: max(18, maxR * 0.08))
        }
        drawGlowOrb(context: &context, center: center, radius: maxR * 0.36, color: Color(red: 0.25, green: 0.82, blue: 0.85), opacity: 0.20)
    }

    private func drawNebula(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.06, green: 0.03, blue: 0.12),
            Color(red: 0.10, green: 0.04, blue: 0.16),
            Color(red: 0.04, green: 0.06, blue: 0.14)
        ])
        let s = max(size.width, size.height)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.30 + 0.08 * sin(t * 0.15)), y: size.height * (0.42 + 0.08 * cos(t * 0.13))),
                    radius: s * 0.48,
                    color: Color(red: 0.68, green: 0.26, blue: 0.78), opacity: 0.30)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.68 + 0.09 * cos(t * 0.12)), y: size.height * (0.55 + 0.09 * sin(t * 0.16))),
                    radius: s * 0.52,
                    color: Color(red: 0.24, green: 0.44, blue: 0.94), opacity: 0.32)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.52 + 0.10 * sin(t * 0.18)), y: size.height * (0.28 + 0.07 * sin(t * 0.14))),
                    radius: s * 0.38,
                    color: Color(red: 0.92, green: 0.42, blue: 0.62), opacity: 0.20)
    }

    private func drawGalaxy(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.02, green: 0.03, blue: 0.08),
            Color(red: 0.05, green: 0.06, blue: 0.14)
        ])
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let s = max(size.width, size.height)
        drawGlowOrb(context: &context, center: center, radius: s * 0.45, color: Color(red: 0.30, green: 0.42, blue: 0.85), opacity: 0.22)
        drawGlowOrb(context: &context, center: center, radius: s * 0.22, color: Color(red: 0.75, green: 0.84, blue: 1.0), opacity: 0.16)

        // Subtle deterministic starfield drifting gently
        for i in 0..<72 {
            let fi = Double(i)
            let baseAngle = fi * 2.39996 + t * 0.025
            let distFactor = sqrt(fi / 72.0) * 0.58
            let x = center.x + cos(baseAngle) * size.width * distFactor
            let y = center.y + sin(baseAngle) * size.height * distFactor
            let twinkle = 0.35 + 0.55 * (0.5 + 0.5 * sin(t * 1.1 + fi * 1.7))
            let r: CGFloat = (i % 7 == 0) ? 2.4 : ((i % 3 == 0) ? 1.6 : 1.0)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(Color.white.opacity(twinkle * 0.75)))
        }
    }

    private func drawOceanDrift(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.02, green: 0.11, blue: 0.19),
            Color(red: 0.04, green: 0.20, blue: 0.28),
            Color(red: 0.03, green: 0.12, blue: 0.22)
        ])
        let s = max(size.width, size.height)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.5 + 0.18 * sin(t * 0.16)), y: size.height * 0.22),
                    radius: s * 0.46,
                    color: Color(red: 0.18, green: 0.68, blue: 0.78), opacity: 0.28)
        for wave in 0..<4 {
            var path = Path()
            let baseY = size.height * (0.48 + Double(wave) * 0.13)
            path.move(to: CGPoint(x: 0, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: baseY))
            let steps = 40
            for step in 0...steps {
                let x = size.width * Double(step) / Double(steps)
                let y = baseY + sin(Double(step) * 0.22 + t * (0.35 + Double(wave) * 0.08) + Double(wave) * 1.4) * 24.0
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            context.fill(path, with: .color(Color(red: 0.12, green: 0.56, blue: 0.66).opacity(0.08 + Double(wave) * 0.03)))
        }
    }

    private func drawWarmDusk(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.12, green: 0.07, blue: 0.14),
            Color(red: 0.20, green: 0.10, blue: 0.14),
            Color(red: 0.10, green: 0.08, blue: 0.16)
        ])
        let s = max(size.width, size.height)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.45 + 0.14 * sin(t * 0.13)), y: size.height * (0.72 + 0.06 * cos(t * 0.17))),
                    radius: s * 0.52,
                    color: Color(red: 0.94, green: 0.48, blue: 0.28), opacity: 0.26)
        drawGlowOrb(context: &context,
                    center: CGPoint(x: size.width * (0.70 + 0.10 * cos(t * 0.15)), y: size.height * (0.32 + 0.08 * sin(t * 0.12))),
                    radius: s * 0.42,
                    color: Color(red: 0.82, green: 0.36, blue: 0.52), opacity: 0.22)
    }
}

/// Renders procedural textures for LookAway 2.5's Split-the-Screen center band.
struct SplitTextureSurfaceView: View {
    let texture: SplitTexturePreset

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(baseColor))

            switch texture {
            case .linen:
                drawLinen(context: &context, size: size)
            case .leatherDark, .leatherSaddle, .leatherOlive:
                drawLeather(context: &context, size: size)
            case .cuttingMatGreen, .cuttingMatNavy, .cuttingMatCharcoal, .cuttingMatTerracotta, .cuttingMatSand:
                drawCuttingMat(context: &context, size: size)
            case .brushedMetal:
                drawBrushedMetal(context: &context, size: size)
            }

            // Subtle top & bottom inner bevel shadows for depth where the desktop splits apart
            context.fill(
                Path(CGRect(x: 0, y: 0, width: size.width, height: 28)),
                with: .linearGradient(
                    Gradient(colors: [Color.black.opacity(0.45), .clear]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: 28)
                )
            )
            context.fill(
                Path(CGRect(x: 0, y: size.height - 28, width: size.width, height: 28)),
                with: .linearGradient(
                    Gradient(colors: [.clear, Color.black.opacity(0.45)]),
                    startPoint: CGPoint(x: 0, y: size.height - 28),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
        }
    }

    private var baseColor: Color {
        switch texture {
        case .linen: return Color(red: 0.24, green: 0.23, blue: 0.21)
        case .leatherDark: return Color(red: 0.16, green: 0.12, blue: 0.10)
        case .leatherSaddle: return Color(red: 0.30, green: 0.18, blue: 0.11)
        case .leatherOlive: return Color(red: 0.17, green: 0.21, blue: 0.15)
        case .cuttingMatGreen: return Color(red: 0.08, green: 0.25, blue: 0.21)
        case .cuttingMatNavy: return Color(red: 0.09, green: 0.16, blue: 0.27)
        case .cuttingMatCharcoal: return Color(red: 0.15, green: 0.16, blue: 0.18)
        case .cuttingMatTerracotta: return Color(red: 0.35, green: 0.18, blue: 0.14)
        case .cuttingMatSand: return Color(red: 0.33, green: 0.29, blue: 0.23)
        case .brushedMetal: return Color(red: 0.22, green: 0.24, blue: 0.27)
        }
    }

    private func drawLinen(context: inout GraphicsContext, size: CGSize) {
        let step: CGFloat = 6
        var pathH = Path()
        var y: CGFloat = 0
        while y < size.height {
            pathH.move(to: CGPoint(x: 0, y: y))
            pathH.addLine(to: CGPoint(x: size.width, y: y))
            y += step
        }
        var pathV = Path()
        var x: CGFloat = 0
        while x < size.width {
            pathV.move(to: CGPoint(x: x, y: 0))
            pathV.addLine(to: CGPoint(x: x, y: size.height))
            x += step
        }
        context.stroke(pathH, with: .color(.white.opacity(0.05)), lineWidth: 1)
        context.stroke(pathV, with: .color(.black.opacity(0.12)), lineWidth: 1)
    }

    private func drawLeather(context: inout GraphicsContext, size: CGSize) {
        // Subtle deterministic pebbled stipple pattern + stitched border lines
        let step: CGFloat = 14
        var row = 0
        var y: CGFloat = 0
        while y < size.height {
            let offset: CGFloat = (row % 2 == 0) ? 0 : step * 0.5
            var x: CGFloat = -offset
            while x < size.width {
                let seed = sin(Double(x * 12.9898 + y * 78.233)) * 43758.5453
                let frac = seed - floor(seed)
                let opacity = 0.03 + frac * 0.05
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: 5, height: 4)),
                    with: .color(frac > 0.5 ? .white.opacity(opacity) : .black.opacity(opacity * 1.4))
                )
                x += step
            }
            y += step * 0.85
            row += 1
        }
        // Subtle stitch lines near top & bottom edge
        let stitch = StrokeStyle(lineWidth: 1.5, dash: [8, 6])
        var topStitch = Path()
        topStitch.move(to: CGPoint(x: 0, y: 12))
        topStitch.addLine(to: CGPoint(x: size.width, y: 12))
        var botStitch = Path()
        botStitch.move(to: CGPoint(x: 0, y: size.height - 12))
        botStitch.addLine(to: CGPoint(x: size.width, y: size.height - 12))
        context.stroke(topStitch, with: .color(.white.opacity(0.20)), style: stitch)
        context.stroke(botStitch, with: .color(.white.opacity(0.20)), style: stitch)
    }

    private func drawCuttingMat(context: inout GraphicsContext, size: CGSize) {
        let minor: CGFloat = 20
        let major: CGFloat = 100
        var minorPath = Path()
        var majorPath = Path()

        var x: CGFloat = 0
        while x <= size.width {
            if Int(x) % Int(major) == 0 {
                majorPath.move(to: CGPoint(x: x, y: 0))
                majorPath.addLine(to: CGPoint(x: x, y: size.height))
            } else {
                minorPath.move(to: CGPoint(x: x, y: 0))
                minorPath.addLine(to: CGPoint(x: x, y: size.height))
            }
            x += minor
        }
        var y: CGFloat = 0
        while y <= size.height {
            if Int(y) % Int(major) == 0 {
                majorPath.move(to: CGPoint(x: 0, y: y))
                majorPath.addLine(to: CGPoint(x: size.width, y: y))
            } else {
                minorPath.move(to: CGPoint(x: 0, y: y))
                minorPath.addLine(to: CGPoint(x: size.width, y: y))
            }
            y += minor
        }
        context.stroke(minorPath, with: .color(.white.opacity(0.08)), lineWidth: 0.75)
        context.stroke(majorPath, with: .color(.white.opacity(0.20)), lineWidth: 1.2)
    }

    private func drawBrushedMetal(context: inout GraphicsContext, size: CGSize) {
        var y: CGFloat = 0
        while y < size.height {
            let seed = sin(Double(y * 19.19)) * 12345.67
            let frac = seed - floor(seed)
            let line = Path(CGRect(x: 0, y: y, width: size.width, height: 1.2))
            context.fill(line, with: .color(frac > 0.5 ? .white.opacity(0.03 + frac * 0.04) : .black.opacity(0.05)))
            y += 2.2
        }
    }
}
