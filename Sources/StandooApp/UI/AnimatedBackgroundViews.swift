import Foundation
import StandooCore
import SwiftUI

/// Renders all 6 calm animated break backgrounds using GPU-accelerated runtime-compiled
/// Metal FBM shaders (zero banding via TPDF dithering), falling back seamlessly to silky
/// SwiftUI Canvas rendering when Metal is unavailable.
struct AnimatedBackgroundView: View {
    let preset: AnimatedBackgroundPreset
    var isAnimating: Bool = true
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

    var body: some View {
        let active = isAnimating && !a11y.isReduceMotionEnabled
        Group {
            if MetalShaderLibrary.shared.isAvailable {
                AtmosphericGradientMetalView(preset: preset, isAnimating: active)
            } else {
                canvasFallback(active: active)
            }
        }
        .ignoresSafeArea()
    }

    private func canvasFallback(active: Bool) -> some View {
        TimelineView(.animation(minimumInterval: active ? 1.0 / 30.0 : 60.0, paused: !active)) { timeline in
            let t = active ? timeline.date.timeIntervalSinceReferenceDate : 0.0
            Canvas { context, size in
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
        }
    }

    private func drawBaseGradient(context: inout GraphicsContext, size: CGSize, colors: [Color]) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: colors),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )
    }

    private func drawGlowOrb(context: inout GraphicsContext, center: CGPoint, radius: CGFloat, color: Color, opacity: Double) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: rect),
            with: .radialGradient(
                Gradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.35), color.opacity(opacity * 0.08), .clear]),
                center: center,
                startRadius: 0,
                endRadius: radius
            )
        )
    }

    private func drawAurora(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.02, green: 0.06, blue: 0.11),
            Color(red: 0.03, green: 0.10, blue: 0.16),
            Color(red: 0.05, green: 0.06, blue: 0.14)
        ])
        let s = max(size.width, size.height)
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.28 + 0.12 * sin(t * 0.22)), y: size.height * (0.32 + 0.10 * cos(t * 0.18))),
            radius: s * 0.56,
            color: Color(red: 0.10, green: 0.78, blue: 0.68),
            opacity: 0.36
        )
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.74 + 0.11 * cos(t * 0.17)), y: size.height * (0.38 + 0.14 * sin(t * 0.21))),
            radius: s * 0.52,
            color: Color(red: 0.20, green: 0.48, blue: 0.90),
            opacity: 0.32
        )
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.50 + 0.16 * sin(t * 0.14)), y: size.height * (0.78 + 0.08 * cos(t * 0.19))),
            radius: s * 0.46,
            color: Color(red: 0.36, green: 0.85, blue: 0.66),
            opacity: 0.24
        )
    }

    private func drawVortex(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.03, green: 0.03, blue: 0.09),
            Color(red: 0.07, green: 0.05, blue: 0.16)
        ])
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let maxR = hypot(size.width, size.height) * 0.54
        for ring in 0..<10 {
            let phase = t * 0.18 + Double(ring) * 0.68
            let radius = maxR * (0.14 + Double(ring) * 0.095)
            let dx = cos(phase) * radius * 0.07
            let dy = sin(phase * 0.9) * radius * 0.07
            var path = Path()
            path.addEllipse(in: CGRect(x: center.x + dx - radius, y: center.y + dy - radius, width: radius * 2, height: radius * 2))
            let hue = 0.52 + 0.16 * sin(phase * 0.5)
            context.stroke(
                path,
                with: .color(Color(hue: hue, saturation: 0.65, brightness: 0.86, opacity: 0.11)),
                lineWidth: max(18, maxR * 0.075)
            )
        }
        drawGlowOrb(context: &context, center: center, radius: maxR * 0.36, color: Color(red: 0.25, green: 0.82, blue: 0.85), opacity: 0.24)
    }

    private func drawNebula(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.05, green: 0.025, blue: 0.10),
            Color(red: 0.09, green: 0.04, blue: 0.15),
            Color(red: 0.04, green: 0.06, blue: 0.13)
        ])
        let s = max(size.width, size.height)
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.30 + 0.08 * sin(t * 0.15)), y: size.height * (0.42 + 0.08 * cos(t * 0.13))),
            radius: s * 0.50,
            color: Color(red: 0.68, green: 0.26, blue: 0.78),
            opacity: 0.32
        )
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.68 + 0.09 * cos(t * 0.12)), y: size.height * (0.55 + 0.09 * sin(t * 0.16))),
            radius: s * 0.54,
            color: Color(red: 0.24, green: 0.44, blue: 0.94),
            opacity: 0.34
        )
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.52 + 0.10 * sin(t * 0.18)), y: size.height * (0.28 + 0.07 * sin(t * 0.14))),
            radius: s * 0.40,
            color: Color(red: 0.92, green: 0.42, blue: 0.62),
            opacity: 0.22
        )
    }

    private func drawGalaxy(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.015, green: 0.025, blue: 0.07),
            Color(red: 0.045, green: 0.055, blue: 0.13)
        ])
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let s = max(size.width, size.height)
        drawGlowOrb(context: &context, center: center, radius: s * 0.46, color: Color(red: 0.28, green: 0.42, blue: 0.85), opacity: 0.24)
        drawGlowOrb(context: &context, center: center, radius: s * 0.22, color: Color(red: 0.78, green: 0.86, blue: 1.0), opacity: 0.18)

        for i in 0..<88 {
            let fi = Double(i)
            let baseAngle = fi * 2.39996 + t * 0.022
            let distFactor = sqrt(fi / 88.0) * 0.58
            let x = center.x + cos(baseAngle) * size.width * distFactor
            let y = center.y + sin(baseAngle) * size.height * distFactor
            let twinkle = 0.35 + 0.55 * (0.5 + 0.5 * sin(t * 1.1 + fi * 1.7))
            let r: CGFloat = (i % 9 == 0) ? 2.2 : ((i % 3 == 0) ? 1.5 : 0.95)
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(Color.white.opacity(twinkle * 0.78))
            )
        }
    }

    private func drawOceanDrift(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.018, green: 0.095, blue: 0.175),
            Color(red: 0.035, green: 0.185, blue: 0.275),
            Color(red: 0.025, green: 0.110, blue: 0.205)
        ])
        let s = max(size.width, size.height)
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.5 + 0.18 * sin(t * 0.16)), y: size.height * 0.20),
            radius: s * 0.48,
            color: Color(red: 0.18, green: 0.70, blue: 0.80),
            opacity: 0.30
        )
        for wave in 0..<5 {
            var path = Path()
            let baseY = size.height * (0.44 + Double(wave) * 0.12)
            path.move(to: CGPoint(x: 0, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: baseY))
            let steps = 48
            for step in 0...steps {
                let x = size.width * Double(step) / Double(steps)
                let y = baseY + sin(Double(step) * 0.20 + t * (0.32 + Double(wave) * 0.07) + Double(wave) * 1.35) * 22.0
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            context.fill(
                path,
                with: .color(Color(red: 0.12, green: 0.56, blue: 0.68).opacity(0.08 + Double(wave) * 0.025))
            )
        }
    }

    private func drawWarmDusk(context: inout GraphicsContext, size: CGSize, t: Double) {
        drawBaseGradient(context: &context, size: size, colors: [
            Color(red: 0.11, green: 0.06, blue: 0.13),
            Color(red: 0.19, green: 0.095, blue: 0.13),
            Color(red: 0.09, green: 0.07, blue: 0.15)
        ])
        let s = max(size.width, size.height)
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.45 + 0.14 * sin(t * 0.13)), y: size.height * (0.74 + 0.06 * cos(t * 0.17))),
            radius: s * 0.54,
            color: Color(red: 0.94, green: 0.46, blue: 0.26),
            opacity: 0.28
        )
        drawGlowOrb(
            context: &context,
            center: CGPoint(x: size.width * (0.70 + 0.10 * cos(t * 0.15)), y: size.height * (0.32 + 0.08 * sin(t * 0.12))),
            radius: s * 0.44,
            color: Color(red: 0.82, green: 0.34, blue: 0.50),
            opacity: 0.24
        )
    }
}

/// Renders rich physical tactile textures for LookAway 2.5's Split-the-Screen band,
/// featuring directional depth lighting, realistic seam bevel shadows, and micro-detail craft.
struct SplitTextureSurfaceView: View {
    let texture: SplitTexturePreset

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(baseColor))

            // Subtle directional ambient key light across the split recess.
            context.fill(
                Path(rect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.08),
                        Color.clear,
                        Color.black.opacity(0.22)
                    ]),
                    center: CGPoint(x: size.width * 0.38, y: size.height * 0.32),
                    startRadius: 0,
                    endRadius: max(size.width, size.height) * 0.72
                )
            )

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

            // Deep physical recess shadows & specular edge lips where the desktop splits open.
            let shadowHeight = min(44.0, max(16.0, size.height * 0.22))
            context.fill(
                Path(CGRect(x: 0, y: 0, width: size.width, height: shadowHeight)),
                with: .linearGradient(
                    Gradient(colors: [Color.black.opacity(0.58), Color.black.opacity(0.22), .clear]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: shadowHeight)
                )
            )
            context.fill(
                Path(CGRect(x: 0, y: size.height - shadowHeight, width: size.width, height: shadowHeight)),
                with: .linearGradient(
                    Gradient(colors: [.clear, Color.black.opacity(0.20), Color.black.opacity(0.54)]),
                    startPoint: CGPoint(x: 0, y: size.height - shadowHeight),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            // Razor-thin specular inner seam highlights
            context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 1.0)), with: .color(.white.opacity(0.22)))
            context.fill(Path(CGRect(x: 0, y: size.height - 1.0, width: size.width, height: 1.0)), with: .color(.white.opacity(0.14)))
        }
    }

    private var baseColor: Color {
        switch texture {
        case .linen: return Color(red: 0.23, green: 0.22, blue: 0.20)
        case .leatherDark: return Color(red: 0.14, green: 0.105, blue: 0.09)
        case .leatherSaddle: return Color(red: 0.30, green: 0.17, blue: 0.10)
        case .leatherOlive: return Color(red: 0.16, green: 0.20, blue: 0.14)
        case .cuttingMatGreen: return Color(red: 0.075, green: 0.245, blue: 0.205)
        case .cuttingMatNavy: return Color(red: 0.085, green: 0.155, blue: 0.265)
        case .cuttingMatCharcoal: return Color(red: 0.14, green: 0.15, blue: 0.17)
        case .cuttingMatTerracotta: return Color(red: 0.34, green: 0.17, blue: 0.13)
        case .cuttingMatSand: return Color(red: 0.32, green: 0.28, blue: 0.22)
        case .brushedMetal: return Color(red: 0.21, green: 0.23, blue: 0.26)
        }
    }

    private func pseudoHash(_ x: Double, _ y: Double) -> Double {
        let s = sin(x * 12.9898 + y * 78.233) * 43758.5453
        return s - floor(s)
    }

    private func drawLinen(context: inout GraphicsContext, size: CGSize) {
        let step: CGFloat = 5
        var warpLight = Path()
        var warpDark = Path()
        var y: CGFloat = 0
        var row = 0
        while y < size.height {
            let line = row % 2 == 0 ? CGPoint(x: 0, y: y) : CGPoint(x: 2, y: y)
            if row % 2 == 0 {
                warpLight.move(to: line)
                warpLight.addLine(to: CGPoint(x: size.width, y: y))
            } else {
                warpDark.move(to: line)
                warpDark.addLine(to: CGPoint(x: size.width, y: y))
            }
            y += step
            row += 1
        }
        var weftLight = Path()
        var weftDark = Path()
        var x: CGFloat = 0
        var col = 0
        while x < size.width {
            if col % 2 == 0 {
                weftDark.move(to: CGPoint(x: x, y: 0))
                weftDark.addLine(to: CGPoint(x: x, y: size.height))
            } else {
                weftLight.move(to: CGPoint(x: x, y: 0))
                weftLight.addLine(to: CGPoint(x: x, y: size.height))
            }
            x += step
            col += 1
        }
        context.stroke(warpLight, with: .color(.white.opacity(0.065)), lineWidth: 1.1)
        context.stroke(warpDark, with: .color(.black.opacity(0.11)), lineWidth: 1.0)
        context.stroke(weftLight, with: .color(.white.opacity(0.04)), lineWidth: 0.9)
        context.stroke(weftDark, with: .color(.black.opacity(0.14)), lineWidth: 1.1)

        // Subtle organic slub mottling
        let patchStep: CGFloat = 24
        var py: CGFloat = 0
        while py < size.height {
            var px: CGFloat = 0
            while px < size.width {
                let h = pseudoHash(Double(px), Double(py))
                if h > 0.65 {
                    context.fill(
                        Path(CGRect(x: px, y: py, width: 14, height: 2)),
                        with: .color(.white.opacity(0.03 * (h - 0.5)))
                    )
                }
                px += patchStep
            }
            py += patchStep
        }
    }

    private func drawLeather(context: inout GraphicsContext, size: CGSize) {
        // Multi-scale pebbled full-grain texture with subtle light bevels
        let step: CGFloat = 12
        var row = 0
        var y: CGFloat = 0
        while y < size.height {
            let offset: CGFloat = (row % 2 == 0) ? 0 : step * 0.5
            var x: CGFloat = -offset
            while x < size.width {
                let frac = pseudoHash(Double(x), Double(y))
                let w: CGFloat = 4.2 + CGFloat(frac) * 2.8
                let h: CGFloat = 3.5 + CGFloat(1.0 - frac) * 2.2
                // Tiny top highlight on each pebble + shadow groove underneath
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y + 0.8, width: w, height: h)),
                    with: .color(.black.opacity(0.09 + (1.0 - frac) * 0.08))
                )
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)),
                    with: .color(frac > 0.45 ? .white.opacity(0.03 + frac * 0.035) : .black.opacity(0.04))
                )
                x += step
            }
            y += step * 0.82
            row += 1
        }

        // Authentic recessed saddle stitching along top & bottom seam borders
        if size.height > 40 {
            let insetY: CGFloat = 14
            let stitchShadow = StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [7, 7])
            let stitchThread = StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [7, 7])
            let threadColor: Color = texture == .leatherSaddle
                ? Color(red: 0.96, green: 0.82, blue: 0.62).opacity(0.45)
                : Color(red: 0.92, green: 0.88, blue: 0.82).opacity(0.32)

            for seamY in [insetY, size.height - insetY] {
                var groove = Path()
                groove.move(to: CGPoint(x: 0, y: seamY + 1.0))
                groove.addLine(to: CGPoint(x: size.width, y: seamY + 1.0))
                context.stroke(groove, with: .color(.black.opacity(0.42)), style: stitchShadow)

                var thread = Path()
                thread.move(to: CGPoint(x: 0, y: seamY))
                thread.addLine(to: CGPoint(x: size.width, y: seamY))
                context.stroke(thread, with: .color(threadColor), style: stitchThread)
            }
        }
    }

    private func drawCuttingMat(context: inout GraphicsContext, size: CGSize) {
        let minor: CGFloat = 20
        let major: CGFloat = 100
        var minorPath = Path()
        var majorPath = Path()
        var tickPath = Path()

        var x: CGFloat = 0
        while x <= size.width {
            if Int(x) % Int(major) == 0 {
                majorPath.move(to: CGPoint(x: x, y: 0))
                majorPath.addLine(to: CGPoint(x: x, y: size.height))
            } else {
                minorPath.move(to: CGPoint(x: x, y: 0))
                minorPath.addLine(to: CGPoint(x: x, y: size.height))
            }
            if Int(x) % Int(minor) == 0 && size.height > 60 {
                tickPath.move(to: CGPoint(x: x, y: 4))
                tickPath.addLine(to: CGPoint(x: x, y: 10))
                tickPath.move(to: CGPoint(x: x, y: size.height - 10))
                tickPath.addLine(to: CGPoint(x: x, y: size.height - 4))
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

        context.stroke(minorPath, with: .color(.white.opacity(0.075)), lineWidth: 0.7)
        context.stroke(majorPath, with: .color(.white.opacity(0.20)), lineWidth: 1.2)
        context.stroke(tickPath, with: .color(.white.opacity(0.32)), lineWidth: 1.0)

        // Precision center crosshair accents at major intersections
        if size.width > 120 && size.height > 120 {
            var cross = Path()
            let midX = (floor(size.width / (major * 2)) * major)
            let midY = size.height * 0.5
            cross.move(to: CGPoint(x: midX - 8, y: midY))
            cross.addLine(to: CGPoint(x: midX + 8, y: midY))
            cross.move(to: CGPoint(x: midX, y: midY - 8))
            cross.addLine(to: CGPoint(x: midX, y: midY + 8))
            context.stroke(cross, with: .color(.white.opacity(0.35)), lineWidth: 1.1)
        }
    }

    private func drawBrushedMetal(context: inout GraphicsContext, size: CGSize) {
        // Anisotropic specular metallic sheen sweep
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: [
                    .black.opacity(0.18),
                    .white.opacity(0.06),
                    .white.opacity(0.14),
                    .black.opacity(0.08),
                    .white.opacity(0.05),
                    .black.opacity(0.20)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height * 0.35)
            )
        )

        // Fine brushed aluminum grain striations
        var y: CGFloat = 0
        while y < size.height {
            let frac = pseudoHash(Double(y), 19.19)
            let line = Path(CGRect(x: 0, y: y, width: size.width, height: 1.0))
            context.fill(
                line,
                with: .color(frac > 0.5 ? .white.opacity(0.025 + frac * 0.045) : .black.opacity(0.05 + (1.0 - frac) * 0.03))
            )
            y += 1.9
        }
    }
}
