import AppKit
import SwiftUI

enum DesignTokens {
    // MARK: - Core Palette (Preserved Existing Names + LookAway Optical Accents)

    static let accentTeal = Color(red: 0.19, green: 0.72, blue: 0.69)
    static let accentMint = Color(red: 0.44, green: 0.89, blue: 0.78)
    static let accentIndigo = Color(red: 0.34, green: 0.44, blue: 0.88)
    static let accentAmber = Color(red: 0.94, green: 0.68, blue: 0.30)
    static let accentCoral = Color(red: 0.93, green: 0.44, blue: 0.40)

    // LookAway optical glow accents
    static let accentOrchid = Color(red: 0.894, green: 0.427, blue: 0.902)    // #E46DE6
    static let accentWarmAmber = Color(red: 0.933, green: 0.494, blue: 0.208) // #EE7E35
    static let accentMagenta = Color(red: 1.0, green: 0.369, blue: 0.596)     // #FF5E98
    static let accentNoteGold = Color(red: 1.0, green: 0.863, blue: 0.596)    // #FFDC98

    static let softGradient = LinearGradient(
        colors: [accentTeal, accentMint],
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
        case 85...100: return accentMint
        case 70..<85: return accentTeal
        case 50..<70: return accentAmber
        default: return accentCoral
        }
    }

    // MARK: - Spatial Typography System

    enum Typography {
        static let heroCountdown = Font.system(size: 72, weight: .light, design: .rounded)
        static let compactCountdown = Font.system(size: 38, weight: .semibold, design: .rounded)
        static let heroTimer = Font.system(size: 28, weight: .semibold, design: .rounded)
        static let screenTitle = Font.system(size: 32, weight: .semibold, design: .rounded)
        static let editorialItalic = Font.system(size: 32, weight: .regular, design: .serif).italic()
        static let sectionTitle = Font.system(size: 16, weight: .semibold, design: .rounded)
        static let cardTitle = Font.system(size: 14, weight: .semibold, design: .rounded)
        static let body = Font.system(size: 13, weight: .regular, design: .default)
        static let bodyMedium = Font.system(size: 13, weight: .medium, design: .default)
        static let caption = Font.system(size: 11.5, weight: .medium, design: .default)
        static let microLabel = Font.system(size: 10.5, weight: .semibold, design: .rounded)
        static let badge = Font.system(size: 10, weight: .bold, design: .rounded)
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

// MARK: - NSVisualEffectView Wrapper (Preserved Public Signature)

struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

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

// MARK: - Upgraded Glass Card Modifier (Dual-Version Optical Glass + LookAway Elevation)

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var paddingAmount: CGFloat = 14
    var variant: OpticalGlassVariant = .regular
    var interactive: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(paddingAmount)
            .background {
                if a11y.isReduceTransparencyEnabled {
                    shape.fill(OpticalCapabilities.opaqueFaceColor(for: colorScheme))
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
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.24 : 0.08),
                radius: 12,
                x: 0,
                y: 5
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
        self.shadow(
            color: .black.opacity(colorScheme == .dark ? DesignTokens.Elevation.cardShadowOpacity * 1.4 : DesignTokens.Elevation.cardShadowOpacity * 0.8),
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
