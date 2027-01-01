import AppKit
import CoreGraphics
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct BreakScreenSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var permissions: SystemPermissionsManager
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var eyeMessagesText: String = ""
    @State private var standMessagesText: String = ""
    @State private var hasLoadedBuffers = false

    init(coordinator: AppCoordinator) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self._permissions = ObservedObject(wrappedValue: coordinator.permissions)
    }

    var body: some View {
        SettingsPageContainer(tab: .breakScreen) {
            Button {
                coordinator.previewBreakScreen()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill")
                        .scaledFont(size: 11, weight: .bold)
                        .decorativeAccessibilityHidden()
                    Text("Preview Break (8s)")
                        .scaledFont(size: 12.5, weight: .semibold, design: .rounded)
                }
                .foregroundStyle(Color(red: 0.027, green: 0.102, blue: 0.098))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .shadow(color: DesignTokens.accentMint.opacity(0.22), radius: 7, x: 0, y: 3)
                )
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
        } content: {
            // Mode selector visual gallery
            SettingsSectionCard(
                "Presentation Mode",
                footer: coordinator.settings.breakScreenStyle == .splitScreen
                    ? "Split the Screen slides your live desktop apart top & bottom. "
                        + "If Screen Recording isn't granted, Standoo smoothly falls back to your blurred wallpaper."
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
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Pause Animations",
                    subtitle: "Freezes shader and ambient break motion for calm, low-power rendering.",
                    icon: "pause.circle",
                    iconColor: DesignTokens.accentAmber,
                    isOn: $coordinator.settings.pauseAnimations
                )
            }

            // Messages Editors
            HStack(alignment: .top, spacing: 14) {
                messageEditorCard(
                    title: "Eye Break Messages",
                    icon: "eye",
                    color: DesignTokens.accentTeal,
                    text: $eyeMessagesText,
                    accessibilityLabel: "Eye break messages, one per line"
                ) { newText in
                    guard hasLoadedBuffers else { return }
                    let parsed = Self.parseMessages(newText)
                    if coordinator.settings.customBreakMessages != parsed {
                        coordinator.settings.customBreakMessages = parsed
                    }
                }
                messageEditorCard(
                    title: "Stand-Up Messages",
                    icon: "figure.stand",
                    color: DesignTokens.accentWarmAmber,
                    text: $standMessagesText,
                    accessibilityLabel: "Stand-up break messages, one per line"
                ) { newText in
                    guard hasLoadedBuffers else { return }
                    let parsed = Self.parseMessages(newText)
                    if coordinator.settings.standBreakMessages != parsed {
                        coordinator.settings.standBreakMessages = parsed
                    }
                }
            }
        }
        .onAppear {
            eyeMessagesText = coordinator.settings.customBreakMessages.joined(separator: "\n")
            standMessagesText = coordinator.settings.standBreakMessages.joined(separator: "\n")
            hasLoadedBuffers = true
            permissions.refreshSyncStatuses()
        }
        .onChange(of: coordinator.settings.customBreakMessages) { _, newValue in
            if Self.parseMessages(eyeMessagesText) != newValue {
                eyeMessagesText = newValue.joined(separator: "\n")
            }
        }
        .onChange(of: coordinator.settings.standBreakMessages) { _, newValue in
            if Self.parseMessages(standMessagesText) != newValue {
                standMessagesText = newValue.joined(separator: "\n")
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
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color(red: 0.14, green: 0.17, blue: 0.24), Color(red: 0.08, green: 0.11, blue: 0.16)]
                                    : [Color(red: 0.80, green: 0.85, blue: 0.91), Color(red: 0.72, green: 0.78, blue: 0.86)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(height: 22)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Color.black.opacity(0.45)).frame(height: 1)
                            }
                            .shadow(color: .black.opacity(0.45), radius: 5, x: 0, y: 2)

                            Spacer()
                            HStack(spacing: 4) {
                                Circle().fill(Color.white.opacity(0.85)).frame(width: 6, height: 6)
                                Capsule().fill(Color.white.opacity(0.80)).frame(width: 38, height: 4)
                            }
                            Spacer()

                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color(red: 0.09, green: 0.12, blue: 0.17), Color(red: 0.15, green: 0.18, blue: 0.25)]
                                    : [Color(red: 0.73, green: 0.79, blue: 0.87), Color(red: 0.82, green: 0.86, blue: 0.92)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(height: 22)
                            .overlay(alignment: .top) {
                                Rectangle().fill(Color.black.opacity(0.45)).frame(height: 1)
                            }
                            .shadow(color: .black.opacity(0.45), radius: 5, x: 0, y: -2)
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
                            .scaledFont(size: 13.5, weight: .semibold, design: .rounded)
                        Text(style == .cover ? "Full atmospheric immersion" : "Physical split desktop curtain")
                            .scaledFont(size: 11)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .scaledFont(size: 15, weight: .semibold)
                        .foregroundStyle(isSelected ? DesignTokens.accentTeal : .secondary.opacity(0.45))
                        .decorativeAccessibilityHidden()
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
        .accessibilityLabel("\(style.displayName) presentation mode")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
                            .accessibilityLabel("Veil blur intensity")
                            .accessibilityValue("\(Int(round(coordinator.settings.blurIntensity * 100))) percent")
                        Text("\(Int(round(coordinator.settings.blurIntensity * 100)))%")
                            .scaledFont(size: 12, weight: .semibold, design: .rounded)
                            .monospacedDigit()
                            .frame(minWidth: 38, alignment: .trailing)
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
                        .scaledFont(size: 13.5, weight: .semibold, design: .rounded)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    let hasScreenRecording = permissions.screenRecordingGranted
                    SettingsPillBadge(
                        text: hasScreenRecording ? "Live Split Ready" : "Wallpaper Fallback",
                        color: hasScreenRecording ? DesignTokens.accentMint : DesignTokens.accentAmber,
                        icon: hasScreenRecording ? "checkmark.shield.fill" : "sparkles"
                    )
                }

                screenRecordingPermissionCard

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
                                    .decorativeAccessibilityHidden()
                                HStack {
                                    Text(texture.displayName)
                                        .scaledFont(size: 12, weight: .semibold, design: .rounded)
                                        .lineLimit(1)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .scaledFont(size: 13, weight: .bold)
                                            .foregroundStyle(DesignTokens.accentTeal)
                                            .decorativeAccessibilityHidden()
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
                        .accessibilityLabel("\(texture.displayName) texture")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }

    private static func parseMessages(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var screenRecordingPermissionCard: some View {
        let granted = permissions.screenRecordingGranted
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: granted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .scaledFont(size: 18)
                .foregroundStyle(granted ? DesignTokens.accentMint : DesignTokens.accentAmber)
                .decorativeAccessibilityHidden()

            VStack(alignment: .leading, spacing: 2) {
                Text(granted ? "Screen Recording Granted" : "Screen Recording Permission Optional")
                    .font(.subheadline.weight(.semibold))
                Text(
                    granted
                        ? "Live Retina desktop curtains are active on all displays."
                        : "Grant access to split your live desktop. macOS may require relaunching Standoo after enabling."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if !granted {
                Button("Request Access") {
                    permissions.requestScreenRecordingAccess()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.accentTeal)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DesignTokens.subtleSurface(for: colorScheme))
        )
    }

    // MARK: - Helpers

    private func surfaceOptionButton(title: String, icon: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .scaledFont(size: 12, weight: .semibold)
                    .foregroundStyle(isSelected ? DesignTokens.accentTeal : .secondary)
                    .decorativeAccessibilityHidden()
                Text(title)
                    .scaledFont(size: 12, weight: .semibold, design: .rounded)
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
        .accessibilityLabel("\(title) cover surface")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func messageEditorCard(
        title: String,
        icon: String,
        color: Color,
        text: Binding<String>,
        accessibilityLabel: String,
        onChange: @escaping (String) -> Void
    ) -> some View {
        let count = Self.parseMessages(text.wrappedValue).count
        return SettingsSectionCard(title, footer: "One gentle prompt per line.") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SettingsIconBadge(symbol: icon, color: color, size: 22, isActive: true)
                    Text("\(count) prompts")
                        .scaledFont(size: 11, weight: .semibold, design: .rounded)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.top, 6)

                TextEditor(text: text)
                    .scaledFont(size: 12)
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
                    .accessibilityLabel(accessibilityLabel)
                    .onChange(of: text.wrappedValue) { _, newValue in
                        onChange(newValue)
                    }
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
                        .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                        .foregroundStyle(.white)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .scaledFont(size: 13, weight: .bold)
                            .foregroundStyle(DesignTokens.accentMint)
                            .decorativeAccessibilityHidden()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }
            .selectableTile(isSelected: isSelected, cornerRadius: 12, accentColor: DesignTokens.accentTeal)
        }
        .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
        .previewAnimationGate(forPreview: true, forcePlay: isSelected)
        .accessibilityLabel("\(preset.displayName) animated background")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
