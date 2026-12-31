import AppKit
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct SmartPauseSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var permissions: SystemPermissionsManager
    @State private var audioDevices: [AudioInputDeviceInfo] = []

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.permissions = coordinator.permissions
    }

    var body: some View {
        Form {
            Section("Input & Flow Protection") {
                Toggle("Hold off breaks while typing, dragging, or dictating", isOn: $coordinator.settings.holdWhileTypingOrDragging)
                Stepper("Cooldown delay after activity ends: \(coordinator.settings.smartPauseCooldownSeconds)s",
                        value: $coordinator.settings.smartPauseCooldownSeconds, in: 0...300, step: 15)
            }

            Section("High-Engagement Activities") {
                Toggle("Meetings & calls (mic / camera)", isOn: $coordinator.settings.pauseDuringMeetings)
                if coordinator.settings.pauseDuringMeetings {
                    Toggle("Also pause when camera alone is active", isOn: $coordinator.settings.pauseOnCameraOnly)
                }

                Toggle("Video playback", isOn: $coordinator.settings.pauseDuringVideo)
                if coordinator.settings.pauseDuringVideo {
                    Picker("Video detection scope", selection: $coordinator.settings.videoDetectionMode) {
                        ForEach(VideoDetectionMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                }

                Toggle("Screen recording & sharing", isOn: $coordinator.settings.pauseDuringScreenRecording)
                Toggle("Fullscreen games", isOn: $coordinator.settings.pauseDuringFullscreenGames)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Toggle("Active calendar events", isOn: $coordinator.settings.pauseDuringCalendarEvents)
                        if coordinator.settings.pauseDuringCalendarEvents {
                            switch permissions.calendarState {
                            case .granted:
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(DesignTokens.accentMint)
                                    .help("Calendar access granted")
                            case .notDetermined:
                                Button("Grant Calendar Access") {
                                    permissions.requestCalendarAccess()
                                }
                                .controlSize(.small)
                            case .denied, .restricted:
                                Button("Open Calendar Settings") {
                                    permissions.openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                    if coordinator.settings.pauseDuringCalendarEvents && (permissions.calendarState == .denied || permissions.calendarState == .restricted) {
                        Text("Calendar access is denied in System Settings. Enable Standoo under Privacy & Security → Calendars, then return to Standoo.")
                            .font(.caption)
                            .foregroundStyle(DesignTokens.accentAmber)
                    }
                }
            }

            Section("Microphones Excluded from Meeting Detection") {
                Text("Enabled microphones are excluded and will not trigger meeting detection.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if audioDevices.isEmpty {
                    Text("No audio input devices detected.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(audioDevices) { dev in
                        Toggle(dev.name, isOn: Binding(
                            get: { coordinator.settings.ignoredMicUIDs.contains(dev.uid) },
                            set: { excluded in
                                if excluded {
                                    if !coordinator.settings.ignoredMicUIDs.contains(dev.uid) {
                                        coordinator.settings.ignoredMicUIDs.append(dev.uid)
                                    }
                                } else {
                                    coordinator.settings.ignoredMicUIDs.removeAll { $0 == dev.uid }
                                }
                            }
                        ))
                    }
                }
            }

            Section("Deep Focus Apps") {
                ForEach($coordinator.settings.deepFocusRules) { $rule in
                    let ruleID = rule.id
                    HStack {
                        VStack(alignment: .leading) {
                            Text(rule.appName).font(.body.weight(.medium))
                            Text(rule.bundleIdentifier).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $rule.triggerMode) {
                            ForEach(DeepFocusTriggerMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 210)
                        Button(role: .destructive) {
                            coordinator.settings.deepFocusRules.removeAll { $0.id == ruleID }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove Deep Focus App")
                    }
                    .contextMenu {
                        Button("Delete", role: .destructive) {
                            coordinator.settings.deepFocusRules.removeAll { $0.id == ruleID }
                        }
                    }
                }
                .onDelete { offsets in
                    coordinator.settings.deepFocusRules.remove(atOffsets: offsets)
                }

                Button {
                    pickApp { bundleID, name in
                        if !coordinator.settings.deepFocusRules.contains(where: { $0.bundleIdentifier == bundleID }) {
                            coordinator.settings.deepFocusRules.append(DeepFocusAppRule(bundleIdentifier: bundleID, appName: name))
                        }
                    }
                } label: {
                    Label("Add Deep Focus App…", systemImage: "plus")
                }
            }

            Section("Idle & Natural Break Handling") {
                Stepper("Pause timer when idle for: \(coordinator.settings.idlePauseThresholdSeconds)s",
                        value: $coordinator.settings.idlePauseThresholdSeconds, in: 30...300, step: 15)
                Stepper("Classify as natural break after: \(coordinator.settings.naturalBreakIdleThresholdSeconds / 60)m",
                        value: Binding(
                            get: { max(1, coordinator.settings.naturalBreakIdleThresholdSeconds / 60) },
                            set: { coordinator.settings.naturalBreakIdleThresholdSeconds = $0 * 60 }
                        ), in: 1...30)
                Stepper("Auto-restart session after: \(coordinator.settings.naturalBreakRestartThresholdSeconds / 60)m away",
                        value: Binding(
                            get: { max(2, coordinator.settings.naturalBreakRestartThresholdSeconds / 60) },
                            set: { coordinator.settings.naturalBreakRestartThresholdSeconds = $0 * 60 }
                        ), in: 2...60)
                Toggle("Show non-blocking undo toast on return from idle", isOn: $coordinator.settings.showNaturalBreakToast)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            audioDevices = MeetingMonitor.shared.listAudioInputDevices()
            permissions.refreshSyncStatuses()
        }
    }

    private func pickApp(onPicked: (String, String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK,
           let url = panel.url,
           let bundle = Bundle(url: url),
           let bid = bundle.bundleIdentifier {
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            onPicked(bid, name)
        }
    }
}
