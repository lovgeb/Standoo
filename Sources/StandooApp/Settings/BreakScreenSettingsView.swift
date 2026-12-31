import AppKit
import CoreGraphics
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct BreakScreenSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SettingsPageContainer(tab: .breakScreen) {
            Button {
                coordinator.previewBreakScreen()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text("Preview Break (8s)")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Color(red: 0.027, green: 0.102, blue: 0.098))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .shadow(color: DesignTokens.accentMint.opacity(0.35), radius: 10, x: 0, y: 4)
                )
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
        } content: {
            // Mode selector visual gallery
            SettingsSectionCard(
                "Presentation Mode",
                footer: coordinator.settings.breakScreenStyle == .splitScreen
                    ? "Split the Screen slides your live desktop apart top & bottom. If Screen Recording isn't granted, Standoo smoothly falls back to your blurred wallpaper."
                    : "Cover Screen smoothly veils all displays with GPU-accelerated atmospheric shaders, blurred desktop glass, or your chosen image."
            ) {
                HStack(spacing: 14) {
                    modeCard(style: .cover)
                    modeCard(style: .splitScreen)
                }
                .padding(.vertical, 10)
            }

            // Style-specific visual gallery
            if coordinator.settings.breakScreenStyle == .cover {
                coverBackgroundGallery
            } else {
                splitTextureGallery
            }

            // Overlay Elements
            SettingsSectionCard("Overlay Elements") {
                SettingsToggleRow(
                    title: "Show current clock time",
                    subtitle: "Whisper-quiet tabular clock tucked gracefully above the focal ring.",
                    icon: "clock",
                    iconColor: DesignTokens.accentIndigo,
                    isOn: $coordinator.settings.showClockDuringBreak
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Show motivational message",
                    subtitle: "Rotates through your curated eye and stand-up prompts below.",
                    icon: "quote.opening",
                    iconColor: DesignTokens.accentTeal,
                    isOn: $coordinator.settings.showMotivationalMessage
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Show breathing ring animation",
                    subtitle: "Guided luminous halo paced to slow your inhale and soften your gaze.",
                    icon: "circle.dotted",
                    iconColor: DesignTokens.accentMint,
                    isOn: $coordinator.settings.showBreathingRing
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Minimal countdown on secondary displays",
                    subtitle: "Keeps side monitors calm without competing with your primary focus screen.",
                    icon: "display.2",
                    iconColor: DesignTokens.accentOrchid,
                    isOn: $coordinator.settings.showSecondaryScreenTimer
                )
            }

            // Messages Editors
            HStack(alignment: .top, spacing: 14) {
                messageEditorCard(
                    title: "Eye Break Messages",
                    icon: "eye",
                    color: DesignTokens.accentTeal,
                    messages: $coordinator.settings.customBreakMessages
                )
                messageEditorCard(
                    title: "Stand-Up Messages",
                    icon: "figure.stand",
                    color: DesignTokens.accentWarmAmber,
                    messages: $coordinator.settings.standBreakMessages
                )
            }
        }
    }

    // MARK: - Mode Cards

    private func modeCard(style: BreakScreenStyle) -> some View {
        let isSelected = coordinator.settings.breakScreenStyle == style
        return Button {
            withAnimation(a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : MotionTokens.settingsGridAndStep) {
                coordinator.settings.breakScreenStyle = style
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    if style == .cover {
                        AnimatedBackgroundView(preset: selectedAnimatedPreset, isAnimating: isSelected)
                            .overlay(Color.black.opacity(0.22))
                        VStack(spacing: 4) {
                            Circle()
                                .strokeBorder(Color.white.opacity(0.75), lineWidth: 2)
                                .frame(width: 28, height: 28)
                            Capsule()
                                .fill(Color.white.opacity(0.75))
                                .frame(width: 48, height: 4)
                        }
                    } else {
                        SplitTextureSurfaceView(texture: coordinator.settings.splitTexture)
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(colorScheme == .dark ? Color(white: 0.22) : Color(white: 0.88))
                                .frame(height: 22)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(Color.black.opacity(0.35)).frame(height: 1)
                                }
                            Spacer()
                            HStack(spacing: 4) {
                                Circle().fill(Color.white.opacity(0.85)).frame(width: 6, height: 6)
                                Capsule().fill(Color.white.opacity(0.80)).frame(width: 38, height: 4)
                            }
                            Spacer()
                            Rectangle()
                                .fill(colorScheme == .dark ? Color(white: 0.22) : Color(white: 0.88))
                                .frame(height: 22)
                                .overlay(alignment: .top) {
                                    Rectangle().fill(Color.black.opacity(0.35)).frame(height: 1)
                                }
                        }
                    }
                }
                .frame(height: 92)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                )

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(style.displayName)
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        Text(style == .cover ? "Full atmospheric immersion" : "Physical split desktop curtain")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isSelected ? DesignTokens.accentTeal : .secondary.opacity(0.45))
                }
                .padding(.horizontal, 2)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? DesignTokens.accentTeal.opacity(colorScheme == .dark ? 0.14 : 0.08) : DesignTokens.subtleSurface(for: colorScheme))
            )
            .selectableTile(isSelected: isSelected, cornerRadius: 14, accentColor: DesignTokens.accentTeal)
        }
        .buttonStyle(.pressShrink(scale: 0.97, reduceMotion: a11y.isReduceMotionEnabled))
    }

    // MARK: - Cover Background Gallery

    private var coverBackgroundGallery: some View {
        SettingsSectionCard("Atmospheric Shaders & Surfaces") {
            VStack(alignment: .leading, spacing: 14) {
                // 6 live shader cards
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(AnimatedBackgroundPreset.allCases) { preset in
                        ShaderThumbnailCard(
                            preset: preset,
                            isSelected: coordinator.settings.coverBackground == .animated(preset)
                        ) {
                            withAnimation(MotionTokens.settingsGridAndStep) {
                                coordinator.settings.coverBackground = .animated(preset)
                            }
                        }
                    }
                }

                SettingsRowDivider()

                // Surface options: Desktop Blur, Wallpaper, Custom Image
                HStack(spacing: 10) {
                    surfaceOptionButton(
                        title: "Desktop Blur",
                        icon: "sparkles.rectangle.stack",
                        isSelected: coordinator.settings.coverBackground == .desktopBlur
                    ) {
                        coordinator.settings.coverBackground = .desktopBlur
                    }
                    surfaceOptionButton(
                        title: "Wallpaper",
                        icon: "photo.fill",
                        isSelected: coordinator.settings.coverBackground == .wallpaper
                    ) {
                        coordinator.settings.coverBackground = .wallpaper
                    }
                    surfaceOptionButton(
                        title: customImageLabel,
                        icon: "photo.badge.plus",
                        isSelected: isCustomImageSelected
                    ) {
                        pickCustomImage()
                    }
                }

                SettingsRowDivider()

                // Blur intensity slider
                SettingsRow(
                    title: "Veil Blur Intensity",
                    subtitle: "Softens underlying desktop contrast behind the breathing ring."
                ) {
                    HStack(spacing: 10) {
                        Slider(value: $coordinator.settings.blurIntensity, in: 0.1...1.0)
                            .frame(width: 190)
                            .tint(DesignTokens.accentTeal)
                        Text("\(Int(round(coordinator.settings.blurIntensity * 100)))%")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }

    // MARK: - Split Texture Gallery

    private var splitTextureGallery: some View {
        SettingsSectionCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Tactile Band Textures")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    Spacer()
                    let hasScreenRecording = CGPreflightScreenCaptureAccess()
                    SettingsPillBadge(
                        text: hasScreenRecording ? "Live Split Ready" : "Wallpaper Fallback",
                        color: hasScreenRecording ? DesignTokens.accentMint : DesignTokens.accentAmber,
                        icon: hasScreenRecording ? "checkmark.shield.fill" : "sparkles"
                    )
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(SplitTexturePreset.allCases) { texture in
                        let isSelected = coordinator.settings.splitTexture == texture
                        Button {
                            withAnimation(MotionTokens.settingsGridAndStep) {
                                coordinator.settings.splitTexture = texture
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                SplitTextureSurfaceView(texture: texture)
                                    .frame(height: 62)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
                                    )
                                HStack {
                                    Text(texture.displayName)
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(DesignTokens.accentTeal)
                                    }
                                }
                                .padding(.horizontal, 2)
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DesignTokens.subtleSurface(for: colorScheme))
                            )
                            .selectableTile(isSelected: isSelected, cornerRadius: 12, accentColor: DesignTokens.accentTeal)
                        }
                        .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }

    // MARK: - Helpers

    private func surfaceOptionButton(title: String, icon: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? DesignTokens.accentTeal : .secondary)
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? DesignTokens.accentTeal.opacity(colorScheme == .dark ? 0.16 : 0.10) : DesignTokens.subtleSurface(for: colorScheme))
            )
            .selectableTile(isSelected: isSelected, cornerRadius: 10, accentColor: DesignTokens.accentTeal)
        }
        .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
    }

    private func messageEditorCard(
        title: String,
        icon: String,
        color: Color,
        messages: Binding<[String]>
    ) -> some View {
        SettingsSectionCard(title, footer: "One gentle prompt per line.") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SettingsIconBadge(symbol: icon, color: color, size: 22, isActive: true)
                    Text("\(messages.wrappedValue.count) prompts")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.top, 6)

                TextEditor(text: Binding(
                    get: { messages.wrappedValue.joined(separator: "\n") },
                    set: {
                        messages.wrappedValue = $0
                            .components(separatedBy: "\n")
                            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    }
                ))
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 108)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(DesignTokens.subtleSurface(for: colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                )
            }
            .padding(.bottom, 8)
        }
    }

    private var selectedAnimatedPreset: AnimatedBackgroundPreset {
        if case .animated(let preset) = coordinator.settings.coverBackground {
            return preset
        }
        return .aurora
    }

    private var isCustomImageSelected: Bool {
        if case .customImage = coordinator.settings.coverBackground {
            return true
        }
        return false
    }

    private var customImageLabel: String {
        if case .customImage(let path) = coordinator.settings.coverBackground {
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return "Custom Image…"
    }

    private func pickCustomImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            coordinator.settings.coverBackground = .customImage(path: url.path)
        }
    }
}

private struct ShaderThumbnailCard: View {
    let preset: AnimatedBackgroundPreset
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.previewAnimationActive) private var previewActive
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                AnimatedBackgroundView(preset: preset, isAnimating: isSelected || previewActive)
                    .frame(height: 82)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                HStack {
                    Text(preset.displayName)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DesignTokens.accentMint)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }
            .selectableTile(isSelected: isSelected, cornerRadius: 12, accentColor: DesignTokens.accentTeal)
        }
        .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
        .previewAnimationGate(forPreview: true, forcePlay: isSelected)
    }
}
