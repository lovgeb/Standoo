import AppKit
import CoreGraphics
import QuartzCore
import StandooCore
import SwiftUI

// MARK: - Optical Glass Style & Dual-Era Capability Gate

enum OpticalGlassVariant: Sendable {
    case regular
    case clear
    case frostedChip
    case tinted(Color)
}

enum OpticalCapabilities {
    /// True when running macOS 26+ where native SwiftUI `.glassEffect` is publicly available.
    static var supportsNativeLiquidGlass: Bool {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                return true
            }
        #endif
        return false
    }

    /// Exact opaque face fallback colors when Reduce Transparency is enabled (REA doc 02).
    static func opaqueFaceColor(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            return Color(red: 0.16, green: 0.16, blue: 0.17)
        }
        return Color(red: 0.93, green: 0.93, blue: 0.94)
    }
}

// MARK: - Shared 7-Stop Diagonal Brand Gradient (0x10064b2f4)

enum LookAwayBrandGradient {
    static let stops: [Color] = [
        Color(red: 0.898, green: 0.420, blue: 0.871),  // #E56BDE orchid
        Color(red: 0.933, green: 0.494, blue: 0.208),  // #EE7E35 amber
        Color(red: 0.980, green: 0.678, blue: 0.341),  // warm gold
        Color(red: 0.190, green: 0.720, blue: 0.690),  // Standoo teal
        Color(red: 0.440, green: 0.890, blue: 0.780),  // Standoo mint
        Color(red: 0.340, green: 0.440, blue: 0.880),  // indigo
        Color(red: 0.894, green: 0.427, blue: 0.902)  // #E46DE6 violet
    ]

    static var diagonal: LinearGradient {
        LinearGradient(
            colors: stops,
            startPoint: .bottomLeading,
            endPoint: .topTrailing
        )
    }
}

// MARK: - Dual-Version Optical Glass Surface Modifier

/// Applies native macOS 26+ Liquid Glass (`.glassEffect`) when available,
/// and degrades cleanly on macOS 14-25 to LookAway's 4-layer optical glass stack:
/// 1) NSVisualEffectView (.behindWindow, .active)
/// 2) High-contrast edge stabilization tint
/// 3) 1pt crisp specular/inner rim border
/// 4) 7-stop diagonal atmospheric glow (blur 16, opacity 0.15, plusLighter) + unified shadow.
struct OpticalGlassModifier<S: InsettableShape>: ViewModifier {
    var variant: OpticalGlassVariant = .regular
    var shape: S
    var interactive: Bool = false
    var showsSpecularRim: Bool = true
    var showsDropShadow: Bool = true
    var showsAmbientGlow: Bool = true
    var material: NSVisualEffectView.Material = .hudWindow

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private let a11y = AccessibilityMotionMonitor.shared

    private var useSolidHighContrast: Bool {
        envReduceTransparency
            || a11y.isReduceTransparencyEnabled
            || colorSchemeContrast == .increased
            || a11y.isIncreaseContrastEnabled
    }

    private var isFrostedChip: Bool {
        if case .frostedChip = variant { return true }
        return false
    }

    func body(content: Content) -> some View {
        Group {
            if useSolidHighContrast {
                content
                    .background {
                        shape.fill(OpticalCapabilities.opaqueFaceColor(for: colorScheme))
                    }
                    .overlay {
                        specularRimOverlay
                    }
            } else if isFrostedChip {
                content
                    .background {
                        frostedChipBackground
                    }
                    .overlay {
                        specularRimOverlay
                    }
            } else {
                #if compiler(>=6.2)
                    if #available(macOS 26.0, *) {
                        applyNativeGlass(to: content)
                            .overlay {
                                specularRimOverlay
                            }
                    } else {
                        content
                            .background {
                                legacyFourLayerBackground
                            }
                            .overlay {
                                specularRimOverlay
                            }
                    }
                #else
                    content
                        .background {
                            legacyFourLayerBackground
                        }
                        .overlay {
                            specularRimOverlay
                        }
                #endif
            }
        }
        .shadow(
            color: showsDropShadow && !useSolidHighContrast
                ? .black.opacity(colorScheme == .dark ? (isFrostedChip ? 0.24 : 0.28) : 0.14)
                : .clear,
            radius: showsDropShadow && !useSolidHighContrast ? (isFrostedChip ? 10 : 16) : 0,
            x: 0,
            y: showsDropShadow && !useSolidHighContrast ? (isFrostedChip ? 4 : 8) : 0
        )
    }

    private var frostedChipBackground: some View {
        ZStack {
            if !useSolidHighContrast {
                shape.fill(.ultraThinMaterial)
            }
            shape.fill(
                DesignTokens.frostedChipBacking(
                    for: colorScheme,
                    highContrast: useSolidHighContrast
                )
            )
        }
        .clipShape(shape)
    }

    #if compiler(>=6.2)
        @available(macOS 26.0, *)
        @ViewBuilder
        private func applyNativeGlass(to content: Content) -> some View {
            switch variant {
            case .regular:
                content.glassEffect(.regular.interactive(interactive), in: shape)
            case .clear, .frostedChip:
                content.glassEffect(.clear.interactive(interactive), in: shape)
            case .tinted(let color):
                content.glassEffect(.regular.tint(color).interactive(interactive), in: shape)
            }
        }
    #endif

    private var legacyFourLayerBackground: some View {
        ZStack {
            // Layer 1: NSVisualEffectView behind-window blur
            VisualEffectBlur(material: material, blendingMode: .behindWindow, state: .active)

            // Layer 2: Contrast stabilization & optional tint
            Group {
                switch variant {
                case .regular:
                    if colorScheme == .dark {
                        Color.black.opacity(0.22)
                    } else {
                        Color.white.opacity(0.32)
                    }
                case .clear, .frostedChip:
                    if colorScheme == .dark {
                        Color.black.opacity(0.10)
                    } else {
                        Color.white.opacity(0.14)
                    }
                case .tinted(let tint):
                    tint.opacity(colorScheme == .dark ? 0.22 : 0.18)
                }
            }

            // Layer 4: 7-stop diagonal atmospheric glow (plusLighter)
            if showsAmbientGlow {
                LookAwayBrandGradient.diagonal
                    .blur(radius: 16)
                    .opacity(colorScheme == .dark ? 0.15 : 0.08)
                    .blendMode(.plusLighter)
            }
        }
        .clipShape(shape)
    }

    @ViewBuilder
    private var specularRimOverlay: some View {
        if showsSpecularRim {
            ZStack {
                if useSolidHighContrast {
                    shape.strokeBorder(DesignTokens.controlTrack, lineWidth: 1.2)
                } else if isFrostedChip {
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.18), Color.white.opacity(0.06)]
                                    : [Color.white.opacity(0.55), Color.black.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.75
                        )
                } else {
                    // Inner top highlight rim mimicking optical refraction
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.32), Color.white.opacity(0.06), Color.white.opacity(0.14)]
                                    : [Color.white.opacity(0.75), Color.black.opacity(0.10), Color.white.opacity(0.35)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                }
            }
            .allowsHitTesting(false)
        }
    }
}

extension View {
    func opticalGlass(
        _ variant: OpticalGlassVariant = .regular,
        cornerRadius: CGFloat = 16,
        interactive: Bool = false,
        showsSpecularRim: Bool = true,
        showsDropShadow: Bool = true,
        showsAmbientGlow: Bool = true,
        material: NSVisualEffectView.Material = .hudWindow
    ) -> some View {
        modifier(
            OpticalGlassModifier(
                variant: variant,
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                interactive: interactive,
                showsSpecularRim: showsSpecularRim,
                showsDropShadow: showsDropShadow,
                showsAmbientGlow: showsAmbientGlow,
                material: material
            )
        )
    }

    func opticalGlassCapsule(
        _ variant: OpticalGlassVariant = .regular,
        interactive: Bool = false,
        showsSpecularRim: Bool = true,
        showsDropShadow: Bool = true,
        showsAmbientGlow: Bool = true,
        material: NSVisualEffectView.Material = .hudWindow
    ) -> some View {
        modifier(
            OpticalGlassModifier(
                variant: variant,
                shape: Capsule(style: .continuous),
                interactive: interactive,
                showsSpecularRim: showsSpecularRim,
                showsDropShadow: showsDropShadow,
                showsAmbientGlow: showsAmbientGlow,
                material: material
            )
        )
    }

    func frostedCaptionChip(showsDropShadow: Bool = true) -> some View {
        opticalGlassCapsule(
            .frostedChip,
            interactive: false,
            showsSpecularRim: true,
            showsDropShadow: showsDropShadow,
            showsAmbientGlow: false,
            material: .popover
        )
    }
}

// MARK: - GlassOrbLight (LookAway #E46DE6 -> #EE7E35 dual ambient glow)

struct GlassOrbLightView: View {
    var topColor: Color = Color(red: 0.894, green: 0.427, blue: 0.902)  // #E46DE6
    var bottomColor: Color = Color(red: 0.933, green: 0.494, blue: 0.208)  // #EE7E35
    var isConverged: Bool = false
    var intensity: Double = 1.0

    var body: some View {
        let offsetY: CGFloat = isConverged ? 1.2 : 6.0
        let opacity: Double = (isConverged ? 0.70 : 0.80) * intensity
        ZStack {
            Capsule(style: .continuous)
                .fill(topColor)
                .offset(y: -offsetY)
            Capsule(style: .continuous)
                .fill(bottomColor)
                .offset(y: offsetY)
        }
        .blur(radius: 14)
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - GlassOrbView (2.4s organic breathing micro-oscillation, luminous rim, press/hover response)

struct GlassOrbView<Content: View>: View {
    var size: CGSize
    var cornerRadius: CGFloat?
    var wobbles: Bool = true
    var isExpanded: Bool = true
    var isInteractive: Bool = true
    var topGlowColor: Color = Color(red: 0.894, green: 0.427, blue: 0.902)  // #E46DE6
    var bottomGlowColor: Color = Color(red: 0.933, green: 0.494, blue: 0.208)  // #EE7E35
    var showAmbientLight: Bool = true
    var rippleTrigger: Int = 0
    var companionProgress: CGFloat = 0.0
    var onTap: (() -> Void)?
    var accessibilityLabelText: String?
    var accessibilityHintText: String?
    @ViewBuilder var content: () -> Content

    @State private var isHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared

    init(
        size: CGSize = CGSize(width: 120, height: 60),
        cornerRadius: CGFloat? = nil,
        wobbles: Bool = true,
        isExpanded: Bool = true,
        isInteractive: Bool = true,
        topGlowColor: Color = Color(red: 0.894, green: 0.427, blue: 0.902),
        bottomGlowColor: Color = Color(red: 0.933, green: 0.494, blue: 0.208),
        showAmbientLight: Bool = true,
        rippleTrigger: Int = 0,
        companionProgress: CGFloat = 0.0,
        onTap: (() -> Void)? = nil,
        accessibilityLabel: String? = nil,
        accessibilityHint: String? = nil,
        @ViewBuilder content: @escaping () -> Content = { EmptyView() }
    ) {
        self.size = size
        self.cornerRadius = cornerRadius
        self.wobbles = wobbles
        self.isExpanded = isExpanded
        self.isInteractive = isInteractive
        self.topGlowColor = topGlowColor
        self.bottomGlowColor = bottomGlowColor
        self.showAmbientLight = showAmbientLight
        self.rippleTrigger = rippleTrigger
        self.companionProgress = companionProgress
        self.onTap = onTap
        self.accessibilityLabelText = accessibilityLabel
        self.accessibilityHintText = accessibilityHint
        self.content = content
    }

    var body: some View {
        let reducedMotion = motionPolicy.shouldReduceMotion
        let shouldWobble = wobbles && !reducedMotion
        let baseMin = min(size.width, size.height)
        let baseRadius = cornerRadius ?? (baseMin * 0.5)

        if shouldWobble {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
                orbBody(
                    wobbleDelta: sampleWobble(at: timeline.date.timeIntervalSinceReferenceDate),
                    shouldWobble: true,
                    reducedMotion: reducedMotion,
                    baseRadius: baseRadius
                )
            }
        } else {
            orbBody(
                wobbleDelta: .zero,
                shouldWobble: false,
                reducedMotion: reducedMotion,
                baseRadius: baseRadius
            )
        }
    }

    @ViewBuilder
    private func orbBody(
        wobbleDelta: CGSize,
        shouldWobble: Bool,
        reducedMotion: Bool,
        baseRadius: CGFloat
    ) -> some View {
        let effectiveW = max(12, size.width + wobbleDelta.width)
        let effectiveH = max(12, size.height + wobbleDelta.height)
        let axisDelta = axisCornerDelta(baseSize: size, wobble: wobbleDelta)
        let effectiveRadius = max(4, baseRadius - (shouldWobble ? MotionTokens.wobbleCornerInsetBaseline : 0) + axisDelta * 0.5)
        let shape = RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous)
        let hoverScale: CGFloat = (!reducedMotion && isHovered) ? 1.03 : 1.0

        let orbVisual = ZStack {
            if rippleTrigger > 0 && !reducedMotion {
                ChromaticRippleView(
                    trigger: rippleTrigger,
                    cornerRadius: effectiveRadius
                )
                .frame(width: effectiveW + 96, height: effectiveH + 96)
            }

            if showAmbientLight && !a11y.isReduceTransparencyEnabled {
                GlassOrbLightView(
                    topColor: topGlowColor,
                    bottomColor: bottomGlowColor,
                    isConverged: !isExpanded
                )
                .frame(width: effectiveW * 0.92, height: effectiveH * 0.84)
            }

            // Companion morphing aperture orb (if companionProgress > 0)
            if companionProgress > 0.001 {
                let s = (0.45 * companionProgress + 0.55) * effectiveH
                let tx = (effectiveW * 0.5) + companionProgress * (effectiveH * 0.5 + 16.0)
                Circle()
                    .fill(Color.clear)
                    .frame(width: s, height: s)
                    .opticalGlassCapsule(.clear, showsSpecularRim: true, showsDropShadow: true)
                    .offset(x: tx - effectiveW * 0.5 + s * 0.5)
            }

            content()
                .frame(width: effectiveW, height: effectiveH)
                .modifier(
                    OpticalGlassModifier(
                        variant: .regular,
                        shape: shape,
                        interactive: isInteractive,
                        showsSpecularRim: false,
                        showsDropShadow: false,
                        showsAmbientGlow: true
                    )
                )
                // Luminous LookAway capsule inner rim & specular highlight (radius 2.0, y: 1.0)
                .overlay {
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.42), Color.white.opacity(0.08), Color.white.opacity(0.22)]
                                    : [Color.white.opacity(0.85), Color.black.opacity(0.10), Color.white.opacity(0.40)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                        .allowsHitTesting(false)
                }
                // Dual directional rim caustic sheen
                .overlay {
                    shape
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.14 : 0.30),
                                    .clear,
                                    Color.white.opacity(colorScheme == .dark ? 0.05 : 0.10)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .allowsHitTesting(false)
                }
                // LookAway unified capsule drop shadow (radius 8, y: 2)
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.40 : 0.15),
                    radius: 8,
                    x: 0,
                    y: 2
                )
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(hoverScale)
        .animation(
            reducedMotion ? nil : MotionTokens.customCompactHover,
            value: isHovered
        )
        .onHover { hovering in
            guard isInteractive else { return }
            isHovered = hovering
        }

        if isInteractive, let tapAction = onTap {
            Button(action: tapAction) {
                orbVisual
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: shape))
            .accessibilityLabel(accessibilityLabelText ?? "Reminder action")
            .accessibilityHint(accessibilityHintText ?? "Activate to complete or toggle reminder.")
        } else {
            orbVisual
        }
    }

    private func sampleWobble(at time: TimeInterval) -> CGSize {
        let cycle = MotionTokens.wobbleDuration
        let phase = (time.truncatingRemainder(dividingBy: cycle) + cycle).truncatingRemainder(dividingBy: cycle) / cycle
        let keys = MotionTokens.wobbleKeyTimes
        let offsets = MotionTokens.wobbleNormalizedOffsets

        var seg = 0
        for i in 0..<(keys.count - 1) {
            if phase >= keys[i] && phase <= keys[i + 1] {
                seg = i
                break
            }
        }
        let span = max(0.0001, keys[seg + 1] - keys[seg])
        let localT = max(0.0, min(1.0, (phase - keys[seg]) / span))
        // CAMediaTimingFunctionEaseInEaseOut smooth interpolation
        let eased = localT * localT * (3.0 - 2.0 * localT)

        let a = offsets[seg]
        let b = offsets[seg + 1]
        let amp = MotionTokens.wobbleAmplitude
        return CGSize(
            width: (a.width + (b.width - a.width) * eased) * amp,
            height: (a.height + (b.height - a.height) * eased) * amp
        )
    }

    private func axisCornerDelta(baseSize: CGSize, wobble: CGSize) -> CGFloat {
        if abs(baseSize.width - baseSize.height) < 0.5 {
            return min(wobble.width, wobble.height)
        }
        return baseSize.width > baseSize.height ? wobble.width : wobble.height
    }
}

// MARK: - GlassRippleView (1.4s Display P3 RGB dispersion wrapper)

struct GlassRippleView: View {
    var trigger: Int
    var cornerRadius: CGFloat = 30
    var delay: Double = MotionTokens.rippleTriggerDelay
    var duration: Double = MotionTokens.rippleDuration
    var intensity: Double = 1.0

    var body: some View {
        ChromaticRippleView(
            trigger: trigger,
            cornerRadius: cornerRadius,
            delay: delay,
            duration: duration,
            intensity: intensity
        )
    }
}

// MARK: - MomentBackdropView (L6 smooth-max radial darkening cutout supporting multi-orb morphing)

struct MomentLight: Identifiable, Sendable, Equatable {
    var id: String
    /// Normalized position in view coordinates (0...1, origin top-left).
    var position: CGPoint
    /// Normalized falloff radius relative to screen height/width (typically 0.25...0.6).
    var radius: CGFloat
    /// Weight 0...1.
    var weight: CGFloat

    init(
        id: String,
        position: CGPoint,
        radius: CGFloat = 0.42,
        weight: CGFloat = 1.0
    ) {
        self.id = id
        self.position = position
        self.radius = radius
        self.weight = weight
    }
}

/// Renders LookAway's exact L6 smooth-maximum inverse dimming mask:
/// S(x,y) = sum_k [max(0, w_k * (1 - d_k))]^6
/// alpha(x,y) = (1 - min(S, 1)^(1/6)) * maxOpacity
/// Computed on a 1/12 downsampled grid for crisp, featherweight 60fps rendering.
struct MomentBackdropView: View {
    private static let maskCache = MomentBackdropMaskCache<CGImage>(capacity: 16)

    var lights: [MomentLight]
    var maxOpacity: Double = 0.75
    var isVisible: Bool = true
    var ambientDimOpacity: Double = 0.20

    private let motionPolicy = MotionPolicy.shared
    @State private var shownAmbient: Bool = false
    @State private var renderedMask: CGImage?
    @State private var renderedMaskKey: MomentBackdropMaskKey?

    var body: some View {
        GeometryReader { geo in
            let maskKey = makeMaskKey(for: geo.size)
            let cachedImage = maskKey.flatMap { Self.maskCache.value(forKey: $0) }
            let displayImage = cachedImage ?? renderedMask

            ZStack {
                Color.black.opacity(shownAmbient ? ambientDimOpacity : 0.0)

                if isVisible, !lights.isEmpty, let cgImage = displayImage {
                    Image(decorative: cgImage, scale: 1.0)
                        .resizable(resizingMode: .stretch)
                        .interpolation(.high)
                        .transition(.opacity)
                }
            }
            .animation(
                motionPolicy.shouldReduceMotion ? .easeInOut(duration: 0.25) : MotionTokens.momentBackdropFade,
                value: isVisible
            )
            .task(id: maskKey) {
                guard let key = maskKey else { return }
                if let hit = Self.maskCache.value(forKey: key) {
                    if renderedMaskKey != key {
                        renderedMask = hit
                        renderedMaskKey = key
                    }
                    return
                }
                let targetSize = geo.size
                let targetLights = lights
                let targetMaxOpacity = maxOpacity
                let image = await Task.detached(priority: .userInitiated) {
                    Self.renderL6Mask(
                        size: targetSize,
                        lights: targetLights,
                        maxOpacity: targetMaxOpacity
                    )
                }.value
                guard !Task.isCancelled, let image else { return }
                Self.maskCache.insert(image, forKey: key)
                renderedMask = image
                renderedMaskKey = key
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: isVisible) {
            if isVisible {
                try? await Task.sleep(nanoseconds: UInt64(MotionTokens.backdropMountDelay * 1_000_000_000))
                try? await Task.sleep(nanoseconds: UInt64(MotionTokens.backdropStaggerDelay * 1_000_000_000))
                withAnimation(motionPolicy.shouldReduceMotion ? .easeInOut(duration: 0.25) : MotionTokens.momentBackdropFade) {
                    shownAmbient = true
                }
            } else {
                withAnimation(motionPolicy.shouldReduceMotion ? .easeInOut(duration: 0.2) : MotionTokens.momentBackdropFade) {
                    shownAmbient = false
                }
            }
        }
    }

    private func makeMaskKey(for size: CGSize) -> MomentBackdropMaskKey? {
        guard isVisible, !lights.isEmpty else { return nil }
        let quantizedLights = lights.map { light in
            QuantizedMomentLight(
                x: Double(light.position.x),
                y: Double(light.position.y),
                radius: Double(light.radius),
                weight: Double(light.weight)
            )
        }
        return MomentBackdropMaskKey(
            width: Double(size.width),
            height: Double(size.height),
            maxOpacity: maxOpacity,
            lights: quantizedLights
        )
    }

    static func renderL6Mask(
        size: CGSize,
        lights: [MomentLight],
        maxOpacity: Double
    ) -> CGImage? {
        let imgW = max(2, Int(floor(size.width / 12.0)))
        let imgH = max(2, Int(floor(size.height / 12.0)))
        let byteCount = imgW * imgH * 4
        var pixels = [UInt8](repeating: 0, count: byteCount)

        let aspect = max(0.01, size.width / max(1.0, size.height))
        let clampedMax = max(0.0, min(1.0, maxOpacity))

        for y in 0..<imgH {
            let ny = (Double(y) + 0.5) / Double(imgH)
            for x in 0..<imgW {
                let nx = (Double(x) + 0.5) / Double(imgW)
                var sum = 0.0
                for light in lights {
                    let r = max(0.01, Double(light.radius))
                    let dx = (nx - Double(light.position.x)) * aspect
                    let dy = ny - Double(light.position.y)
                    let d = hypot(dx, dy) / r
                    let t = max(0.0, Double(light.weight) * (1.0 - d))
                    if t > 0 {
                        let t2 = t * t
                        let t6 = t2 * t2 * t2
                        sum += t6
                    }
                }
                let root = pow(min(sum, 1.0), 1.0 / 6.0)
                let alpha = UInt8(max(0, min(255, Int((1.0 - root) * clampedMax * 255.0 + 0.5))))
                let idx = (y * imgW + x) * 4
                pixels[idx] = 0
                pixels[idx + 1] = 0
                pixels[idx + 2] = 0
                pixels[idx + 3] = alpha
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else {
            return nil
        }
        return CGImage(
            width: imgW,
            height: imgH,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: imgW * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    /// Generates up to 4 anchor lights for wide capsules or 2 endcap lights for vertical capsules (0x1004e86e4).
    static func lightsForCapsule(
        rect: CGRect,
        in bounds: CGSize,
        idPrefix: String,
        isHeld: Bool = false
    ) -> [MomentLight] {
        guard bounds.width > 1, bounds.height > 1 else { return [] }
        let cx = rect.midX / bounds.width
        let cy = rect.midY / bounds.height
        let baseRadius = max(0.24, min(0.55, (max(rect.width, rect.height) * 2.2) / max(1.0, bounds.height)))

        if rect.height > rect.width * 1.15 {
            // Vertical capsule: 2 endcap lights
            let halfOffset = (rect.height - rect.width) * 0.5 / bounds.height
            return [
                MomentLight(id: "\(idPrefix)-top", position: CGPoint(x: cx, y: cy - halfOffset), radius: baseRadius),
                MomentLight(id: "\(idPrefix)-bot", position: CGPoint(x: cx, y: cy + halfOffset), radius: baseRadius)
            ]
        }

        var result = [MomentLight(id: "\(idPrefix)-c", position: CGPoint(x: cx, y: cy), radius: baseRadius)]
        if isHeld {
            let yHeld = max(0, (rect.midY - 72.0) / bounds.height)
            result.append(MomentLight(id: "\(idPrefix)-h", position: CGPoint(x: cx, y: yHeld), radius: baseRadius * 0.9, weight: 0.7))
        }
        let excess = (rect.width - 120.0) * 0.5
        if excess > 30.0 {
            let dx = excess / bounds.width
            result.append(MomentLight(id: "\(idPrefix)-l", position: CGPoint(x: cx - dx, y: cy), radius: baseRadius * 0.85, weight: 0.85))
            result.append(MomentLight(id: "\(idPrefix)-r", position: CGPoint(x: cx + dx, y: cy), radius: baseRadius * 0.85, weight: 0.85))
        }
        return result
    }
}

// MARK: - ScreenEdgeGlowView (LookAway 20pt stroke, 22pt blur, 7-stop diagonal brand glow)

struct ScreenEdgeGlowView: View {
    var cornerRadius: CGFloat = 12
    var lineWidth: CGFloat = 20
    var blurRadius: CGFloat = 22
    var glowOpacity: Double = 0.88
    var isActive: Bool = true
    private let motionPolicy = MotionPolicy.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape
                .strokeBorder(LookAwayBrandGradient.diagonal, lineWidth: lineWidth)
                .blur(radius: blurRadius)
                .opacity(isActive ? glowOpacity : 0.0)
            shape
                .strokeBorder(LookAwayBrandGradient.diagonal, lineWidth: max(2, lineWidth * 0.14))
                .opacity(isActive ? min(1.0, glowOpacity * 0.9) : 0.0)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(
            motionPolicy.shouldReduceMotion
                ? .easeInOut(duration: 0.2)
                : .easeInOut(duration: MotionTokens.screenEdgeGlowFadeDuration),
            value: isActive
        )
    }
}

// MARK: - FlowWrapLayout (macOS 14 multi-line word wrapping layout)

struct FlowWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 4
    var verticalSpacing: CGFloat = 2
    var alignment: HorizontalAlignment = .center
    var lineLimit: Int?

    private struct Row {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        guard !rows.isEmpty else { return .zero }

        let totalHeight =
            rows.reduce(CGFloat(0)) { $0 + $1.height }
            + CGFloat(max(0, rows.count - 1)) * verticalSpacing
        let maxRowWidth = rows.map(\.width).max() ?? 0
        let resolvedWidth = maxWidth.isFinite ? min(maxWidth, maxRowWidth) : maxRowWidth
        return CGSize(width: resolvedWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var placedIndices = Set<Int>()
        var y = bounds.minY

        for row in rows {
            let startX: CGFloat
            switch alignment {
            case .leading:
                startX = bounds.minX
            case .trailing:
                startX = bounds.maxX - row.width
            default:
                startX = bounds.minX + max(0, (bounds.width - row.width) * 0.5)
            }

            var x = startX
            for (index, size) in zip(row.indices, row.sizes) {
                let itemY = y + (row.height - size.height) * 0.5
                subviews[index].place(
                    at: CGPoint(x: x, y: itemY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: size.width, height: size.height)
                )
                placedIndices.insert(index)
                x += size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }

        // Hide any subviews beyond `lineLimit` by placing them at zero size.
        for index in subviews.indices where !placedIndices.contains(index) {
            subviews[index].place(
                at: CGPoint(x: bounds.minX, y: bounds.maxY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: 0, height: 0)
            )
        }
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()

        for (index, subview) in subviews.enumerated() {
            let rawSize = subview.sizeThatFits(.unspecified)
            let itemWidth = maxWidth.isFinite ? min(rawSize.width, maxWidth) : rawSize.width
            let itemSize = CGSize(width: itemWidth, height: rawSize.height)
            let candidateWidth =
                current.indices.isEmpty
                ? itemSize.width
                : current.width + horizontalSpacing + itemSize.width

            if !current.indices.isEmpty && candidateWidth > maxWidth {
                rows.append(current)
                if let limit = lineLimit, rows.count >= limit {
                    return rows
                }
                current = Row(indices: [index], sizes: [itemSize], width: itemSize.width, height: itemSize.height)
            } else {
                current.indices.append(index)
                current.sizes.append(itemSize)
                current.width = candidateWidth
                current.height = max(current.height, itemSize.height)
            }
        }

        if !current.indices.isEmpty {
            if let limit = lineLimit, rows.count >= limit {
                return rows
            }
            rows.append(current)
        }
        return rows
    }
}

// MARK: - StaggerTextEffect (LookAway spring(0.4, 0.74), 0.02s stagger, blur 10pt, 3D tilt 20deg)

struct StaggerTextEffect: View {
    let text: String
    var font: Font = .system(size: 15, weight: .semibold, design: .rounded)
    var color: Color = .primary
    var isShown: Bool = true
    var staggerStep: Double = 0.02
    var alignment: HorizontalAlignment = .center
    var lineLimit: Int?
    private let motionPolicy = MotionPolicy.shared

    var body: some View {
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        FlowWrapLayout(
            horizontalSpacing: 4,
            verticalSpacing: 2,
            alignment: alignment,
            lineLimit: lineLimit
        ) {
            ForEach(Array(words.enumerated()), id: \.offset) { idx, word in
                StaggerWordView(
                    word: word,
                    font: font,
                    color: color,
                    isShown: isShown,
                    delay: motionPolicy.shouldReduceMotion ? 0 : Double(idx) * staggerStep,
                    reduceMotion: motionPolicy.shouldReduceMotion
                )
            }
        }
        .clipped()
    }
}

private struct StaggerWordView: View {
    let word: String
    let font: Font
    let color: Color
    let isShown: Bool
    let delay: Double
    let reduceMotion: Bool

    var body: some View {
        Text(word)
            .font(font)
            .foregroundStyle(color)
            .opacity(isShown ? 1.0 : 0.0)
            .blur(radius: (reduceMotion || isShown) ? 0.0 : 10.0)
            .offset(y: (reduceMotion || isShown) ? 0.0 : 6.0)
            .rotation3DEffect(
                .degrees((reduceMotion || isShown) ? 0.0 : 20.0),
                axis: (x: 1.0, y: 0.0, z: 0.0),
                perspective: 0.6
            )
            .animation(
                reduceMotion
                    ? .easeInOut(duration: 0.2)
                    : MotionTokens.staggerText.delay(delay),
                value: isShown
            )
    }
}

// MARK: - PreviewAnimationModifier (LookAway hover-gated preview animation)

private struct PreviewAnimationActiveKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var previewAnimationActive: Bool {
        get { self[PreviewAnimationActiveKey.self] }
        set { self[PreviewAnimationActiveKey.self] = newValue }
    }
}

struct PreviewAnimationModifier: ViewModifier {
    var forPreview: Bool
    var forcePlay: Bool = false
    @State private var isHovering: Bool = false

    private var isActive: Bool {
        (forPreview && !forcePlay) ? isHovering : true
    }

    func body(content: Content) -> some View {
        content
            .environment(\.previewAnimationActive, isActive)
            .onHover { hovering in
                isHovering = hovering
            }
    }
}

extension View {
    func previewAnimationGate(forPreview: Bool, forcePlay: Bool = false) -> some View {
        modifier(PreviewAnimationModifier(forPreview: forPreview, forcePlay: forcePlay))
    }
}

// MARK: - Motion-Aware Modifiers (EntranceEffect & SelectableTile)

struct EntranceEffectModifier: ViewModifier {
    var shown: Bool
    var offsetY: CGFloat = 12
    var initialScale: CGFloat = 0.94
    var initialBlur: CGFloat = 6
    var delay: Double = 0
    private let motionPolicy = MotionPolicy.shared

    func body(content: Content) -> some View {
        let rm = motionPolicy.shouldReduceMotion
        content
            .opacity(shown ? 1.0 : 0.0)
            .scaleEffect((rm || shown) ? 1.0 : initialScale)
            .offset(y: (rm || shown) ? 0.0 : offsetY)
            .blur(radius: (rm || shown) ? 0.0 : initialBlur)
            .animation(
                rm
                    ? .easeInOut(duration: 0.2)
                    : MotionTokens.customLightBounce.delay(delay),
                value: shown
            )
    }
}

extension View {
    func entranceEffect(
        shown: Bool,
        offsetY: CGFloat = 12,
        initialScale: CGFloat = 0.94,
        initialBlur: CGFloat = 6,
        delay: Double = 0
    ) -> some View {
        modifier(
            EntranceEffectModifier(
                shown: shown,
                offsetY: offsetY,
                initialScale: initialScale,
                initialBlur: initialBlur,
                delay: delay
            )
        )
    }
}

/// LookAway `SelectableTileModifier` continuous rounded selection frame.
struct SelectableTileModifier: ViewModifier {
    var isSelected: Bool
    var cornerRadius: CGFloat = 12
    var accentColor: Color = Color(red: 0.19, green: 0.72, blue: 0.69)
    @Environment(\.colorScheme) private var colorScheme
    private let motionPolicy = MotionPolicy.shared

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let selectedStroke = LinearGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? 0.28 : 0.45),
                accentColor.opacity(colorScheme == .dark ? 0.72 : 0.65)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let unselectedStroke = LinearGradient(
            colors: [DesignTokens.controlTrack, DesignTokens.controlTrack],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        content
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    isSelected ? selectedStroke : unselectedStroke,
                    lineWidth: isSelected ? 1.5 : 1.0
                )
            }
            .shadow(
                color: isSelected ? accentColor.opacity(0.18) : .clear,
                radius: 6,
                x: 0,
                y: 2
            )
            .animation(
                motionPolicy.shouldReduceMotion ? .easeInOut(duration: 0.2) : MotionTokens.settingsGridAndStep,
                value: isSelected
            )
    }
}

extension View {
    func selectableTile(
        isSelected: Bool,
        cornerRadius: CGFloat = 12,
        accentColor: Color = DesignTokens.accentTeal
    ) -> some View {
        modifier(SelectableTileModifier(isSelected: isSelected, cornerRadius: cornerRadius, accentColor: accentColor))
    }
}

// MARK: - Ambient Sparks Particle View (LookAway SparksBehindEffect)

struct SparksBehindEffectView: View {
    var isHovered: Bool = false
    private let motionPolicy = MotionPolicy.shared

    var body: some View {
        if motionPolicy.shouldReduceMotion {
            EmptyView()
        } else {
            SparksEmitterRepresentable(isHovered: isHovered)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct SparksEmitterRepresentable: NSViewRepresentable {
    let isHovered: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let emitter = CAEmitterLayer()
        emitter.emitterShape = .circle
        emitter.emitterSize = CGSize(width: 100, height: 100)
        emitter.renderMode = .additive
        emitter.birthRate = isHovered ? 5.0 : 1.0

        let particleImage = Self.makeParticleCGImage(size: 10)
        let colors: [NSColor] = [
            NSColor(red: 0.898, green: 0.420, blue: 0.871, alpha: 0.85),
            NSColor(red: 0.933, green: 0.494, blue: 0.208, alpha: 0.85),
            NSColor(red: 0.190, green: 0.720, blue: 0.690, alpha: 0.85),
            NSColor(red: 0.678, green: 0.522, blue: 0.216, alpha: 0.80)
        ]

        emitter.emitterCells = colors.map { color in
            let cell = CAEmitterCell()
            cell.contents = particleImage
            cell.birthRate = 2.5
            cell.lifetime = 8.0
            cell.velocity = 20.0
            cell.velocityRange = 12.0
            cell.emissionRange = .pi * 2.0
            cell.scale = 0.25
            cell.scaleRange = 0.12
            cell.alphaSpeed = -0.025
            cell.color = color.cgColor
            return cell
        }

        view.layer?.addSublayer(emitter)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let emitter = nsView.layer?.sublayers?.first as? CAEmitterLayer else { return }
        emitter.emitterPosition = CGPoint(x: nsView.bounds.midX, y: nsView.bounds.midY)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.1)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        emitter.birthRate = isHovered ? 5.0 : 1.0
        emitter.velocity = isHovered ? 3.0 : 1.0
        CATransaction.commit()
    }

    private static func makeParticleCGImage(size: Int) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard
            let ctx = CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }

        let center = CGPoint(x: CGFloat(size) * 0.5, y: CGFloat(size) * 0.5)
        let grad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                CGColor(red: 1, green: 1, blue: 1, alpha: 0)
            ] as CFArray,
            locations: [0.0, 1.0]
        )
        if let grad {
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: CGFloat(size) * 0.5,
                options: []
            )
        }
        return ctx.makeImage()
    }
}
