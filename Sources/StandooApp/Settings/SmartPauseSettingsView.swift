import AppKit
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct SmartPauseSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @State private var audioDevices: [AudioInputDeviceInfo] = []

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
                HStack {
                    Toggle("Active calendar events", isOn: $coordinator.settings.pauseDuringCalendarEvents)
                    if coordinator.settings.pauseDuringCalendarEvents && !CalendarMonitor.shared.hasAccess {
                        Button("Grant Calendar Access") {
                            CalendarMonitor.shared.requestAccess { _ in }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section("Microphones Excluded from Meeting Detection") {
                if audioDevices.isEmpty {
                    Text("No audio input devices detected.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(audioDevices) { dev in
                        let isExcluded = coordinator.settings.ignoredMicUIDs.contains(dev.uid)
                        Toggle(dev.name, isOn: Binding(
                            get: { isExcluded },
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
                        .accessibilityHint("Turning this switch on excludes \(dev.name) from meeting detection.")
                    }
                }
            }

            Section("Deep Focus Apps") {
                ForEach($coordinator.settings.deepFocusRules) { $rule in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(rule.appName).font(.body.weight(.medium))
                            Text(rule.bundleIdentifier).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        HiddenLabelPicker("\(rule.appName) trigger mode", selection: $rule.triggerMode) {
                            ForEach(DeepFocusTriggerMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .frame(maxWidth: 210)
                        ScopedRowActionButton(
                            "Delete",
                            accessibilityLabel: "Delete \(rule.appName) Deep Focus rule",
                            role: .destructive
                        ) {
                            let targetID = rule.id
                            coordinator.settings.deepFocusRules.removeAll { $0.id == targetID }
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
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
