import XCTest

@testable import StandooCore

final class DesignTokenContrastTests: XCTestCase {
    func testBlackAndWhiteContrastIs21To1() {
        let ratio = SemanticColorCatalog.white.contrastRatio(against: SemanticColorCatalog.black)
        XCTAssertEqual(ratio, 21.0, accuracy: 0.01)
    }

    func testProminentCTAButtonsMeetWCAGAANormalTextContrast() {
        let ctaTokens: [(String, AdaptiveSRGBColor)] = [
            ("ctaTeal", SemanticColorCatalog.ctaTeal),
            ("ctaAmber", SemanticColorCatalog.ctaAmber)
        ]

        for (name, token) in ctaTokens {
            XCTAssertGreaterThanOrEqual(
                SemanticColorCatalog.white.contrastRatio(against: token.light),
                4.5,
                "\(name) light CTA fill must achieve >= 4.5:1 with white text"
            )
            XCTAssertGreaterThanOrEqual(
                SemanticColorCatalog.white.contrastRatio(against: token.dark),
                4.5,
                "\(name) dark CTA fill must achieve >= 4.5:1 with white text"
            )
            XCTAssertGreaterThanOrEqual(
                SemanticColorCatalog.white.contrastRatio(against: token.highContrastLight),
                4.5,
                "\(name) high-contrast light CTA fill must achieve >= 4.5:1 with white text"
            )
            XCTAssertGreaterThanOrEqual(
                SemanticColorCatalog.white.contrastRatio(against: token.highContrastDark),
                4.5,
                "\(name) high-contrast dark CTA fill must achieve >= 4.5:1 with white text"
            )
        }
    }

    func testSemanticForegroundTokensMeetWCAGAAContrastAcrossSurfaces() {
        let tokens: [(String, AdaptiveSRGBColor)] = [
            ("textTeal", SemanticColorCatalog.textTeal),
            ("textMint", SemanticColorCatalog.textMint),
            ("textIndigo", SemanticColorCatalog.textIndigo),
            ("textAmber", SemanticColorCatalog.textAmber),
            ("textCoral", SemanticColorCatalog.textCoral)
        ]

        for (name, token) in tokens {
            XCTAssertGreaterThanOrEqual(
                token.light.contrastRatio(against: SemanticColorCatalog.lightSurface),
                4.5,
                "\(name) light on lightSurface must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.light.contrastRatio(against: SemanticColorCatalog.lightMaterial),
                4.5,
                "\(name) light on lightMaterial must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.dark.contrastRatio(against: SemanticColorCatalog.darkSurface),
                4.5,
                "\(name) dark on darkSurface must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.dark.contrastRatio(against: SemanticColorCatalog.darkMaterial),
                4.5,
                "\(name) dark on darkMaterial must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.highContrastLight.contrastRatio(against: SemanticColorCatalog.lightMaterial),
                4.5,
                "\(name) highContrastLight on lightMaterial must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.highContrastDark.contrastRatio(against: SemanticColorCatalog.darkMaterial),
                4.5,
                "\(name) highContrastDark on darkMaterial must achieve >= 4.5:1"
            )
        }
    }

    func testControlTrackMeetsWCAGAANonTextContrast() {
        let track = SemanticColorCatalog.controlTrack
        XCTAssertGreaterThanOrEqual(
            track.light.contrastRatio(against: SemanticColorCatalog.lightSurface),
            3.0,
            "controlTrack light on lightSurface must achieve >= 3.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            track.light.contrastRatio(against: SemanticColorCatalog.lightMaterial),
            3.0,
            "controlTrack light on lightMaterial must achieve >= 3.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            track.dark.contrastRatio(against: SemanticColorCatalog.darkSurface),
            3.0,
            "controlTrack dark on darkSurface must achieve >= 3.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            track.dark.contrastRatio(against: SemanticColorCatalog.darkMaterial),
            3.0,
            "controlTrack dark on darkMaterial must achieve >= 3.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            track.highContrastLight.contrastRatio(against: SemanticColorCatalog.lightMaterial),
            3.0,
            "controlTrack highContrastLight on lightMaterial must achieve >= 3.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            track.highContrastDark.contrastRatio(against: SemanticColorCatalog.darkMaterial),
            3.0,
            "controlTrack highContrastDark on darkMaterial must achieve >= 3.0:1"
        )
    }

    func testOvernightPillMeetsWCAGAATextContrast() {
        let lightPillBg = SemanticColorCatalog.overnightPillLightFill.composited(over: SemanticColorCatalog.lightSurface)
        let darkPillBg = SemanticColorCatalog.overnightPillDarkFill.composited(over: SemanticColorCatalog.darkSurface)

        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.textIndigo.light.contrastRatio(against: lightPillBg),
            4.5,
            "Overnight badge light text on pill background must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.textIndigo.dark.contrastRatio(against: darkPillBg),
            4.5,
            "Overnight badge dark text on pill background must achieve >= 4.5:1"
        )
    }

    func testFullscreenBreakOverlayScrimsMeetWCAGAAContrastEvenOverWhiteWallpaper() {
        let coverScrim = SRGBColor(
            red: SemanticColorCatalog.overlayScrimBase.red,
            green: SemanticColorCatalog.overlayScrimBase.green,
            blue: SemanticColorCatalog.overlayScrimBase.blue,
            alpha: SemanticColorCatalog.coverScrimOpacity
        ).composited(over: SemanticColorCatalog.white)

        let coverHighContrastScrim = SRGBColor(
            red: SemanticColorCatalog.overlayScrimBase.red,
            green: SemanticColorCatalog.overlayScrimBase.green,
            blue: SemanticColorCatalog.overlayScrimBase.blue,
            alpha: SemanticColorCatalog.coverScrimHighContrastOpacity
        ).composited(over: SemanticColorCatalog.white)

        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.white.contrastRatio(against: coverScrim),
            4.5,
            "White primary text on cover scrim over #FFFFFF wallpaper must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.overlaySecondaryText.contrastRatio(against: coverScrim),
            4.5,
            "Secondary text on cover scrim over #FFFFFF wallpaper must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.overlaySecondaryBorder.contrastRatio(against: coverScrim),
            3.0,
            "Secondary border on cover scrim over #FFFFFF wallpaper must achieve >= 3.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.white.contrastRatio(against: coverHighContrastScrim),
            7.0,
            "High-contrast cover scrim over #FFFFFF wallpaper should exceed 7.0:1"
        )

        let splitScrim = SRGBColor(
            red: SemanticColorCatalog.overlayScrimBase.red,
            green: SemanticColorCatalog.overlayScrimBase.green,
            blue: SemanticColorCatalog.overlayScrimBase.blue,
            alpha: SemanticColorCatalog.splitScrimOpacity
        ).composited(over: SemanticColorCatalog.cuttingMatSand)

        let splitPillBg = SemanticColorCatalog.overlayPillScrim.composited(over: splitScrim)

        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.white.contrastRatio(against: splitScrim),
            4.5,
            "White text on split scrim over cuttingMatSand must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.overlaySecondaryText.contrastRatio(against: splitPillBg),
            4.5,
            "Secondary text on split pill over cuttingMatSand must achieve >= 4.5:1"
        )

        let dimmedWhite = SRGBColor(
            red: SemanticColorCatalog.white.red,
            green: SemanticColorCatalog.white.green,
            blue: SemanticColorCatalog.white.blue,
            alpha: SemanticColorCatalog.dimmedControlsOpacity
        )
        XCTAssertGreaterThanOrEqual(
            dimmedWhite.contrastRatio(against: coverScrim),
            4.5,
            "Dimmed white controls on cover scrim over #FFFFFF wallpaper must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.overlayRingTrack.contrastRatio(against: coverScrim),
            3.0,
            "Break overlay ring track on cover scrim over #FFFFFF wallpaper must achieve >= 3.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.textMint.dark.contrastRatio(against: coverScrim),
            4.5,
            "overlayMint on cover scrim over #FFFFFF wallpaper must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.textAmber.dark.contrastRatio(against: coverScrim),
            4.5,
            "overlayAmber on cover scrim over #FFFFFF wallpaper must achieve >= 4.5:1"
        )
    }

    func testAdaptiveLookAwayAccentsMeetWCAGAAContrast() {
        let accents: [(String, AdaptiveSRGBColor)] = [
            ("accentOrchid", SemanticColorCatalog.accentOrchid),
            ("accentWarmAmber", SemanticColorCatalog.accentWarmAmber),
            ("accentMagenta", SemanticColorCatalog.accentMagenta),
            ("accentNoteGold", SemanticColorCatalog.accentNoteGold),
            ("accentSky", SemanticColorCatalog.accentSky)
        ]

        for (name, token) in accents {
            XCTAssertGreaterThanOrEqual(
                token.light.contrastRatio(against: SemanticColorCatalog.lightSurface),
                4.5,
                "\(name) light on lightSurface must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.light.contrastRatio(against: SemanticColorCatalog.lightMaterial),
                4.5,
                "\(name) light on lightMaterial must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.dark.contrastRatio(against: SemanticColorCatalog.darkSurface),
                4.5,
                "\(name) dark on darkSurface must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.dark.contrastRatio(against: SemanticColorCatalog.darkMaterial),
                4.5,
                "\(name) dark on darkMaterial must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.highContrastLight.contrastRatio(against: SemanticColorCatalog.lightMaterial),
                4.5,
                "\(name) highContrastLight on lightMaterial must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.highContrastDark.contrastRatio(against: SemanticColorCatalog.darkMaterial),
                4.5,
                "\(name) highContrastDark on darkMaterial must achieve >= 4.5:1"
            )
        }
    }

    func testSettingsDetailBackdropMeetsWCAGAAContrast() {
        let backdrop = SemanticColorCatalog.settingsDetailBackdrop
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.black.contrastRatio(against: backdrop.light),
            12.0,
            "Primary black text on light settingsDetailBackdrop must achieve strong contrast"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.white.contrastRatio(against: backdrop.dark),
            12.0,
            "Primary white text on dark settingsDetailBackdrop must achieve strong contrast"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.black.contrastRatio(against: backdrop.highContrastLight),
            12.0,
            "Primary black text on highContrastLight settingsDetailBackdrop must achieve strong contrast"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.white.contrastRatio(against: backdrop.highContrastDark),
            12.0,
            "Primary white text on highContrastDark settingsDetailBackdrop must achieve strong contrast"
        )
    }

    func testFrostedCaptionChipsMeetWCAGAAContrastOverWhiteWindows() {
        let lightBacking = SemanticColorCatalog.frostedChipLightBacking.composited(over: SemanticColorCatalog.white)
        let lightHCBacking = SemanticColorCatalog.frostedChipLightBackingHighContrast.composited(over: SemanticColorCatalog.white)
        let darkBacking = SemanticColorCatalog.frostedChipDarkBacking.composited(over: SemanticColorCatalog.white)
        let darkHCBacking = SemanticColorCatalog.frostedChipDarkBackingHighContrast.composited(over: SemanticColorCatalog.white)

        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.frostedChipLightInk.contrastRatio(against: lightBacking),
            4.5,
            "Frosted chip light ink over light backing on #FFFFFF must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.frostedChipLightInk.contrastRatio(against: lightHCBacking),
            7.0,
            "Frosted chip light ink over high-contrast light backing must achieve >= 7.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.frostedChipDarkInk.contrastRatio(against: darkBacking),
            4.5,
            "Frosted chip dark ink over dark backing on #FFFFFF must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.frostedChipDarkInk.contrastRatio(against: darkHCBacking),
            7.0,
            "Frosted chip dark ink over high-contrast dark backing on #FFFFFF must achieve >= 7.0:1"
        )
    }

    func testWellnessOverlayScrimsMeetWCAGAAContrastOverWhiteWindows() {
        let scrim = SRGBColor(
            red: SemanticColorCatalog.wellnessScrimBase.red,
            green: SemanticColorCatalog.wellnessScrimBase.green,
            blue: SemanticColorCatalog.wellnessScrimBase.blue,
            alpha: SemanticColorCatalog.wellnessScrimOpacity
        ).composited(over: SemanticColorCatalog.white)

        let hcScrim = SRGBColor(
            red: SemanticColorCatalog.wellnessScrimBase.red,
            green: SemanticColorCatalog.wellnessScrimBase.green,
            blue: SemanticColorCatalog.wellnessScrimBase.blue,
            alpha: SemanticColorCatalog.wellnessScrimHighContrastOpacity
        ).composited(over: SemanticColorCatalog.white)

        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.white.contrastRatio(against: scrim),
            4.5,
            "White text on wellness scrim over #FFFFFF must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.textMint.dark.contrastRatio(against: scrim),
            4.5,
            "overlayMint on wellness scrim over #FFFFFF must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.white.contrastRatio(against: hcScrim),
            7.0,
            "White text on high-contrast wellness scrim over #FFFFFF must achieve >= 7.0:1"
        )
    }

    func testMutedTextMeetsWCAGAAContrastAcrossMaterialAndSurfaceBackgrounds() {
        let muted = SemanticColorCatalog.mutedText
        XCTAssertGreaterThanOrEqual(
            muted.light.contrastRatio(against: SemanticColorCatalog.lightSurface),
            4.5,
            "mutedText light on lightSurface must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            muted.light.contrastRatio(against: SemanticColorCatalog.lightMaterial),
            4.5,
            "mutedText light on lightMaterial must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            muted.dark.contrastRatio(against: SemanticColorCatalog.darkSurface),
            4.5,
            "mutedText dark on darkSurface must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            muted.dark.contrastRatio(against: SemanticColorCatalog.darkMaterial),
            4.5,
            "mutedText dark on darkMaterial must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            muted.highContrastLight.contrastRatio(against: SemanticColorCatalog.lightMaterial),
            7.0,
            "mutedText highContrastLight on lightMaterial must achieve >= 7.0:1"
        )
        XCTAssertGreaterThanOrEqual(
            muted.highContrastDark.contrastRatio(against: SemanticColorCatalog.darkMaterial),
            7.0,
            "mutedText highContrastDark on darkMaterial must achieve >= 7.0:1"
        )
    }

    func testPillBackingPairsMeetWCAGAATextContrastAcrossAllAccents() {
        let tokens: [(String, AdaptiveSRGBColor)] = [
            ("textTeal", SemanticColorCatalog.textTeal),
            ("textMint", SemanticColorCatalog.textMint),
            ("textIndigo", SemanticColorCatalog.textIndigo),
            ("textAmber", SemanticColorCatalog.textAmber),
            ("textCoral", SemanticColorCatalog.textCoral),
            ("accentOrchid", SemanticColorCatalog.accentOrchid)
        ]

        let lightBacking = SemanticColorCatalog.pillLightBacking
        let darkBackingOnMaterial = SemanticColorCatalog.pillDarkBacking.composited(over: SemanticColorCatalog.darkMaterial)

        for (name, token) in tokens {
            XCTAssertGreaterThanOrEqual(
                token.light.contrastRatio(against: lightBacking),
                4.5,
                "\(name) light on pillLightBacking must achieve >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                token.dark.contrastRatio(against: darkBackingOnMaterial),
                4.5,
                "\(name) dark on pillDarkBacking over darkMaterial must achieve >= 4.5:1"
            )
        }
    }

    func testDarkPreviewSurfaceOverlayTokensMeetWCAGAAContrast() {
        let previewCapsuleOnLightMaterial = SRGBColor(hex: 0x000000, alpha: 0.68)
            .composited(over: SemanticColorCatalog.lightMaterial)
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.textMint.dark.contrastRatio(against: previewCapsuleOnLightMaterial),
            4.5,
            "overlayMint on customPreviewStrip dark capsule over lightMaterial must achieve >= 4.5:1"
        )

        let editorPillOnScrim = SemanticColorCatalog.pillDarkBacking
            .composited(over: SemanticColorCatalog.wellnessScrimBase)
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.overlayOrchid.contrastRatio(against: SemanticColorCatalog.wellnessScrimBase),
            4.5,
            "overlayOrchid on wellnessScrimBase must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.overlayOrchid.contrastRatio(against: editorPillOnScrim),
            4.5,
            "overlayOrchid on dark pill backing over wellnessScrimBase must achieve >= 4.5:1"
        )
        XCTAssertGreaterThanOrEqual(
            SemanticColorCatalog.textMint.dark.contrastRatio(against: editorPillOnScrim),
            4.5,
            "overlayMint on dark pill backing over wellnessScrimBase must achieve >= 4.5:1"
        )
    }
}
