import StandooCore
import SwiftUI

struct QuickLookPopoverView: View {
    @ObservedObject var coordinator: AppCoordinator
    @State private var showingCustomBreakPicker = false
    @State private var customMinutes: Int = 5
    @State private var customBreakMessage: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            ringAndScoreSection
            if let decision = coordinator.lastNaturalBreakDecision {
                naturalBreakUndoBanner(decision)
            }
            if let deferred = coordinator.deferredPlannedBreak {
                deferredPlannedBanner(deferred)
            } else if let upcoming = coordinator.nextUpcomingPlannedBreak {
                upcomingPlannedRow(upcoming)
            }
            actionsSection
            Divider().opacity(0.45)
            footerLinks
        }
        .padding(16)
        .frame(width: 332)
        .background(VisualEffectBlur(material: .popover, blendingMode: .behindWindow))
    }

    private var headerSection: some View {
        HStack {
            HStack(spacing: 7) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text("Standoo")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Text("· \(headerStatusText)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer()
            Button {
                coordinator.togglePauseOrResume()
            } label: {
                Image(systemName: isPausedOrStopped ? "play.fill" : "pause.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help(isPausedOrStopped ? "Resume" : "Pause")
        }
    }

    private var ringAndScoreSection: some View {
        HStack(spacing: 12) {
            // Countdown Ring Card
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.10), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: CGFloat(sessionProgress))
                        .stroke(
                            DesignTokens.softGradient,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.4), value: sessionProgress)
                    VStack(spacing: 1) {
                        Text(TimeFormatting.formatCountdown(coordinator.secondsUntilNextBreak))
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(coordinator.nextBreakKind.displayTitle)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(width: 96, height: 96)

                Text("Focused \(TimeFormatting.formatDurationSummary(coordinator.todayStats.currentSessionSeconds))")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .glassCard(cornerRadius: 12, padding: 10)

            // Screen Score Card
            VStack(spacing: 8) {
                let score = coordinator.currentScore
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.10), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: score.hasActivity ? CGFloat(score.totalScore) / 100.0 : 0)
                        .stroke(
                            score.hasActivity ? DesignTokens.scoreColor(for: score.totalScore) : Color.secondary.opacity(0.25),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(score.hasActivity ? "\(score.totalScore)" : "--")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("Score")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 72, height: 72)

                HStack(spacing: 8) {
                    Label("\(coordinator.todayStats.completedBreaks)", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.accentTeal)
                    Label("\(coordinator.todayStats.standBreaksCompleted)", systemImage: "figure.stand")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.accentIndigo)
                }
                Text(score.gradeLabel)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .glassCard(cornerRadius: 12, padding: 10)
        }
    }

    private func naturalBreakUndoBanner(_ decision: NaturalBreakDecision) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.counterclockwise.circle")
                .foregroundStyle(DesignTokens.accentMint)
            Text(decision.headline)
                .font(.system(size: 11, weight: .medium))
            Spacer()
            Button(decision.undoLabel) {
                coordinator.undoNaturalBreakDecision()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.accentTeal.opacity(0.12)))
    }

    private func deferredPlannedBanner(_ info: DeferredPlannedBreakInfo) -> some View {
        let detailText: String
        if !info.reasons.isEmpty {
            detailText = "Deferred: \(info.reasons.map { $0.displayName }.sorted().joined(separator: ", "))"
        } else if let cooldown = info.cooldownRemaining, cooldown > 0 {
            detailText = "Resuming in \(cooldown)s"
        } else {
            detailText = "Deferred"
        }

        return HStack(spacing: 8) {
            Image(systemName: info.plannedBreak.icon)
                .foregroundStyle(DesignTokens.accentAmber)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(info.plannedBreak.name) waiting")
                    .font(.system(size: 11, weight: .semibold))
                Text(detailText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Now") {
                coordinator.startPlannedBreakNow(info.plannedBreak, remainingSeconds: info.remainingSeconds)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.accentAmber)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.accentAmber.opacity(0.12)))
    }

    private func upcomingPlannedRow(_ item: PlannedBreak) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.icon)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("Next planned: \(item.name) at \(item.formattedTime)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 6)
    }

    private var actionsSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    coordinator.startNextBreakNow()
                    coordinator.closeQuickLook()
                } label: {
                    Label("Take Break", systemImage: "eye")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.accentTeal)

                Button {
                    coordinator.startStandBreakNow()
                    coordinator.closeQuickLook()
                } label: {
                    Label("Stand", systemImage: "figure.stand")
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 6) {
                Button("+5m") { coordinator.postponeBreak(by: 300) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!coordinator.canPostponeToday)
                if coordinator.settings.allowAdvanceSkip {
                    Button("Skip") { coordinator.skipOrAdvanceSkip() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!coordinator.canAdvanceSkipToday)
                } else {
                    Button("+15m") { coordinator.postponeBreak(by: 900) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!coordinator.canPostponeToday)
                }

                if isPausedOrStopped {
                    Button {
                        coordinator.resumeManual()
                    } label: {
                        Label("Resume", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.accentMint)
                    .controlSize(.small)
                } else {
                    Menu("Pause") {
                        Button("For 15 minutes") { coordinator.pauseManual(for: 900) }
                        Button("For 30 minutes") { coordinator.pauseManual(for: 1800) }
                        Button("For 1 hour") { coordinator.pauseManual(for: 3600) }
                        Button("For 2 hours") { coordinator.pauseManual(for: 7200) }
                        Divider()
                        Button("Until I resume") { coordinator.pauseManual(for: nil) }
                    }
                    .menuStyle(.borderlessButton)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                }

                Button {
                    showingCustomBreakPicker.toggle()
                } label: {
                    Image(systemName: "timer")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Take a break for…")
            }

            if showingCustomBreakPicker {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Custom:")
                            .font(.system(size: 11, weight: .medium))
                        Stepper("\(customMinutes) min", value: $customMinutes, in: 1...60)
                            .font(.system(size: 11))
                        Spacer()
                        Button("Start") {
                            let trimmed = customBreakMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                            coordinator.startCustomBreak(
                                seconds: customMinutes * 60,
                                message: trimmed.isEmpty ? nil : trimmed
                            )
                            customBreakMessage = ""
                            showingCustomBreakPicker = false
                            coordinator.closeQuickLook()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DesignTokens.accentTeal)
                        .controlSize(.mini)
                    }
                    TextField("Optional break message…", text: $customBreakMessage)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }
        }
    }

    private var footerLinks: some View {
        HStack {
            Button {
                coordinator.openSettings(tab: .stats)
                coordinator.closeQuickLook()
            } label: {
                Label("Stats", systemImage: "chart.bar.fill")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                coordinator.restartCycle()
            } label: {
                Label("Restart", systemImage: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                coordinator.openSettings(tab: .screenBreaks)
                coordinator.closeQuickLook()
            } label: {
                Label("Settings", systemImage: "gearshape.fill")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                coordinator.quitApp()
            } label: {
                Label("Quit", systemImage: "power")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }

    private var headerStatusText: String {
        if case .manualPaused(let until) = coordinator.engineState,
           until != nil,
           let remaining = coordinator.manualPauseRemainingSeconds,
           remaining > 0 {
            return "Paused · \(TimeFormatting.formatCountdown(remaining))"
        }
        return coordinator.engineState.statusLabel
    }

    private var sessionProgress: Double {
        let target = Double(max(1, coordinator.settings.workIntervalMinutes * 60))
        let rem = Double(coordinator.secondsUntilNextBreak)
        return min(1.0, max(0.0, 1.0 - rem / target))
    }

    private var isPausedOrStopped: Bool {
        switch coordinator.engineState {
        case .manualPaused, .stopped: return true
        default: return false
        }
    }

    private var statusColor: Color {
        switch coordinator.engineState {
        case .running, .preBreakWarning: return DesignTokens.accentMint
        case .onBreak: return DesignTokens.accentTeal
        case .smartPaused, .holdingForInput: return DesignTokens.accentAmber
        case .manualPaused, .stopped, .idleAway, .outsideOfficeHours: return .secondary
        }
    }
}
