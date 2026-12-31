import AppKit
import CoreGraphics
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct BreakScreenSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var permissions: SystemPermissionsManager
    @State private var eyeMessagesText: String = ""
    @State private var standMessagesText: String = ""
    @State private var hasLoadedBuffers = false

    init(coordinator: AppCoordinator) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self._permissions = ObservedObject(wrappedValue: coordinator.permissions)
    }

    var body: some View {
        Form {
            Section("Break Style") {
                Picker("Style", selection: $coordinator.settings.breakScreenStyle) {
                    ForEach(BreakScreenStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                if coordinator.settings.breakScreenStyle == .splitScreen {
                    Text(
                        "Split the Screen slides your live desktop apart top & bottom. "
                            + "If Screen Recording permission isn't granted, Standoo smoothly uses your blurred wallpaper instead."
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    screenRecordingPermissionCard

                    Picker("Middle Texture", selection: $coordinator.settings.splitTexture) {
                        ForEach(SplitTexturePreset.allCases) { texture in
                            Text(texture.displayName).tag(texture)
                        }
                    }
                    SplitTextureSurfaceView(texture: coordinator.settings.splitTexture)
                        .frame(height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .decorativeAccessibilityHidden()
                } else {
                    Picker("Background", selection: Binding(
                        get: { backgroundSelectionKey },
                        set: { applyBackgroundSelection($0) }
                    )) {
                        Text("Desktop Blur").tag("blur")
                        Text("Wallpaper").tag("wallpaper")
                        ForEach(AnimatedBackgroundPreset.allCases) { preset in
                            Text("Animated · \(preset.displayName)").tag("anim.\(preset.rawValue)")
                        }
                        Text("Custom Image").tag("custom")
                    }

                    if case .animated(let preset) = coordinator.settings.coverBackground {
                        AnimatedBackgroundView(
                            preset: preset,
                            isPaused: $coordinator.settings.pauseAnimations,
                            showsPauseControl: true
                        )
                        .frame(height: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    if case .customImage(let path) = coordinator.settings.coverBackground {
                        HStack {
                            Text("Selected Image")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(path.isEmpty ? "No image selected" : URL(fileURLWithPath: path).lastPathComponent)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(path.isEmpty ? .secondary : .primary)
                        }
                    }

                    Slider(value: $coordinator.settings.blurIntensity, in: 0.1...1.0) {
                        Text("Blur Intensity")
                    }
                    .accessibilityValue("\(Int(coordinator.settings.blurIntensity * 100)) percent")

                    Button("Choose Custom Image…") {
                        pickCustomImage()
                    }
                }

                Button {
                    coordinator.previewBreakScreen()
                } label: {
                    Label("Preview Break Screen (8s)", systemImage: "play.rectangle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.ctaTeal)
            }

            Section("Overlay Elements & Motion") {
                Toggle("Show current clock time", isOn: $coordinator.settings.showClockDuringBreak)
                Toggle("Show motivational message", isOn: $coordinator.settings.showMotivationalMessage)
                Toggle("Show breathing ring animation", isOn: $coordinator.settings.showBreathingRing)
                Toggle("Show minimal countdown on secondary displays", isOn: $coordinator.settings.showSecondaryScreenTimer)
                Toggle("Pause Animations", isOn: $coordinator.settings.pauseAnimations)
            }

            Section("Eye Break Messages (one per line)") {
                TextEditor(text: $eyeMessagesText)
                    .frame(minHeight: 82)
                    .font(.caption)
                    .accessibilityLabel("Eye break messages, one per line")
                    .onChange(of: eyeMessagesText) { _, newText in
                        guard hasLoadedBuffers else { return }
                        let parsed = Self.parseMessages(newText)
                        if coordinator.settings.customBreakMessages != parsed {
                            coordinator.settings.customBreakMessages = parsed
                        }
                    }
            }

            Section("Stand-Up Break Messages (one per line)") {
                TextEditor(text: $standMessagesText)
                    .frame(minHeight: 82)
                    .font(.caption)
                    .accessibilityLabel("Stand-up break messages, one per line")
                    .onChange(of: standMessagesText) { _, newText in
                        guard hasLoadedBuffers else { return }
                        let parsed = Self.parseMessages(newText)
                        if coordinator.settings.standBreakMessages != parsed {
                            coordinator.settings.standBreakMessages = parsed
                        }
                    }
            }
        }
        .formStyle(.grouped)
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

    private static func parseMessages(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var screenRecordingPermissionCard: some View {
        let granted = permissions.screenRecordingGranted
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: granted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 18))
                .foregroundStyle(granted ? DesignTokens.accentMint : DesignTokens.accentAmber)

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
                .fill(Color.primary.opacity(0.05))
        )
    }

    private var backgroundSelectionKey: String {
        switch coordinator.settings.coverBackground {
        case .desktopBlur: return "blur"
        case .wallpaper: return "wallpaper"
        case .animated(let preset): return "anim.\(preset.rawValue)"
        case .customImage: return "custom"
        }
    }

    private func applyBackgroundSelection(_ key: String) {
        if key == "blur" {
            coordinator.settings.coverBackground = .desktopBlur
        } else if key == "wallpaper" {
            coordinator.settings.coverBackground = .wallpaper
        } else if key.hasPrefix("anim."),
                  let preset = AnimatedBackgroundPreset(rawValue: String(key.dropFirst(5))) {
            coordinator.settings.coverBackground = .animated(preset)
        } else if key == "custom" {
            if case .customImage = coordinator.settings.coverBackground {
                return
            }
            coordinator.settings.coverBackground = .customImage(path: "")
        }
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
