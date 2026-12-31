import AppKit
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct BreakScreenSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator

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
                TextEditor(text: Binding(
                    get: { coordinator.settings.customBreakMessages.joined(separator: "\n") },
                    set: { coordinator.settings.customBreakMessages = $0.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
                ))
                .frame(minHeight: 82)
                .font(.caption)
                .accessibilityLabel("Eye break messages, one per line")
            }

            Section("Stand-Up Break Messages (one per line)") {
                TextEditor(text: Binding(
                    get: { coordinator.settings.standBreakMessages.joined(separator: "\n") },
                    set: { coordinator.settings.standBreakMessages = $0.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
                ))
                .frame(minHeight: 82)
                .font(.caption)
                .accessibilityLabel("Stand-up break messages, one per line")
            }
        }
        .formStyle(.grouped)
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
