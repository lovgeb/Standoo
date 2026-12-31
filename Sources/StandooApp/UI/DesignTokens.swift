import AppKit
import StandooCore
import SwiftUI

enum DesignTokens {
    // MARK: - Adaptive Semantic Color Tokens (WCAG 2.2 AA)

    static let ctaTeal = adaptiveColor(SemanticColorCatalog.ctaTeal)
    static let ctaAmber = adaptiveColor(SemanticColorCatalog.ctaAmber)

    static let textTeal = adaptiveColor(SemanticColorCatalog.textTeal)
    static let textMint = adaptiveColor(SemanticColorCatalog.textMint)
    static let textIndigo = adaptiveColor(SemanticColorCatalog.textIndigo)
    static let textAmber = adaptiveColor(SemanticColorCatalog.textAmber)
    static let textCoral = adaptiveColor(SemanticColorCatalog.textCoral)
    static let controlTrack = adaptiveColor(SemanticColorCatalog.controlTrack)

    /// Adaptive Overnight badge background fill (14% light, 16% dark).
    static let overnightPillFill = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) == .darkAqua
            || appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) == .accessibilityHighContrastDarkAqua
        let srgb = isDark ? SemanticColorCatalog.overnightPillDarkFill : SemanticColorCatalog.overnightPillLightFill
        return nsColor(from: srgb)
    })

    // Overlay scrims and high-contrast overlay colors
    static let overlayScrimBase = color(from: SemanticColorCatalog.overlayScrimBase)
    static let overlayMint = color(from: SemanticColorCatalog.textMint.dark)
    static let overlayAmber = color(from: SemanticColorCatalog.textAmber.dark)
    static let overlayPillScrim = color(from: SemanticColorCatalog.overlayPillScrim)

    // Backwards-compatible aliases routed to adaptive foreground tokens
    static let accentTeal = textTeal
    static let accentMint = textMint
    static let accentIndigo = textIndigo
    static let accentAmber = textAmber
    static let accentCoral = textCoral

    static let softGradient = LinearGradient(
        colors: [textTeal, textMint],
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
        Color(nsColor: NSColor(name: nil) { appearance in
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

    // MARK: - Semantic Typography Tokens (WCAG 2.2 SC 1.4.4 Resize Text)

    enum Typography {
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

        static func scaledFont(
            size: CGFloat,
            weight: Font.Weight = .regular,
            design: Font.Design = .default
        ) -> Font {
            .system(size: size, weight: weight, design: design)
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

    var body: some View {
        if reduceTransparency || colorSchemeContrast == .increased {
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

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var paddingAmount: CGFloat = 14

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var useSolidHighContrast: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    func body(content: Content) -> some View {
        content
            .padding(paddingAmount)
            .background {
                if useSolidHighContrast {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.regularMaterial)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        useSolidHighContrast ? DesignTokens.controlTrack : Color.primary.opacity(0.12),
                        lineWidth: useSolidHighContrast ? 1.5 : 1
                    )
            )
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 14, padding: CGFloat = 14) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, paddingAmount: padding))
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
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: isFocused ? 2.5 : 0)
                        .padding(-2)
                )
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
