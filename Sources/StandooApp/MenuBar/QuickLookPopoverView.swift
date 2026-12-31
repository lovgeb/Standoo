import AppKit
import StandooCore
import SwiftUI

struct QuickLookPopoverView: View {
    let coordinator: AppCoordinator
    @State private var showingCustomBreakPicker = false
    @State private var customMinutes: Int = 5
    @State private var customBreakMessage: String = ""

    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @ObservedObject private var motionPolicy = MotionPolicy.shared

    @ScaledMetric(relativeTo: .body) private var countdownRingSize: CGFloat = 96
    @ScaledMetric(relativeTo: .body) private var scoreRingSize: CGFloat = 72
    @ScaledMetric(relativeTo: .caption) private var statusDotSize: CGFloat = 8

    private var reduceMotion: Bool {
        motionPolicy.shouldReduceMotion(
            environmentReduceMotion: envReduceMotion,
            pauseAnimations: coordinator.settings.pauseAnimations
        )
    }

    var body: some View {
        ScrollView {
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
        }
        .frame(minWidth: 332, idealWidth: 348, maxWidth: 480)
        .background(VisualEffectBlur(material: .popover, blendingMode: .behindWindow))
    }

    private var headerSection: some View {
        HStack {
            HStack(spacing: 7) {
                Circle()
                    .fill(statusColor)
                    .frame(width: statusDotSize, height: statusDotSize)
                    .decorativeAccessibilityHidden()
                Text("Standoo")
                    .font(DesignTokens.Typography.calloutEmphasis)
                Text("· \(headerStatusText)")
                    .font(DesignTokens.Typography.captionEmphasis)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer()

            AccessibleIconButton(
                accessibilityLabel: isPausedOrStopped ? "Resume Standoo" : "Pause Standoo",
                help: isPausedOrStopped ? "Resume" : "Pause",
                minHitTarget: 26
            ) {
                coordinator.togglePauseOrResume()
            } label: {
                Image(systemName: isPausedOrStopped ? "play.fill" : "pause.fill")
                    .font(DesignTokens.Typography.captionEmphasis)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.primary.opacity(0.10)))
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 13))
        }
    }

    private var ringAndScoreSection: some View {
        HStack(spacing: 12) {
            // Countdown Ring Card
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(DesignTokens.controlTrack, lineWidth: 6)
                        .decorativeAccessibilityHidden()
                    Circle()
                        .trim(from: 0, to: CGFloat(sessionProgress))
                        .stroke(
                            DesignTokens.softGradient,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: sessionProgress)
                        .decorativeAccessibilityHidden()
                    VStack(spacing: 1) {
                        Text(TimeFormatting.formatCountdown(coordinator.secondsUntilNextBreak))
                            .font(DesignTokens.Typography.compactCountdown)
                            .monospacedDigit()
                        Text(coordinator.nextBreakKind.displayTitle)
                            .font(DesignTokens.Typography.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(width: countdownRingSize, height: countdownRingSize)

                Text("Focused \(TimeFormatting.formatDurationSummary(coordinator.todayStats.currentSessionSeconds))")
                    .font(DesignTokens.Typography.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .glassCard(cornerRadius: 12, padding: 10)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                "Next break: \(coordinator.nextBreakKind.displayTitle) in "
                    + "\(TimeFormatting.formatDurationSummary(coordinator.secondsUntilNextBreak)), "
                    + "focused \(TimeFormatting.formatDurationSummary(coordinator.todayStats.currentSessionSeconds))"
            )

            // Screen Score Card
            VStack(spacing: 8) {
                let score = coordinator.currentScore
                ZStack {
                    Circle()
                        .stroke(DesignTokens.controlTrack, lineWidth: 6)
                        .decorativeAccessibilityHidden()
                    Circle()
                        .trim(from: 0, to: score.hasActivity ? CGFloat(score.totalScore) / 100.0 : 0)
                        .stroke(
                            score.hasActivity ? DesignTokens.scoreColor(for: score.totalScore) : Color.secondary.opacity(0.25),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .decorativeAccessibilityHidden()
                    VStack(spacing: 0) {
                        Text(score.hasActivity ? "\(score.totalScore)" : "--")
                            .font(DesignTokens.Typography.metricValue)
                            .monospacedDigit()
                        Text("Score")
                            .font(DesignTokens.Typography.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: scoreRingSize, height: scoreRingSize)

                HStack(spacing: 8) {
                    Label("\(coordinator.todayStats.completedBreaks)", systemImage: "checkmark.circle.fill")
                        .font(DesignTokens.Typography.caption2Emphasis)
                        .foregroundStyle(DesignTokens.textTeal)
                    Label("\(coordinator.todayStats.standBreaksCompleted)", systemImage: "figure.stand")
                        .font(DesignTokens.Typography.caption2Emphasis)
                        .foregroundStyle(DesignTokens.textIndigo)
                }
                Text(score.gradeLabel)
                    .font(DesignTokens.Typography.caption2Emphasis)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .glassCard(cornerRadius: 12, padding: 10)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                "Screen Score: "
                    + (coordinator.currentScore.hasActivity
                        ? "\(coordinator.currentScore.totalScore) out of 100, \(coordinator.currentScore.gradeLabel)"
                        : coordinator.currentScore.gradeLabel)
                    + ", \(coordinator.todayStats.completedBreaks) breaks completed, "
                    + "\(coordinator.todayStats.standBreaksCompleted) stand breaks"
            )
        }
    }

    private func naturalBreakUndoBanner(_ decision: NaturalBreakDecision) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.counterclockwise.circle")
                .foregroundStyle(DesignTokens.textMint)
                .decorativeAccessibilityHidden()
            Text(decision.headline)
                .font(DesignTokens.Typography.captionEmphasis)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(decision.undoLabel) {
                coordinator.undoNaturalBreakDecision()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .minimumHitTarget()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textTeal.opacity(0.12)))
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
                .foregroundStyle(DesignTokens.textAmber)
                .decorativeAccessibilityHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text("\(info.plannedBreak.name) waiting")
                    .font(DesignTokens.Typography.captionEmphasis)
                Text(detailText)
                    .font(DesignTokens.Typography.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Now") {
                coordinator.startPlannedBreakNow(info.plannedBreak, remainingSeconds: info.remainingSeconds)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.ctaAmber)
            .controlSize(.small)
            .minimumHitTarget()
            .accessibilityLabel("Start \(info.plannedBreak.name) now")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textAmber.opacity(0.12)))
    }

    private func upcomingPlannedRow(_ item: PlannedBreak) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.icon)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
                .decorativeAccessibilityHidden()
            Text("Next planned: \(item.name) at \(item.formattedTime)")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
                .tint(DesignTokens.ctaTeal)
                .minimumHitTarget()

                Button {
                    coordinator.startStandBreakNow()
                    coordinator.closeQuickLook()
                } label: {
                    Label("Stand", systemImage: "figure.stand")
                }
                .buttonStyle(.bordered)
                .minimumHitTarget()

                Button {
                    coordinator.startLongBreakNow()
                    coordinator.closeQuickLook()
                } label: {
                    Label("Long", systemImage: "leaf.fill")
                }
                .buttonStyle(.bordered)
                .minimumHitTarget()
                .accessibilityLabel("Start Long Break")
            }

            HStack(spacing: 8) {
                Button("+5m") { coordinator.postponeBreak(by: 300) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .minimumHitTarget()
                    .accessibilityLabel("Postpone break by 5 minutes")
                    .disabled(!coordinator.canPostponeToday)
                if coordinator.settings.allowAdvanceSkip {
                    Button("Skip") { coordinator.skipOrAdvanceSkip() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .minimumHitTarget()
                        .accessibilityLabel("Skip next break")
                        .disabled(!coordinator.canAdvanceSkipToday)
                } else {
                    Button("+15m") { coordinator.postponeBreak(by: 900) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .minimumHitTarget()
                        .accessibilityLabel("Postpone break by 15 minutes")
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
                    .minimumHitTarget()
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                }

                AccessibleIconButton(
                    accessibilityLabel: "Custom break timer",
                    help: "Take a break for…",
                    minHitTarget: 24
                ) {
                    showingCustomBreakPicker.toggle()
                } label: {
                    Image(systemName: "timer")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if showingCustomBreakPicker {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Custom:")
                            .font(DesignTokens.Typography.captionEmphasis)
                        Stepper("\(customMinutes) min", value: $customMinutes, in: 1...60)
                            .font(DesignTokens.Typography.caption)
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
                        .tint(DesignTokens.ctaTeal)
                        .controlSize(.small)
                        .minimumHitTarget()
                        .accessibilityLabel("Start \(customMinutes)-minute custom break")
                    }
                    TextField("Optional break message…", text: $customBreakMessage)
                        .textFieldStyle(.roundedBorder)
                        .font(DesignTokens.Typography.caption)
                        .accessibilityLabel("Optional custom break message")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }
        }
    }

    private var footerLinks: some View {
        HStack(spacing: 8) {
            Button {
                coordinator.openSettings(tab: .stats)
                coordinator.closeQuickLook()
            } label: {
                Label("Stats", systemImage: "chart.bar.fill")
                    .font(DesignTokens.Typography.captionEmphasis)
                    .minimumHitTarget()
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                coordinator.restartCycle()
            } label: {
                Label("Restart", systemImage: "arrow.clockwise")
                    .font(DesignTokens.Typography.captionEmphasis)
                    .minimumHitTarget()
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
            .foregroundStyle(.secondary)
            .accessibilityLabel("Restart cycle")

            Spacer()

            Button {
                coordinator.openSettings(tab: .screenBreaks)
                coordinator.closeQuickLook()
            } label: {
                Label("Settings", systemImage: "gearshape.fill")
                    .font(DesignTokens.Typography.captionEmphasis)
                    .minimumHitTarget()
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
            .foregroundStyle(.secondary)

            Spacer()

            Button {
                coordinator.quitApp()
            } label: {
                Label("Quit", systemImage: "power")
                    .font(DesignTokens.Typography.captionEmphasis)
                    .minimumHitTarget()
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
            .foregroundStyle(.secondary)
            .accessibilityLabel("Quit Standoo")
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
        case .running, .preBreakWarning: return DesignTokens.textMint
        case .onBreak: return DesignTokens.textTeal
        case .smartPaused, .holdingForInput: return DesignTokens.textAmber
        case .manualPaused, .stopped, .idleAway, .outsideOfficeHours: return .secondary
        }
    }
}
