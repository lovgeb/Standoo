import CoreGraphics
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

/// Bounded offscreen CGImage cache for static Split-the-Screen procedural textures.
final class SplitTextureCache {
    static let shared = SplitTextureCache()

    private final class CachedImageBox {
        let image: CGImage
        init(_ image: CGImage) {
            self.image = image
        }
    }

    private let cache: NSCache<NSString, CachedImageBox> = {
        let c = NSCache<NSString, CachedImageBox>()
        c.countLimit = 24
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private init() {}

    func image(for preset: SplitTexturePreset, size: CGSize, displayScale: CGFloat) -> CGImage? {
        guard let key = SplitTextureCacheKey(
            preset: preset,
            logicalWidth: Double(size.width),
            logicalHeight: Double(size.height),
            displayScale: Double(displayScale)
        ) else {
            return nil
        }

        let cacheKey = key.cacheIdentifier as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached.image
        }

        guard let rendered = renderTexture(key: key) else {
            return nil
        }
        cache.setObject(CachedImageBox(rendered), forKey: cacheKey, cost: key.estimatedByteCost)
        return rendered
    }

    private func renderTexture(key: SplitTextureCacheKey) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: key.pixelWidth,
            height: key.pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let scale = CGFloat(key.displayScale)
        let size = CGSize(width: CGFloat(key.logicalWidth), height: CGFloat(key.logicalHeight))

        // Flip coordinates so (0, 0) is top-left, matching SwiftUI Canvas geometry.
        ctx.translateBy(x: 0, y: CGFloat(key.pixelHeight))
        ctx.scaleBy(x: scale, y: -scale)

        let base = Self.baseRGBA(for: key.preset)
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [base.r, base.g, base.b, 1.0])!)
        ctx.fill(CGRect(origin: .zero, size: size))

        switch key.preset {
        case .linen:
            drawLinen(ctx: ctx, size: size, colorSpace: colorSpace)
        case .leatherDark, .leatherSaddle, .leatherOlive:
            drawLeather(ctx: ctx, size: size, colorSpace: colorSpace)
        case .cuttingMatGreen, .cuttingMatNavy, .cuttingMatCharcoal, .cuttingMatTerracotta, .cuttingMatSand:
            drawCuttingMat(ctx: ctx, size: size, colorSpace: colorSpace)
        case .brushedMetal:
            drawBrushedMetal(ctx: ctx, size: size, colorSpace: colorSpace)
        }

        drawBevelShadows(ctx: ctx, size: size, colorSpace: colorSpace)
        return ctx.makeImage()
    }

    struct RGBComponents {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
    }

    static func baseRGBA(for preset: SplitTexturePreset) -> RGBComponents {
        switch preset {
        case .linen: return RGBComponents(r: 0.24, g: 0.23, b: 0.21)
        case .leatherDark: return RGBComponents(r: 0.16, g: 0.12, b: 0.10)
        case .leatherSaddle: return RGBComponents(r: 0.30, g: 0.18, b: 0.11)
        case .leatherOlive: return RGBComponents(r: 0.17, g: 0.21, b: 0.15)
        case .cuttingMatGreen: return RGBComponents(r: 0.08, g: 0.25, b: 0.21)
        case .cuttingMatNavy: return RGBComponents(r: 0.09, g: 0.16, b: 0.27)
        case .cuttingMatCharcoal: return RGBComponents(r: 0.15, g: 0.16, b: 0.18)
        case .cuttingMatTerracotta: return RGBComponents(r: 0.35, g: 0.18, b: 0.14)
        case .cuttingMatSand: return RGBComponents(r: 0.33, g: 0.29, b: 0.23)
        case .brushedMetal: return RGBComponents(r: 0.22, g: 0.24, b: 0.27)
        }
    }

    private func drawLinen(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        let step: CGFloat = 6
        ctx.saveGState()
        ctx.setLineWidth(1.0)
        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.05])!)
        var y: CGFloat = 0
        while y < size.height {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y))
            y += step
        }
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.12])!)
        var x: CGFloat = 0
        while x < size.width {
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: size.height))
            x += step
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawLeather(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        ctx.saveGState()
        let step: CGFloat = 14
        var row = 0
        var y: CGFloat = 0
        while y < size.height {
            let offset: CGFloat = (row % 2 == 0) ? 0 : step * 0.5
            var x: CGFloat = -offset
            while x < size.width {
                let seed = sin(Double(x * 12.9898 + y * 78.233)) * 43_758.5453
                let frac = seed - floor(seed)
                let opacity = CGFloat(0.03 + frac * 0.05)
                if frac > 0.5 {
                    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, opacity])!)
                } else {
                    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, opacity * 1.4])!)
                }
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: 5, height: 4))
                x += step
            }
            y += step * 0.85
            row += 1
        }

        // Subtle stitch lines near top & bottom edge
        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.20])!)
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [8, 6])
        ctx.move(to: CGPoint(x: 0, y: 12))
        ctx.addLine(to: CGPoint(x: size.width, y: 12))
        ctx.move(to: CGPoint(x: 0, y: size.height - 12))
        ctx.addLine(to: CGPoint(x: size.width, y: size.height - 12))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawCuttingMat(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        let minor: CGFloat = 20
        let major: CGFloat = 100

        ctx.saveGState()
        let minorPath = CGMutablePath()
        let majorPath = CGMutablePath()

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

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.08])!)
        ctx.setLineWidth(0.75)
        ctx.addPath(minorPath)
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.20])!)
        ctx.setLineWidth(1.2)
        ctx.addPath(majorPath)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawBrushedMetal(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        ctx.saveGState()
        var y: CGFloat = 0
        while y < size.height {
            let seed = sin(Double(y * 19.19)) * 12_345.67
            let frac = seed - floor(seed)
            if frac > 0.5 {
                ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, CGFloat(0.03 + frac * 0.04)])!)
            } else {
                ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.05])!)
            }
            ctx.fill(CGRect(x: 0, y: y, width: size.width, height: 1.2))
            y += 2.2
        }
        ctx.restoreGState()
    }

    private func drawBevelShadows(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        let shadowHeight = min(CGFloat(28), size.height)
        guard shadowHeight > 0 else { return }

        let dark = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.45])!
        let clear = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.0])!

        if let topGradient = CGGradient(colorsSpace: colorSpace, colors: [dark, clear] as CFArray, locations: [0.0, 1.0]) {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: 0, width: size.width, height: shadowHeight))
            ctx.drawLinearGradient(
                topGradient,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: shadowHeight),
                options: []
            )
            ctx.restoreGState()
        }

        if let bottomGradient = CGGradient(colorsSpace: colorSpace, colors: [clear, dark] as CFArray, locations: [0.0, 1.0]) {
            let startY = max(0, size.height - shadowHeight)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: startY, width: size.width, height: shadowHeight))
            ctx.drawLinearGradient(
                bottomGradient,
                start: CGPoint(x: 0, y: startY),
                end: CGPoint(x: 0, y: size.height),
                options: []
            )
            ctx.restoreGState()
        }
    }
}

/// Renders pre-cached procedural textures for LookAway 2.5's Split-the-Screen center band.
struct SplitTextureSurfaceView: View {
    let texture: SplitTexturePreset
    @Environment(\.displayScale) private var displayScale

    static func baseColor(for texture: SplitTexturePreset) -> Color {
        let rgba = SplitTextureCache.baseRGBA(for: texture)
        return Color(red: rgba.r, green: rgba.g, blue: rgba.b)
    }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > 0, geo.size.height > 0,
               let cgImage = SplitTextureCache.shared.image(
                   for: texture,
                   size: geo.size,
                   displayScale: displayScale
               ) {
                Image(decorative: cgImage, scale: displayScale)
                    .resizable()
                    .frame(width: geo.size.width, height: geo.size.height)
            } else {
                Self.baseColor(for: texture)
            }
        }
    }
}
