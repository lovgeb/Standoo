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

    // Overlay scrims and high-contrast overlay colors
    static let overlayScrimBase = color(from: SemanticColorCatalog.overlayScrimBase)
    static let overlayPillScrim = color(from: SemanticColorCatalog.overlayPillScrim)

    // Backwards-compatible aliases routed to adaptive foreground tokens
    static let accentTeal = textTeal
    static let accentMint = textMint
    static let accentIndigo = textIndigo
    static let accentAmber = textAmber
    static let accentCoral = textCoral

    // LookAway optical glow accents
    static let accentOrchid = Color(red: 0.894, green: 0.427, blue: 0.902)    // #E46DE6
    static let accentWarmAmber = Color(red: 0.933, green: 0.494, blue: 0.208) // #EE7E35
    static let accentNoteGold = Color(red: 1.0, green: 0.863, blue: 0.596)    // #FFDC98

    static let softGradient = LinearGradient(
        colors: [textTeal, textMint],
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

    // MARK: - Semantic & Spatial Typography Tokens (WCAG 2.2 SC 1.4.4 + LookAway Display Scale)

    enum Typography {
        // Dynamic-scaling semantic tokens (origin/main WCAG 2.2 AA)
        static let subheadline: Font = .subheadline
        static let captionEmphasis: Font = .caption.weight(.semibold)
        static let caption: Font = .caption
        static let caption2Emphasis: Font = .caption2.weight(.semibold)
        static let monospacedCode: Font = .caption.monospaced()

        // Spatial display & LookAway editorial tokens
        static let editorialItalic: Font = .system(size: 32, weight: .regular, design: .serif).italic()
    }

    // MARK: - Adaptive Semantic Surfaces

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
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

    private var useSolidSurface: Bool {
        reduceTransparency
            || a11y.isReduceTransparencyEnabled
            || colorSchemeContrast == .increased
            || a11y.isIncreaseContrastEnabled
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
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

    private var useSolidHighContrast: Bool {
        reduceTransparency
            || a11y.isReduceTransparencyEnabled
            || colorSchemeContrast == .increased
            || a11y.isIncreaseContrastEnabled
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
                    .background(shape.fill(.regularMaterial))
                }
            }
            .overlay(
                Group {
                    if useSolidHighContrast {
                        shape.strokeBorder(DesignTokens.controlTrack, lineWidth: 1.5)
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
                    }
                }
                .allowsHitTesting(false)
            )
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
