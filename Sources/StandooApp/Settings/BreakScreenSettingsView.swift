import AppKit
import CoreGraphics
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct BreakScreenSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var eyeMessagesText: String = ""
    @State private var standMessagesText: String = ""
    @State private var hasLoadedBuffers = false
    @State private var screenCaptureGranted: Bool = CGPreflightScreenCaptureAccess()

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
                    Text("Split the Screen slides your live desktop apart top & bottom. If Screen Recording permission isn't granted, Standoo smoothly uses your blurred wallpaper instead.")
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
                        Text("Custom Image…").tag("custom")
                    }

                    if case .animated(let preset) = coordinator.settings.coverBackground {
                        AnimatedBackgroundView(preset: preset)
                            .frame(height: 110)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    Slider(value: $coordinator.settings.blurIntensity, in: 0.1...1.0) {
                        Text("Blur Intensity")
                    }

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
                .tint(DesignTokens.accentTeal)
            }

            Section("Overlay Elements") {
                Toggle("Show current clock time", isOn: $coordinator.settings.showClockDuringBreak)
                Toggle("Show motivational message", isOn: $coordinator.settings.showMotivationalMessage)
                Toggle("Show breathing ring animation", isOn: $coordinator.settings.showBreathingRing)
                Toggle("Show minimal countdown on secondary displays", isOn: $coordinator.settings.showSecondaryScreenTimer)
            }

            Section("Eye Break Messages (one per line)") {
                TextEditor(text: $eyeMessagesText)
                    .frame(height: 82)
                    .font(.caption)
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
                    .frame(height: 82)
                    .font(.caption)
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
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenCaptureGranted = CGPreflightScreenCaptureAccess()
        }
    }

    private static func parseMessages(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var screenRecordingPermissionCard: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: screenCaptureGranted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.system(size: 18))
                .foregroundStyle(screenCaptureGranted ? DesignTokens.accentMint : DesignTokens.accentAmber)

            VStack(alignment: .leading, spacing: 2) {
                Text(screenCaptureGranted ? "Screen Recording Granted" : "Screen Recording Permission Optional")
                    .font(.subheadline.weight(.semibold))
                Text(
                    screenCaptureGranted
                        ? "Live Retina desktop curtains are active on all displays."
                        : "Grant access to split your live desktop. macOS may require relaunching Standoo after enabling."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if !screenCaptureGranted {
                Button("Request Access") {
                    let granted = CGRequestScreenCaptureAccess()
                    screenCaptureGranted = granted || CGPreflightScreenCaptureAccess()
                    if !screenCaptureGranted,
                       let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                        NSWorkspace.shared.open(url)
                    }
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
            pickCustomImage()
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
