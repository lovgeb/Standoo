import AppKit
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum SoundLibraryImportPanel {
    static var allowedContentTypes: [UTType] {
        var types: [UTType] = [.mpeg4Audio, .mp3, .wav, .aiff]
        if let caf = UTType(filenameExtension: "caf") {
            types.append(caf)
        }
        return types
    }

    static func presentImportPanel(
        library: CustomSoundLibraryManager = .shared,
        onImported: @escaping (CustomSoundItem) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = "Import Custom Sound"
        panel.message = "Choose a short audio file (m4a, mp3, wav, aiff, or caf, up to 15 seconds)."
        panel.prompt = "Import"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = allowedContentTypes

        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let imported = try? library.importAudioFile(from: url) {
            onImported(imported)
        }
    }
}

/// Reusable sound picker menu listing built-in chimes alongside imported custom audio clips
/// plus an inline "Import Sound..." action.
struct SoundChoiceMenuPicker: View {
    let title: String
    @Binding var selection: SoundChoice
    var library: CustomSoundLibraryManager = .shared
    var minWidth: CGFloat? = 158
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let currentLabel = library.displayName(for: selection)

        Menu {
            ForEach(SoundChoice.builtInCases) { sound in
                Button {
                    selection = sound
                } label: {
                    if selection == sound {
                        Label(sound.displayName, systemImage: "checkmark")
                    } else {
                        Text(sound.displayName)
                    }
                }
            }

            if !library.items.isEmpty {
                Divider()
                ForEach(library.items) { item in
                    let customChoice = SoundChoice.custom(id: item.id)
                    Button {
                        selection = customChoice
                    } label: {
                        if selection == customChoice {
                            Label(item.displayName, systemImage: "checkmark")
                        } else {
                            Text(item.displayName)
                        }
                    }
                }
            }

            Divider()
            Button {
                SoundLibraryImportPanel.presentImportPanel(library: library) { imported in
                    selection = .custom(id: imported.id)
                }
            } label: {
                Label("Import Sound…", systemImage: "plus.circle")
            }
        } label: {
            HStack(spacing: 6) {
                Text(currentLabel)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if minWidth != nil {
                    Spacer(minLength: 4)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .frame(minWidth: minWidth)
            .background {
                Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: minWidth == nil, vertical: true)
        .accessibilityLabel("\(title): \(currentLabel)")
    }
}

struct CustomSoundLibrarySection: View {
    var library: CustomSoundLibraryManager = .shared
    let previewVolume: Double
    private let a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SettingsSectionCard(
            "Custom Sound Library",
            footer: "Imported clips (m4a, mp3, wav, aiff, caf · max 15s) are copied into Standoo's local library "
                + "so playback keeps working even if the original file is moved or deleted.",
            headerTrailing: {
                Button {
                    SoundLibraryImportPanel.presentImportPanel(library: library) { _ in }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("Import Sound…")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(DesignTokens.accentTeal)
                }
                .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
            },
            content: {
                VStack(alignment: .leading, spacing: 8) {
                    if let errorMessage = library.lastImportError {
                        InlineValidationMessage(message: errorMessage)
                            .padding(.top, 4)
                    }

                    if library.items.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "waveform.badge.plus")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DesignTokens.accentTeal)
                                .decorativeAccessibilityHidden()
                            Text("No custom sounds imported yet. Import a chime to use it in break and wellness pickers.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    } else {
                        ForEach(Array(library.items.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 { SettingsRowDivider() }
                            HStack(spacing: 10) {
                                SettingsIconBadge(
                                    symbol: "waveform",
                                    color: DesignTokens.accentTeal,
                                    size: 26,
                                    isActive: true
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                    Text(formatDuration(item.durationSeconds))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)

                                AccessibleIconButton(
                                    accessibilityLabel: "Preview \(item.displayName)",
                                    help: "Preview \(item.displayName)",
                                    minHitTarget: 24
                                ) {
                                    SoundEngine.shared.play(.custom(id: item.id), volume: previewVolume)
                                } label: {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(DesignTokens.accentTeal)
                                        .frame(width: 28, height: 24)
                                        .background {
                                            Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.14))
                                        }
                                }
                                .buttonStyle(.pressShrink(scale: 0.90, reduceMotion: a11y.isReduceMotionEnabled))

                                AccessibleIconButton(
                                    accessibilityLabel: "Remove \(item.displayName)",
                                    help: "Remove \(item.displayName) from library",
                                    minHitTarget: 24
                                ) {
                                    library.remove(id: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
            }
        )
    }

    private func formatDuration(_ seconds: Double) -> String {
        if seconds <= 0 { return "Custom clip" }
        return String(format: "%.1fs", seconds)
    }
}
