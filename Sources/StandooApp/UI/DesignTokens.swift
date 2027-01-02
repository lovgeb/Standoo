import AppKit
import StandooCore
import SwiftUI

enum DesignTokens {
    // MARK: - Adaptive Semantic Color Tokens (WCAG 2.2 AA)

    static let ctaInk = color(from: SemanticColorCatalog.ctaInk)
    static let ctaTeal = adaptiveColor(SemanticColorCatalog.ctaTeal)
    static let ctaAmber = adaptiveColor(SemanticColorCatalog.ctaAmber)

    static let textTeal = adaptiveColor(SemanticColorCatalog.textTeal)
    static let textMint = adaptiveColor(SemanticColorCatalog.textMint)
    static let textIndigo = adaptiveColor(SemanticColorCatalog.textIndigo)
    static let textAmber = adaptiveColor(SemanticColorCatalog.textAmber)
    static let textCoral = adaptiveColor(SemanticColorCatalog.textCoral)
    static let controlTrack = adaptiveColor(SemanticColorCatalog.controlTrack)
    static let interactiveBorder = controlTrack
    static let mutedText = adaptiveColor(SemanticColorCatalog.mutedText)
    static let pillLightBacking = color(from: SemanticColorCatalog.pillLightBacking)
    static let pillDarkBacking = color(from: SemanticColorCatalog.pillDarkBacking)

    static func pillBacking(for colorScheme: ColorScheme, onDarkSurface: Bool = false) -> Color {
        (onDarkSurface || colorScheme == .dark) ? pillDarkBacking : pillLightBacking
    }

    @MainActor
    static func usesSolidHighContrastSurface(
        reduceTransparency: Bool,
        colorSchemeContrast: ColorSchemeContrast,
        monitor: AccessibilityMotionMonitor = .shared
    ) -> Bool {
        reduceTransparency
            || monitor.isReduceTransparencyEnabled
            || colorSchemeContrast == .increased
            || monitor.isIncreaseContrastEnabled
    }

    /// Adaptive Overnight badge background fill (14% light, 16% dark).
    static let overnightPillFill = Color(
        nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .aqua,
                .darkAqua,
                .accessibilityHighContrastAqua,
                .accessibilityHighContrastDarkAqua
            ])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let srgb = isDark ? SemanticColorCatalog.overnightPillDarkFill : SemanticColorCatalog.overnightPillLightFill
            return nsColor(from: srgb)
        })

    // Overlay scrims and high-contrast overlay colors
    static let overlayScrimBase = color(from: SemanticColorCatalog.overlayScrimBase)
    static let overlayMint = color(from: SemanticColorCatalog.textMint.dark)
    static let overlayAmber = color(from: SemanticColorCatalog.textAmber.dark)
    static let overlayOrchid = color(from: SemanticColorCatalog.overlayOrchid)
    static let overlayPillScrim = color(from: SemanticColorCatalog.overlayPillScrim)
    static let overlayRingTrack = color(from: SemanticColorCatalog.overlayRingTrack)
    static let wellnessScrimBase = color(from: SemanticColorCatalog.wellnessScrimBase)

    /// Contrast-safe ink for frosted caption chips over bright or dark desktop windows.
    static func frostedChipInk(for colorScheme: ColorScheme) -> Color {
        color(
            from: colorScheme == .dark
                ? SemanticColorCatalog.frostedChipDarkInk
                : SemanticColorCatalog.frostedChipLightInk
        )
    }

    /// Contrast-safe backing for frosted caption chips in Light, Dark, Reduce Transparency, and Increase Contrast.
    static func frostedChipBacking(for colorScheme: ColorScheme, highContrast: Bool) -> Color {
        let srgb: SRGBColor
        if colorScheme == .dark {
            srgb =
                highContrast
                ? SemanticColorCatalog.frostedChipDarkBackingHighContrast
                : SemanticColorCatalog.frostedChipDarkBacking
        } else {
            srgb =
                highContrast
                ? SemanticColorCatalog.frostedChipLightBackingHighContrast
                : SemanticColorCatalog.frostedChipLightBacking
        }
        return color(from: srgb)
    }

    /// Contrast-safe dark backing for wellness reminder overlays over bright white windows.
    static func wellnessScrim(highContrast: Bool) -> Color {
        let opacity =
            highContrast
            ? SemanticColorCatalog.wellnessScrimHighContrastOpacity
            : SemanticColorCatalog.wellnessScrimOpacity
        return wellnessScrimBase.opacity(opacity)
    }

    // Backwards-compatible aliases routed to adaptive foreground tokens
    static let accentTeal = textTeal
    static let accentMint = textMint
    static let accentIndigo = textIndigo
    static let accentAmber = textAmber
    static let accentCoral = textCoral

    // Adaptive LookAway optical glow accents (WCAG 2.2 AA)
    static let accentOrchid = adaptiveColor(SemanticColorCatalog.accentOrchid)
    static let accentWarmAmber = adaptiveColor(SemanticColorCatalog.accentWarmAmber)
    static let accentMagenta = adaptiveColor(SemanticColorCatalog.accentMagenta)
    static let accentNoteGold = adaptiveColor(SemanticColorCatalog.accentNoteGold)
    static let accentSky = adaptiveColor(SemanticColorCatalog.accentSky)
    static let settingsDetailBackdrop = adaptiveColor(SemanticColorCatalog.settingsDetailBackdrop)

    static let softGradient = LinearGradient(
        colors: [textTeal, textMint],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let opticalAuraGradient = LinearGradient(
        colors: [accentOrchid, accentWarmAmber],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let standooAuroraGradient = LinearGradient(
        colors: [accentTeal, accentMint, accentIndigo],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func scoreColor(for score: Int) -> Color {
        switch score {
        case 85...100: return textMint
        case 70..<85: return textTeal
        case 50..<70: return textAmber
        default: return textCoral
        }
    }

    static func adaptiveColor(_ adaptive: AdaptiveSRGBColor) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [
                    .aqua,
                    .darkAqua,
                    .accessibilityHighContrastAqua,
                    .accessibilityHighContrastDarkAqua
                ])
                switch match {
                case .accessibilityHighContrastDarkAqua:
                    return nsColor(from: adaptive.highContrastDark)
                case .accessibilityHighContrastAqua:
                    return nsColor(from: adaptive.highContrastLight)
                case .darkAqua:
                    return nsColor(from: adaptive.dark)
                default:
                    return nsColor(from: adaptive.light)
                }
            })
    }

    private static func nsColor(from srgb: SRGBColor) -> NSColor {
        NSColor(srgbRed: srgb.red, green: srgb.green, blue: srgb.blue, alpha: srgb.alpha)
    }

    private static func color(from srgb: SRGBColor) -> Color {
        Color(.sRGB, red: srgb.red, green: srgb.green, blue: srgb.blue, opacity: srgb.alpha)
    }

    // MARK: - Semantic & Spatial Typography Tokens (WCAG 2.2 SC 1.4.4 + Dynamic Type)

    enum Typography {
        // Dynamic-scaling semantic tokens (WCAG 2.2 AA)
        static let heroTitle: Font = .largeTitle.weight(.semibold)
        static let sectionTitle: Font = .title2.weight(.bold)
        static let cardTitle: Font = .headline
        static let bodyEmphasis: Font = .body.weight(.semibold)
        static let bodyRegular: Font = .body
        static let subheadlineEmphasis: Font = .subheadline.weight(.semibold)
        static let subheadline: Font = .subheadline
        static let calloutEmphasis: Font = .callout.weight(.semibold)
        static let captionEmphasis: Font = .caption.weight(.semibold)
        static let caption: Font = .caption
        static let caption2Emphasis: Font = .caption2.weight(.semibold)
        static let caption2: Font = .caption2
        static let monospacedCode: Font = .caption.monospaced()
        static let shortcutBadge: Font = .caption.weight(.semibold).monospaced()
        static let scoreValue: Font = .title.weight(.bold)
        static let metricValue: Font = .title3.weight(.bold)
        static let compactCountdown: Font = .title3.weight(.semibold)

        // Spatial display & LookAway editorial tokens backed by Dynamic Type text styles
        static let heroCountdown: Font = .system(.largeTitle, design: .rounded, weight: .light)
        static let heroTimer: Font = .system(.title, design: .rounded, weight: .semibold)
        static let screenTitle: Font = .system(.largeTitle, design: .rounded, weight: .semibold)
        static let editorialItalic: Font = .system(.largeTitle, design: .serif, weight: .regular).italic()
        static let body: Font = .body
        static let bodyMedium: Font = .body.weight(.medium)
        static let microLabel: Font = .system(.caption2, design: .rounded, weight: .semibold)
        static let badge: Font = .system(.caption2, design: .rounded, weight: .bold)

        static func scaledFont(
            size: CGFloat,
            weight: Font.Weight = .regular,
            design: Font.Design = .default,
            textScale: CGFloat = 1.0,
            floor: CGFloat = 11.0
        ) -> Font {
            let clampedScale = max(1.0, min(2.0, textScale))
            let effectiveSize = max(floor, size * clampedScale)
            return .system(size: effectiveSize, weight: weight, design: design)
        }

        static func textStyle(for baseSize: CGFloat) -> Font.TextStyle {
            switch baseSize {
            case 28...: return .largeTitle
            case 22..<28: return .title
            case 18..<22: return .title2
            case 15..<18: return .title3
            case 13.5..<15: return .headline
            case 12.5..<13.5: return .body
            case 11.5..<12.5: return .callout
            case 10.5..<11.5: return .caption
            default: return .caption2
            }
        }
    }

    // MARK: - Spatial Elevation & Surface Constants (REA doc 02)

    enum Elevation {
        static let cardShadowRadius: CGFloat = 16
        static let cardShadowY: CGFloat = 8
        static let cardShadowOpacity: Double = 0.20

        static let capsuleShadowRadius: CGFloat = 8
        static let capsuleShadowY: CGFloat = 2
        static let capsuleDarkShadowOpacity: Double = 0.40
        static let capsuleLightShadowOpacity: Double = 0.15

        static let innerHighlightRadius: CGFloat = 2
        static let innerHighlightY: CGFloat = 1
        static let innerHighlightDarkOpacity: Double = 0.25
        static let innerHighlightLightOpacity: Double = 0.10
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let small: CGFloat = 8
        static let control: CGFloat = 10
        static let tile: CGFloat = 12
        static let card: CGFloat = 16
        static let modal: CGFloat = 22
    }

    // MARK: - Adaptive Semantic Surfaces

    static func windowPaneBackground(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            return Color.black.opacity(0.20)
        }
        return Color.white.opacity(0.30)
    }

    static func subtleSurface(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            return Color.white.opacity(0.06)
        }
        return Color.black.opacity(0.04)
    }

    static func hairlineBorder(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            return Color.white.opacity(0.12)
        }
        return Color.black.opacity(0.09)
    }
}

// MARK: - Shared Screen Score Display State

struct ScreenScoreDisplayState {
    let hasActivity: Bool
    let scoreText: String
    let ringProgress: CGFloat
    let ringTint: Color
    let breaksTodayText: String
    let accessibilitySummary: String

    init(
        score: ScreenScoreBreakdown,
        completedBreaksToday: Int,
        emptyTint: Color = .secondary
    ) {
        self.hasActivity = score.hasActivity
        self.scoreText = score.hasActivity ? "\(score.totalScore)" : "--"
        self.ringProgress = score.hasActivity ? CGFloat(max(0, min(100, score.totalScore))) / 100.0 : 0
        self.ringTint = score.hasActivity ? DesignTokens.scoreColor(for: score.totalScore) : emptyTint
        let breaksText = "\(TimeFormatting.formatCount(completedBreaksToday, singular: "break")) today"
        self.breaksTodayText = breaksText
        if score.hasActivity {
            self.accessibilitySummary = "Screen Score \(score.totalScore), \(breaksText)"
        } else {
            self.accessibilitySummary = "Screen Score not yet rated, \(breaksText)"
        }
    }
}

// MARK: - Reduce Transparency & Increase Contrast Aware Surfaces

private struct VisualEffectNSView: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode
    var state: NSVisualEffectView.State

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

struct VisualEffectBlur: View {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private let a11y = AccessibilityMotionMonitor.shared

    private var useSolidSurface: Bool {
        DesignTokens.usesSolidHighContrastSurface(
            reduceTransparency: reduceTransparency,
            colorSchemeContrast: colorSchemeContrast,
            monitor: a11y
        )
    }

    var body: some View {
        if useSolidSurface {
            if material == .fullScreenUI {
                DesignTokens.overlayScrimBase
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
        } else {
            VisualEffectNSView(material: material, blendingMode: blendingMode, state: state)
        }
    }
}

// MARK: - Upgraded Glass Card Modifier (Dual-Version Optical Glass + WCAG 2.2 AA Contrast)

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var paddingAmount: CGFloat = 14
    var variant: OpticalGlassVariant = .regular
    var interactive: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private let a11y = AccessibilityMotionMonitor.shared

    private var useSolidHighContrast: Bool {
        DesignTokens.usesSolidHighContrastSurface(
            reduceTransparency: reduceTransparency,
            colorSchemeContrast: colorSchemeContrast,
            monitor: a11y
        )
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(paddingAmount)
            .background {
                if useSolidHighContrast {
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    shape.fill(
                        colorScheme == .dark
                            ? Color.white.opacity(0.05)
                            : Color.white.opacity(0.58)
                    )
                    .background {
                        shape.fill(.regularMaterial)
                    }
                }
            }
            .overlay {
                if useSolidHighContrast {
                    shape.strokeBorder(DesignTokens.controlTrack, lineWidth: 1.5)
                        .allowsHitTesting(false)
                } else {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.20), Color.white.opacity(0.06)]
                                : [Color.white.opacity(0.85), Color.black.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
                }
            }
            .shadow(
                color: useSolidHighContrast ? .clear : .black.opacity(colorScheme == .dark ? 0.24 : 0.08),
                radius: useSolidHighContrast ? 0 : 12,
                x: 0,
                y: useSolidHighContrast ? 0 : 5
            )
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 14, padding: CGFloat = 14) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, paddingAmount: padding))
    }

    func liquidGlassCard(
        cornerRadius: CGFloat = 16,
        padding: CGFloat = 14,
        variant: OpticalGlassVariant = .regular,
        interactive: Bool = false,
        showsAmbientGlow: Bool = true
    ) -> some View {
        self
            .padding(padding)
            .opticalGlass(
                variant,
                cornerRadius: cornerRadius,
                interactive: interactive,
                showsSpecularRim: true,
                showsDropShadow: true,
                showsAmbientGlow: showsAmbientGlow
            )
    }

    func floatingCardShadow(colorScheme: ColorScheme) -> some View {
        let opacity =
            colorScheme == .dark
            ? DesignTokens.Elevation.cardShadowOpacity * 1.4
            : DesignTokens.Elevation.cardShadowOpacity * 0.8
        return self.shadow(
            color: .black.opacity(opacity),
            radius: DesignTokens.Elevation.cardShadowRadius,
            x: 0,
            y: DesignTokens.Elevation.cardShadowY
        )
    }

    func capsuleShadow(colorScheme: ColorScheme) -> some View {
        self.shadow(
            color: .black.opacity(
                colorScheme == .dark
                    ? DesignTokens.Elevation.capsuleDarkShadowOpacity
                    : DesignTokens.Elevation.capsuleLightShadowOpacity
            ),
            radius: DesignTokens.Elevation.capsuleShadowRadius,
            x: 0,
            y: DesignTokens.Elevation.capsuleShadowY
        )
    }
}

// MARK: - Keyboard Focus-Visible Button Style (WCAG 2.2 SC 2.4.7)

struct AccessibleCardButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        FocusRingButtonBody(
            configuration: configuration,
            cornerRadius: cornerRadius
        )
    }

    private struct FocusRingButtonBody: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.82 : 1.0)
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .accessibleFocusRing(isFocused: isFocused, cornerRadius: cornerRadius)
        }
    }
}

// MARK: - Intrinsic Panel & Popover Sizing Helper (WCAG 2.2 SC 1.4.4)

@MainActor
enum PanelSizingHelper {
    /// Computes the intrinsic fittingSize of a SwiftUI NSHostingView, clamped to 85% of the visible screen frame.
    static func clampedSize(
        for view: NSView,
        minSize: CGSize = .zero,
        screen: NSScreen? = NSScreen.main
    ) -> CGSize {
        view.layoutSubtreeIfNeeded()
        let fitting = view.fittingSize
        let rawWidth = max(minSize.width, fitting.width.isFinite ? fitting.width : minSize.width)
        let rawHeight = max(minSize.height, fitting.height.isFinite ? fitting.height : minSize.height)

        guard let visible = screen?.visibleFrame else {
            return CGSize(width: ceil(rawWidth), height: ceil(rawHeight))
        }
        let maxWidth = max(minSize.width, floor(visible.width * 0.85))
        let maxHeight = max(minSize.height, floor(visible.height * 0.85))
        return CGSize(
            width: min(ceil(rawWidth), maxWidth),
            height: min(ceil(rawHeight), maxHeight)
        )
    }
}

// MARK: - App-Wide Dynamic Type & Text Scale Support (WCAG 2.2 SC 1.4.4)

private struct AppTextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var appTextScale: CGFloat? {
        get { self[AppTextScaleKey.self] }
        set { self[AppTextScaleKey.self] = newValue }
    }
}

@MainActor
final class AppTypographyScale: ObservableObject {
    static let shared = AppTypographyScale()

    @Published var textScale: CGFloat = 1.0

    private init() {}
}

private struct ScaledTypographyModifier: ViewModifier {
    @ScaledMetric private var dynamicSize: CGFloat
    @Environment(\.appTextScale) private var envTextScale
    @ObservedObject private var scaleStore = AppTypographyScale.shared

    let weight: Font.Weight
    let design: Font.Design
    let italic: Bool
    let floor: CGFloat

    init(
        size: CGFloat,
        weight: Font.Weight,
        design: Font.Design,
        relativeTo textStyle: Font.TextStyle,
        italic: Bool,
        floor: CGFloat
    ) {
        self._dynamicSize = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
        self.weight = weight
        self.design = design
        self.italic = italic
        self.floor = floor
    }

    func body(content: Content) -> some View {
        let userScale = envTextScale ?? scaleStore.textScale
        let baseFont = DesignTokens.Typography.scaledFont(
            size: dynamicSize,
            weight: weight,
            design: design,
            textScale: userScale,
            floor: floor
        )
        content.font(italic ? baseFont.italic() : baseFont)
    }
}

extension View {
    func scaledFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        relativeTo textStyle: Font.TextStyle? = nil,
        italic: Bool = false,
        floor: CGFloat = 11.0
    ) -> some View {
        modifier(
            ScaledTypographyModifier(
                size: size,
                weight: weight,
                design: design,
                relativeTo: textStyle ?? DesignTokens.Typography.textStyle(for: size),
                italic: italic,
                floor: floor
            )
        )
    }
}
