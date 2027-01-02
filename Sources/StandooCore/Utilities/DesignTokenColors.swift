import Foundation

/// Pure-Foundation sRGB color value with WCAG 2.2 relative luminance and contrast ratio calculations.
public struct SRGBColor: Equatable, Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = min(1.0, max(0.0, red))
        self.green = min(1.0, max(0.0, green))
        self.blue = min(1.0, max(0.0, blue))
        self.alpha = min(1.0, max(0.0, alpha))
    }

    public init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }

    /// Alpha-composites this color over an opaque background color in sRGB space.
    public func composited(over background: SRGBColor) -> SRGBColor {
        let a = alpha
        return SRGBColor(
            red: red * a + background.red * (1.0 - a),
            green: green * a + background.green * (1.0 - a),
            blue: blue * a + background.blue * (1.0 - a),
            alpha: 1.0
        )
    }

    /// WCAG 2.2 relative luminance in [0, 1].
    public var relativeLuminance: Double {
        let r = Self.linearize(red)
        let g = Self.linearize(green)
        let b = Self.linearize(blue)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// WCAG 2.2 contrast ratio against an opaque background color (in [1, 21]).
    public func contrastRatio(against background: SRGBColor) -> Double {
        let effectiveForeground = alpha < 1.0 ? composited(over: background) : self
        let l1 = effectiveForeground.relativeLuminance
        let l2 = background.relativeLuminance
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func linearize(_ channel: Double) -> Double {
        if channel <= 0.03928 {
            return channel / 12.92
        }
        return pow((channel + 0.055) / 1.055, 2.4)
    }
}

/// Adaptive semantic color triad/quad for Light, Dark, and High Contrast appearances.
public struct AdaptiveSRGBColor: Equatable, Hashable, Sendable {
    public let light: SRGBColor
    public let dark: SRGBColor
    public let highContrastLight: SRGBColor
    public let highContrastDark: SRGBColor

    public init(
        light: SRGBColor,
        dark: SRGBColor,
        highContrastLight: SRGBColor,
        highContrastDark: SRGBColor
    ) {
        self.light = light
        self.dark = dark
        self.highContrastLight = highContrastLight
        self.highContrastDark = highContrastDark
    }
}

/// Verified WCAG 2.2 AA sRGB color catalog shared between StandooApp and StandooCoreTests.
public enum SemanticColorCatalog {
    // Reference surfaces
    public static let white = SRGBColor(hex: 0xFFFFFF)
    public static let black = SRGBColor(hex: 0x000000)
    public static let lightSurface = SRGBColor(hex: 0xFFFFFF)
    public static let lightMaterial = SRGBColor(hex: 0xF2F2F7)
    public static let darkSurface = SRGBColor(hex: 0x1E1E1E)
    public static let darkMaterial = SRGBColor(hex: 0x2C2C2E)

    // Prominent CTA button fills (paired with ctaInk #FFFFFF text)
    public static let ctaInk = white

    public static let ctaTeal = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x0D736D),
        dark: SRGBColor(hex: 0x14837C),
        highContrastLight: SRGBColor(hex: 0x085752),
        highContrastDark: SRGBColor(hex: 0x14837C)
    )

    public static let ctaAmber = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x9A5B00),
        dark: SRGBColor(hex: 0xAA6600),
        highContrastLight: SRGBColor(hex: 0x7A4500),
        highContrastDark: SRGBColor(hex: 0xAA6600)
    )

    // Adaptive LookAway optical glow accents (WCAG 2.2 AA >= 4.5:1 text / >= 3.0:1 non-text)
    public static let accentOrchid = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x8B2D8E),
        dark: SRGBColor(hex: 0xE882EA),
        highContrastLight: SRGBColor(hex: 0x6B1D6E),
        highContrastDark: SRGBColor(hex: 0xF4A6F5)
    )

    public static let accentWarmAmber = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0xA34808),
        dark: SRGBColor(hex: 0xF59B56),
        highContrastLight: SRGBColor(hex: 0x803604),
        highContrastDark: SRGBColor(hex: 0xFFB77C)
    )

    public static let accentMagenta = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0xB31D58),
        dark: SRGBColor(hex: 0xFF7AA8),
        highContrastLight: SRGBColor(hex: 0x8C1243),
        highContrastDark: SRGBColor(hex: 0xFFA1C2)
    )

    public static let accentNoteGold = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x8A5A00),
        dark: SRGBColor(hex: 0xFFDC98),
        highContrastLight: SRGBColor(hex: 0x6B4500),
        highContrastDark: SRGBColor(hex: 0xFFE8BA)
    )

    public static let accentSky = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x195BB5),
        dark: SRGBColor(hex: 0x74B4FF),
        highContrastLight: SRGBColor(hex: 0x10418A),
        highContrastDark: SRGBColor(hex: 0x9CCAFF)
    )

    public static let settingsDetailBackdrop = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0xF4F5F9),
        dark: SRGBColor(hex: 0x16171D),
        highContrastLight: SRGBColor(hex: 0xFFFFFF),
        highContrastDark: SRGBColor(hex: 0x121317)
    )

    // Adaptive foreground tokens for text, icons, badges, and score rings
    public static let textTeal = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x0D736D),
        dark: SRGBColor(hex: 0x4FD1C5),
        highContrastLight: SRGBColor(hex: 0x085752),
        highContrastDark: SRGBColor(hex: 0x76E5DB)
    )

    public static let textMint = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x0E7A5F),
        dark: SRGBColor(hex: 0x6EE7C8),
        highContrastLight: SRGBColor(hex: 0x085C47),
        highContrastDark: SRGBColor(hex: 0x91F2D9)
    )

    public static let textIndigo = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x3B4CC0),
        dark: SRGBColor(hex: 0xA6B6FF),
        highContrastLight: SRGBColor(hex: 0x29379B),
        highContrastDark: SRGBColor(hex: 0xC2CEFF)
    )

    public static let textAmber = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x9A5B00),
        dark: SRGBColor(hex: 0xF6BE5C),
        highContrastLight: SRGBColor(hex: 0x7A4500),
        highContrastDark: SRGBColor(hex: 0xFFD27D)
    )

    public static let textCoral = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0xB83228),
        dark: SRGBColor(hex: 0xFF8A80),
        highContrastLight: SRGBColor(hex: 0x932018),
        highContrastDark: SRGBColor(hex: 0xFFA69E)
    )

    // Adaptive neutral track for progress rings and inactive step indicators
    public static let controlTrack = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x767676),
        dark: SRGBColor(hex: 0x8E8E93),
        highContrastLight: SRGBColor(hex: 0x595959),
        highContrastDark: SRGBColor(hex: 0xAEAEB2)
    )

    // Adaptive muted text verified >= 4.5:1 on lightMaterial, lightSurface, darkMaterial, and darkSurface
    public static let mutedText = AdaptiveSRGBColor(
        light: SRGBColor(hex: 0x59595E),
        dark: SRGBColor(hex: 0xA8A8AD),
        highContrastLight: SRGBColor(hex: 0x3A3A3C),
        highContrastDark: SRGBColor(hex: 0xC7C7CC)
    )

    // Contrast-safe neutral pill backings for SettingsPillBadge and active day pills
    public static let pillLightBacking = SRGBColor(hex: 0xF8F9FB)
    public static let pillDarkBacking = SRGBColor(hex: 0x1C1C1E, alpha: 0.85)

    // Dark-surface overlay accent tokens
    public static let overlayOrchid = accentOrchid.dark

    // Overnight badge tint fills
    public static let overnightPillLightFill = SRGBColor(hex: 0x3B4CC0, alpha: 0.14)
    public static let overnightPillDarkFill = SRGBColor(hex: 0xA6B6FF, alpha: 0.16)

    // Fullscreen break overlay scrims and reference texture
    public static let overlayScrimBase = SRGBColor(hex: 0x0B1218)
    public static let coverScrimOpacity: Double = 0.72
    public static let coverScrimHighContrastOpacity: Double = 0.85
    public static let splitScrimOpacity: Double = 0.45
    public static let dimmedControlsOpacity: Double = 0.84
    public static let overlayPillScrim = SRGBColor(hex: 0x000000, alpha: 0.35)
    public static let overlaySecondaryText = SRGBColor(hex: 0xFFFFFF, alpha: 0.88)
    public static let overlaySecondaryBorder = SRGBColor(hex: 0xFFFFFF, alpha: 0.55)
    public static let overlayRingTrack = SRGBColor(hex: 0xFFFFFF, alpha: 0.58)
    public static let cuttingMatSand = SRGBColor(hex: 0x544A3B)

    // Frosted caption chips (contrast-safe over bright #FFFFFF windows)
    public static let frostedChipLightInk = SRGBColor(hex: 0x111827)
    public static let frostedChipDarkInk = white
    public static let frostedChipLightBacking = SRGBColor(hex: 0xF5F7FA, alpha: 0.92)
    public static let frostedChipLightBackingHighContrast = SRGBColor(hex: 0xFFFFFF, alpha: 0.98)
    public static let frostedChipDarkBacking = SRGBColor(hex: 0x12161E, alpha: 0.86)
    public static let frostedChipDarkBackingHighContrast = SRGBColor(hex: 0x0B1017, alpha: 0.94)

    // Dark-backed wellness overlay scrims (Stand Up & Custom Reminder Fold over #FFFFFF windows)
    public static let wellnessScrimBase = SRGBColor(hex: 0x10141C)
    public static let wellnessScrimOpacity: Double = 0.78
    public static let wellnessScrimHighContrastOpacity: Double = 0.90
}
