import CoreGraphics
import Foundation
import StandooCore
import SwiftUI

/// Renders all 6 calm animated break backgrounds using GPU-accelerated runtime-compiled
/// Metal FBM shaders (zero banding via TPDF dithering), falling back seamlessly to silky
/// SwiftUI Canvas rendering when Metal is unavailable.
/// Respects macOS Reduce Motion and in-app Pause Animations, rendering a static frame at t = 0 when reduced/paused.
struct AnimatedBackgroundView: View {
    let preset: AnimatedBackgroundPreset
    var isAnimating: Bool = true
    var isPaused: Binding<Bool>?
    var isPausedValue: Bool = false
    var showsPauseControl: Bool = false

    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    private let motionPolicy = MotionPolicy.shared
    private let a11y = AccessibilityMotionMonitor.shared

    private var effectivePaused: Bool {
        !isAnimating || (isPaused?.wrappedValue ?? isPausedValue)
    }

    private var shouldFreeze: Bool {
        motionPolicy.shouldReduceMotion(
            environmentReduceMotion: envReduceMotion,
            pauseAnimations: effectivePaused
        ) || a11y.isReduceMotionEnabled
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if shouldFreeze {
                    Canvas { context, size in
                        drawPreset(context: &context, size: size, t: 0)
                    }
                } else if MetalShaderLibrary.shared.isAvailable {
                    AtmosphericGradientMetalView(preset: preset, isAnimating: true)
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
                    .background {
                        Capsule().fill(Color.black.opacity(0.55))
                    }
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                    }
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
        drawBaseGradient(
            context: &context, size: size,
            colors: [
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
        drawBaseGradient(
            context: &context, size: size,
            colors: [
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
        drawBaseGradient(
            context: &context, size: size,
            colors: [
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
        drawBaseGradient(
            context: &context, size: size,
            colors: [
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
        drawBaseGradient(
            context: &context, size: size,
            colors: [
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
        drawBaseGradient(
            context: &context, size: size,
            colors: [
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

/// Bounded offscreen CGImage cache for tactile physical Split-the-Screen procedural textures,
/// combining origin/main's `SplitTextureCacheKey` bounded cache with LookAway's directional
/// lighting, recessed saddle stitching, cutting mat crosshairs, anisotropic brushed metal, and bevel seams.
final class SplitTextureCache: @unchecked Sendable {
    static let shared = SplitTextureCache()

    private let cache = SplitTextureAsyncCache<CGImage>(
        countLimit: 24,
        totalCostLimit: 64 * 1024 * 1024
    )

    private init() {}

    /// Non-rendering synchronous lookup safe to call from SwiftUI `body`.
    func cachedImage(for preset: SplitTexturePreset, size: CGSize, displayScale: CGFloat) -> CGImage? {
        guard
            let key = SplitTextureCacheKey(
                preset: preset,
                logicalWidth: Double(size.width),
                logicalHeight: Double(size.height),
                displayScale: Double(displayScale)
            )
        else {
            return nil
        }
        return cachedImage(for: key)
    }

    /// Non-rendering synchronous lookup for a precomputed `SplitTextureCacheKey`.
    func cachedImage(for key: SplitTextureCacheKey) -> CGImage? {
        cache.cachedValue(for: key)
    }

    /// Asynchronously renders and caches the texture off the main thread, deduplicating concurrent requests.
    func loadImage(for preset: SplitTexturePreset, size: CGSize, displayScale: CGFloat) async -> CGImage? {
        guard
            let key = SplitTextureCacheKey(
                preset: preset,
                logicalWidth: Double(size.width),
                logicalHeight: Double(size.height),
                displayScale: Double(displayScale)
            )
        else {
            return nil
        }
        return await loadImage(for: key)
    }

    /// Asynchronously renders and caches the texture for a precomputed `SplitTextureCacheKey` off `@MainActor`.
    func loadImage(for key: SplitTextureCacheKey) async -> CGImage? {
        await cache.loadValue(for: key) { cacheKey in
            await Task.detached(priority: .userInitiated) {
                self.renderTexture(key: cacheKey)
            }.value
        }
    }

    /// Concurrently prewarms the cache for every provided display band size and scale.
    func prewarm(preset: SplitTexturePreset, sizes: [CGSize], displayScales: [CGFloat]) async {
        let pairs = Array(zip(sizes, displayScales))
        guard !pairs.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for (size, scale) in pairs {
                group.addTask {
                    _ = await self.loadImage(for: preset, size: size, displayScale: scale)
                }
            }
        }
    }

    private func renderTexture(key: SplitTextureCacheKey) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: nil,
                width: key.pixelWidth,
                height: key.pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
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

        // Subtle directional ambient key light across the split recess.
        drawDirectionalKeyLight(ctx: ctx, size: size, colorSpace: colorSpace)

        switch key.preset {
        case .linen:
            drawLinen(ctx: ctx, size: size, colorSpace: colorSpace)
        case .leatherDark, .leatherSaddle, .leatherOlive:
            drawLeather(ctx: ctx, size: size, preset: key.preset, colorSpace: colorSpace)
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

    private func pseudoHash(_ x: Double, _ y: Double) -> Double {
        let s = sin(x * 12.9898 + y * 78.233) * 43_758.5453
        return s - floor(s)
    }

    private func drawDirectionalKeyLight(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        let colors =
            [
                CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.08])!,
                CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.0])!,
                CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.22])!
            ] as CFArray
        guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.5, 1.0]) else {
            return
        }
        let center = CGPoint(x: size.width * 0.38, y: size.height * 0.32)
        let radius = max(size.width, size.height) * 0.72
        ctx.saveGState()
        ctx.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: radius,
            options: [.drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    private func drawLinen(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        let step: CGFloat = 5
        ctx.saveGState()

        let warpLight = CGMutablePath()
        let warpDark = CGMutablePath()
        var y: CGFloat = 0
        var row = 0
        while y < size.height {
            let startX: CGFloat = row.isMultiple(of: 2) ? 0 : 2
            let target = row.isMultiple(of: 2) ? warpLight : warpDark
            target.move(to: CGPoint(x: startX, y: y))
            target.addLine(to: CGPoint(x: size.width, y: y))
            y += step
            row += 1
        }

        let weftLight = CGMutablePath()
        let weftDark = CGMutablePath()
        var x: CGFloat = 0
        var col = 0
        while x < size.width {
            let target = col.isMultiple(of: 2) ? weftDark : weftLight
            target.move(to: CGPoint(x: x, y: 0))
            target.addLine(to: CGPoint(x: x, y: size.height))
            x += step
            col += 1
        }

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.065])!)
        ctx.setLineWidth(1.1)
        ctx.addPath(warpLight)
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.11])!)
        ctx.setLineWidth(1.0)
        ctx.addPath(warpDark)
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.04])!)
        ctx.setLineWidth(0.9)
        ctx.addPath(weftLight)
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.14])!)
        ctx.setLineWidth(1.1)
        ctx.addPath(weftDark)
        ctx.strokePath()

        // Subtle organic slub mottling
        let patchStep: CGFloat = 24
        var py: CGFloat = 0
        while py < size.height {
            var px: CGFloat = 0
            while px < size.width {
                let h = pseudoHash(Double(px), Double(py))
                if h > 0.65 {
                    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, CGFloat(0.03 * (h - 0.5))])!)
                    ctx.fill(CGRect(x: px, y: py, width: 14, height: 2))
                }
                px += patchStep
            }
            py += patchStep
        }
        ctx.restoreGState()
    }

    private func drawLeather(ctx: CGContext, size: CGSize, preset: SplitTexturePreset, colorSpace: CGColorSpace) {
        ctx.saveGState()

        // Subtle warm/cool tonal mottling so the hide reads organically rather than flat.
        let mottleStep: CGFloat = 46
        var my: CGFloat = 0
        while my < size.height {
            var mx: CGFloat = 0
            while mx < size.width {
                let h = pseudoHash(Double(mx) * 0.71, Double(my) * 1.13)
                let radius: CGFloat = 28 + CGFloat(h) * 26
                if h > 0.52 {
                    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.95, 0.82, 0.68, CGFloat(0.018 + (h - 0.5) * 0.024)])!)
                } else {
                    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.06, 0.07, 0.10, CGFloat(0.020 + (0.5 - h) * 0.028)])!)
                }
                ctx.fillEllipse(in: CGRect(x: mx - radius * 0.5, y: my - radius * 0.5, width: radius, height: radius * 0.82))
                mx += mottleStep
            }
            my += mottleStep * 0.85
        }

        // Jittered fine organic micro-pebbles (1.5-3pt, low alpha) replacing uniform oval grid.
        let step: CGFloat = 6.0
        var row = 0
        var y: CGFloat = 0
        while y < size.height {
            let rowOffset: CGFloat = row.isMultiple(of: 2) ? 0 : step * 0.45
            var x: CGFloat = -rowOffset
            while x < size.width {
                let h1 = pseudoHash(Double(x), Double(y))
                let h2 = pseudoHash(Double(x) + 17.3, Double(y) + 9.7)
                let h3 = pseudoHash(Double(x) * 2.1, Double(y) * 1.7)
                let jx = x + CGFloat((h1 - 0.5) * 4.2)
                let jy = y + CGFloat((h2 - 0.5) * 4.2)
                let w: CGFloat = 1.5 + CGFloat(h3) * 1.5
                let h: CGFloat = 1.5 + CGFloat(1.0 - h3) * 1.3
                let alpha = CGFloat(0.025 + h1 * 0.030)

                if h2 > 0.48 {
                    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.94, 0.88, alpha])!)
                } else {
                    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.0, 0.0, 0.0, alpha * 1.15])!)
                }
                ctx.fillEllipse(in: CGRect(x: jx, y: jy, width: w, height: h))
                x += step
            }
            y += step * 0.92
            row += 1
        }

        // Tighter recessed saddle stitching along top & bottom seam borders.
        if size.height > 36 {
            let insetY: CGFloat = 10
            let threadComponents: [CGFloat] =
                preset == .leatherSaddle
                ? [0.96, 0.82, 0.62, 0.40]
                : [0.92, 0.88, 0.82, 0.28]

            ctx.setLineCap(.round)
            ctx.setLineDash(phase: 0, lengths: [4, 4])
            for seamY in [insetY, size.height - insetY] {
                ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.36])!)
                ctx.setLineWidth(1.6)
                ctx.move(to: CGPoint(x: 0, y: seamY + 0.8))
                ctx.addLine(to: CGPoint(x: size.width, y: seamY + 0.8))
                ctx.strokePath()

                ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: threadComponents)!)
                ctx.setLineWidth(1.1)
                ctx.move(to: CGPoint(x: 0, y: seamY))
                ctx.addLine(to: CGPoint(x: size.width, y: seamY))
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
    }

    private func drawCuttingMat(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        let minor: CGFloat = 20
        let major: CGFloat = 100

        ctx.saveGState()
        let minorPath = CGMutablePath()
        let majorPath = CGMutablePath()
        let tickPath = CGMutablePath()

        var x: CGFloat = 0
        while x <= size.width {
            let isMajor = Int(x).isMultiple(of: Int(major))
            let target = isMajor ? majorPath : minorPath
            target.move(to: CGPoint(x: x, y: 0))
            target.addLine(to: CGPoint(x: x, y: size.height))
            if Int(x).isMultiple(of: Int(minor)) && size.height > 60 {
                tickPath.move(to: CGPoint(x: x, y: 4))
                tickPath.addLine(to: CGPoint(x: x, y: 10))
                tickPath.move(to: CGPoint(x: x, y: size.height - 10))
                tickPath.addLine(to: CGPoint(x: x, y: size.height - 4))
            }
            x += minor
        }
        var y: CGFloat = 0
        while y <= size.height {
            let target = Int(y).isMultiple(of: Int(major)) ? majorPath : minorPath
            target.move(to: CGPoint(x: 0, y: y))
            target.addLine(to: CGPoint(x: size.width, y: y))
            y += minor
        }

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.05])!)
        ctx.setLineWidth(0.7)
        ctx.addPath(minorPath)
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.12])!)
        ctx.setLineWidth(1.1)
        ctx.addPath(majorPath)
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.22])!)
        ctx.setLineWidth(1.0)
        ctx.addPath(tickPath)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawBrushedMetal(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        ctx.saveGState()
        // Anisotropic specular metallic sheen sweep
        let sheenColors =
            [
                CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.18])!,
                CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.06])!,
                CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.14])!,
                CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.08])!,
                CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.05])!,
                CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.20])!
            ] as CFArray
        let locations: [CGFloat] = [0.0, 0.22, 0.38, 0.58, 0.78, 1.0]
        if let sheen = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: locations) {
            ctx.drawLinearGradient(
                sheen,
                start: .zero,
                end: CGPoint(x: size.width, y: size.height * 0.35),
                options: []
            )
        }

        // Fine brushed aluminum grain striations
        var y: CGFloat = 0
        while y < size.height {
            let frac = pseudoHash(Double(y), 19.19)
            if frac > 0.5 {
                ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, CGFloat(0.025 + frac * 0.045)])!)
            } else {
                ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 0, CGFloat(0.05 + (1.0 - frac) * 0.03)])!)
            }
            ctx.fill(CGRect(x: 0, y: y, width: size.width, height: 1.0))
            y += 1.9
        }
        ctx.restoreGState()
    }

    private func drawBevelShadows(ctx: CGContext, size: CGSize, colorSpace: CGColorSpace) {
        let shadowHeight = min(44.0, max(16.0, size.height * 0.22))
        guard shadowHeight > 0 else { return }

        let topDark = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.58])!
        let midDark = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.22])!
        let botDark = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.54])!
        let botMid = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.20])!
        let clear = CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.0])!

        if let topGradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [topDark, midDark, clear] as CFArray,
            locations: [0.0, 0.45, 1.0]
        ) {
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

        if let bottomGradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [clear, botMid, botDark] as CFArray,
            locations: [0.0, 0.55, 1.0]
        ) {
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

        // Razor-thin specular inner seam highlights
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.22])!)
        ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: 1.0))
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.14])!)
        ctx.fill(CGRect(x: 0, y: max(0, size.height - 1.0), width: size.width, height: 1.0))
    }
}

/// Renders pre-cached tactile procedural textures for LookAway 2.5's Split-the-Screen center band.
struct SplitTextureSurfaceView: View {
    let texture: SplitTexturePreset
    @Environment(\.displayScale) private var displayScale
    @State private var renderedImage: CGImage?
    @State private var renderedKey: SplitTextureCacheKey?

    static func baseColor(for texture: SplitTexturePreset) -> Color {
        let rgba = SplitTextureCache.baseRGBA(for: texture)
        return Color(red: rgba.r, green: rgba.g, blue: rgba.b)
    }

    var body: some View {
        GeometryReader { geo in
            let cacheKey = SplitTextureCacheKey(
                preset: texture,
                logicalWidth: Double(geo.size.width),
                logicalHeight: Double(geo.size.height),
                displayScale: Double(displayScale)
            )
            let cachedImage = cacheKey.flatMap { SplitTextureCache.shared.cachedImage(for: $0) }
            let displayImage = cachedImage ?? (renderedKey == cacheKey ? renderedImage : nil)

            Group {
                if let cgImage = displayImage {
                    Image(decorative: cgImage, scale: displayScale)
                        .resizable()
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    Self.baseColor(for: texture)
                }
            }
            .task(id: cacheKey) {
                guard let key = cacheKey else { return }
                if let hit = SplitTextureCache.shared.cachedImage(for: key) {
                    if renderedKey != key {
                        renderedImage = hit
                        renderedKey = key
                    }
                    return
                }
                let image = await SplitTextureCache.shared.loadImage(for: key)
                guard !Task.isCancelled, let image else { return }
                renderedImage = image
                renderedKey = key
            }
        }
    }
}
