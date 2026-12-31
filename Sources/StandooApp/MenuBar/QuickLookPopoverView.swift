import StandooCore
import SwiftUI

struct QuickLookPopoverView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var showingCustomBreakPicker = false
    @State private var customMinutes: Int = 5
    @State private var statusPulse: Bool = false

    private var heroAccent: Color {
        switch coordinator.nextBreakKind {
        case .standUp: return DesignTokens.accentIndigo
        case .long: return DesignTokens.accentTeal
        case .planned: return DesignTokens.accentAmber
        case .short, .custom: return DesignTokens.accentMint
        }
    }

    private var heroSecondary: Color {
        switch coordinator.nextBreakKind {
        case .standUp: return DesignTokens.accentOrchid
        case .long: return DesignTokens.accentMint
        case .planned: return DesignTokens.accentWarmAmber
        case .short, .custom: return DesignTokens.accentTeal
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Subtle spatial ambient wash behind controls
            RadialGradient(
                colors: [
                    heroAccent.opacity(colorScheme == .dark ? 0.18 : 0.12),
                    .clear
                ],
                center: UnitPoint(x: 0.5, y: 0.16),
                startRadius: 10,
                endRadius: 210
            )
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 13) {
                headerSection
                heroCountdownRingCard
                wellnessMicroTriggerBar
                scoreSparklineStrip
                contextBannerSection
                actionsSection
                Divider().opacity(0.35)
                footerLinks
            }
            .padding(16)
        }
        .frame(width: 348)
        .background(popoverBackground)
        .onAppear {
            if !a11y.isReduceMotionEnabled {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    statusPulse = true
                }
            }
        }
    }

    // MARK: - Background

    @ViewBuilder
    private var popoverBackground: some View {
        if a11y.isReduceTransparencyEnabled {
            OpticalCapabilities.opaqueFaceColor(for: colorScheme)
        } else {
            VisualEffectBlur(material: .popover, blendingMode: .behindWindow, state: .active)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                ZStack {
                    if !a11y.isReduceMotionEnabled && isActiveStatus {
                        Circle()
                            .fill(statusColor.opacity(statusPulse ? 0.12 : 0.42))
                            .frame(width: 14, height: 14)
                    }
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7.5, height: 7.5)
                }
                Text("Standoo")
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                Text(coordinator.engineState.statusLabel)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .lineLimit(1)
            }

            Spacer()

            Button {
                coordinator.togglePauseOrResume()
            } label: {
                Image(systemName: isPausedOrStopped ? "play.fill" : "pause.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isPausedOrStopped ? DesignTokens.accentMint : .primary.opacity(0.86))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .overlay(Circle().strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1))
            }
            .buttonStyle(.pressShrink)
            .help(isPausedOrStopped ? "Resume" : "Pause")
        }
    }

    // MARK: - Flagship Hero Countdown Ring

    private var heroCountdownRingCard: some View {
        VStack(spacing: 10) {
            ZStack {
                // Soft luminous radial aura
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [heroAccent.opacity(colorScheme == .dark ? 0.24 : 0.18), .clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 82
                        )
                    )
                    .frame(width: 158, height: 158)
                    .allowsHitTesting(false)

                // Outer track
                Circle()
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 8)
                    .frame(width: 136, height: 136)

                // Luminous progress arc
                Circle()
                    .trim(from: 0, to: CGFloat(sessionProgress))
                    .stroke(
                        LinearGradient(
                            colors: [heroAccent, heroSecondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .frame(width: 136, height: 136)
                    .rotationEffect(.degrees(-90))
                    .shadow(color: heroAccent.opacity(0.45), radius: 7)
                    .animation(a11y.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.45), value: sessionProgress)

                // Center hero telemetry
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: coordinator.nextBreakKind.symbolName)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(heroAccent)
                        Text(coordinator.nextBreakKind.displayTitle)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Text(TimeFormatting.formatCountdown(coordinator.secondsUntilNextBreak))
                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(a11y.isReduceMotionEnabled ? .identity : .numericText(countsDown: true))
                        .animation(a11y.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.2), value: coordinator.secondsUntilNextBreak)

                    Text("Focused \(TimeFormatting.formatDurationSummary(coordinator.todayStats.currentSessionSeconds))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            // Ergonomic cycle dots toward next Stand-Up / Long break
            ergonomicCycleDotsRow
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
        .opticalGlass(.clear, cornerRadius: 16, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: false)
    }

    @ViewBuilder
    private var ergonomicCycleDotsRow: some View {
        let cycleTarget = activeCycleLength
        if cycleTarget > 1 {
            let filled = coordinator.completedBreaksInCycle % cycleTarget
            let label = coordinator.settings.standBreakEnabled ? "Stand-Up Cycle" : "Long Break Cycle"
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    ForEach(0..<cycleTarget, id: \.self) { idx in
                        let isLast = (idx == cycleTarget - 1)
                        let isComplete = (idx < filled)
                        let isCurrent = (idx == filled)
                        Capsule(style: .continuous)
                            .fill(
                                isComplete
                                    ? heroAccent
                                    : (isCurrent ? heroAccent.opacity(0.45) : Color.primary.opacity(0.14))
                            )
                            .frame(width: isLast ? 14 : (isCurrent ? 11 : 7), height: 6)
                            .overlay(
                                isLast
                                    ? Capsule(style: .continuous).strokeBorder(heroSecondary.opacity(0.55), lineWidth: 0.8)
                                    : nil
                            )
                            .animation(a11y.isReduceMotionEnabled ? nil : MotionTokens.settingsGridAndStep, value: filled)
                    }
                }
                Text("\(filled + 1)/\(cycleTarget)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var activeCycleLength: Int {
        if coordinator.settings.standBreakEnabled && coordinator.settings.standBreakEveryNBreaks > 1 {
            return coordinator.settings.standBreakEveryNBreaks
        }
        if coordinator.settings.longBreakEnabled && coordinator.settings.longBreakEveryNBreaks > 1 {
            return coordinator.settings.longBreakEveryNBreaks
        }
        return 0
    }

    // MARK: - Instant One-Click Wellness Micro-Trigger Bar

    private var wellnessMicroTriggerBar: some View {
        HStack(spacing: 6) {
            microTriggerButton(
                title: "Blink",
                icon: "eye",
                tint: DesignTokens.accentMint
            ) {
                coordinator.previewBuiltInWellness(.blink)
            }

            microTriggerButton(
                title: "Posture",
                icon: "arrow.up.and.down.circle",
                tint: DesignTokens.accentOrchid
            ) {
                coordinator.previewBuiltInWellness(.posture)
            }

            microTriggerButton(
                title: "Stand-Up",
                icon: "figure.stand",
                tint: DesignTokens.accentIndigo
            ) {
                coordinator.previewBuiltInWellness(.standUp)
            }
        }
    }

    private func microTriggerButton(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.primary.opacity(0.90))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1))
        }
        .buttonStyle(.pressShrink)
        .help("Trigger \(title) wellness cue now")
    }

    // MARK: - Screen Score Badge + 7-Day Mini Sparkline

    private var scoreSparklineStrip: some View {
        let score = coordinator.currentScore
        let scoreTint = DesignTokens.scoreColor(for: score.totalScore)
        let recentScores = sevenDayScoreValues

        return HStack(spacing: 12) {
            // Compact score ring badge
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.10), lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: CGFloat(score.totalScore) / 100.0)
                    .stroke(scoreTint, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(score.totalScore)")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Screen Score")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    Text(score.gradeLabel)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(scoreTint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule(style: .continuous).fill(scoreTint.opacity(0.14)))
                }
                HStack(spacing: 6) {
                    HStack(spacing: 3.5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentTeal)
                        Text("\(coordinator.todayStats.completedBreaks) taken")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Text("·")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary.opacity(0.6))
                    HStack(spacing: 3.5) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentIndigo)
                        Text("\(coordinator.todayStats.standBreaksCompleted) stand")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 4)

            // 7-day smooth sparkline
            MiniScoreSparkline(values: recentScores, tint: scoreTint)
                .frame(width: 70, height: 28)
                .help("7-day Screen Score trend")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1))
    }

    private var sevenDayScoreValues: [Double] {
        let days = coordinator.recentSevenDaysStats()
        let interval = coordinator.settings.workIntervalMinutes
        let values = days.map {
            Double(ScreenScoreCalculator.calculate(stats: $0, targetIntervalMinutes: interval).totalScore)
        }
        return values.isEmpty ? [Double(coordinator.currentScore.totalScore)] : values
    }

    // MARK: - Context Banners (Undo / Deferred / Upcoming Planned)

    @ViewBuilder
    private var contextBannerSection: some View {
        if let decision = coordinator.lastNaturalBreakDecision {
            naturalBreakUndoBanner(decision)
        }
        if let deferred = coordinator.deferredPlannedBreak {
            deferredPlannedBanner(deferred)
        } else if let upcoming = coordinator.nextUpcomingPlannedBreak {
            upcomingPlannedRow(upcoming)
        }
    }

    private func naturalBreakUndoBanner(_ decision: NaturalBreakDecision) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.counterclockwise.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(DesignTokens.accentMint)
            Text(decision.headline)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
            Spacer()
            Button(decision.undoLabel) {
                coordinator.undoNaturalBreakDecision()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.accentTeal.opacity(0.14)))
    }

    private func deferredPlannedBanner(_ info: DeferredPlannedBreakInfo) -> some View {
        HStack(spacing: 8) {
            Image(systemName: info.plannedBreak.icon)
                .font(.system(size: 12))
                .foregroundStyle(DesignTokens.accentAmber)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(info.plannedBreak.name) waiting")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                Text("Deferred: \(info.reasons.map { $0.displayName }.sorted().joined(separator: ", "))")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Now") {
                coordinator.startPlannedBreakNow(info.plannedBreak, remainingSeconds: info.remainingSeconds)
                coordinator.closeQuickLook()
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.accentAmber)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.accentAmber.opacity(0.14)))
    }

    private func upcomingPlannedRow(_ item: PlannedBreak) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.icon)
                .font(.system(size: 11))
                .foregroundStyle(DesignTokens.accentAmber)
            Text(item.name)
                .font(.system(size: 11, weight: .medium, design: .rounded))
            Spacer()
            Text(item.formattedTime)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme).opacity(0.7)))
    }

    // MARK: - Tactile Action Grid

    private var actionsSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    coordinator.startNextBreakNow()
                    coordinator.closeQuickLook()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eye")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Start Break")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(Color.black.opacity(0.88))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8.5)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(LinearGradient(colors: [DesignTokens.accentMint, DesignTokens.accentTeal], startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                }
                .buttonStyle(.pressShrink)

                Button {
                    coordinator.startStandBreakNow()
                    coordinator.closeQuickLook()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentIndigo)
                        Text("Stand")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8.5)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1))
                }
                .buttonStyle(.pressShrink)
            }

            HStack(spacing: 6) {
                compactActionButton(title: "+5m", disabled: !coordinator.canPostponeToday) {
                    coordinator.postponeBreak(by: 300)
                }

                if coordinator.settings.allowAdvanceSkip {
                    compactActionButton(title: "Skip", disabled: !coordinator.canAdvanceSkipToday) {
                        coordinator.skipOrAdvanceSkip()
                    }
                } else {
                    compactActionButton(title: "+15m", disabled: !coordinator.canPostponeToday) {
                        coordinator.postponeBreak(by: 900)
                    }
                }

                Menu {
                    Button("For 15 minutes") { coordinator.pauseManual(for: 900) }
                    Button("For 30 minutes") { coordinator.pauseManual(for: 1800) }
                    Button("For 1 hour") { coordinator.pauseManual(for: 3600) }
                    Button("For 2 hours") { coordinator.pauseManual(for: 7200) }
                    Divider()
                    Button("Until I resume") { coordinator.pauseManual(for: nil) }
                } label: {
                    HStack(spacing: 3) {
                        Text("Pause")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.8))
                }
                .menuStyle(.borderlessButton)

                Button {
                    withAnimation(a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.15) : MotionTokens.editorOption) {
                        showingCustomBreakPicker.toggle()
                    }
                } label: {
                    Image(systemName: "timer")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(showingCustomBreakPicker ? DesignTokens.accentMint : .primary.opacity(0.85))
                        .frame(width: 30, height: 26)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(showingCustomBreakPicker ? DesignTokens.accentTeal.opacity(0.20) : DesignTokens.subtleSurface(for: colorScheme)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.8))
                }
                .buttonStyle(.pressShrink)
                .help("Take a custom break…")
            }

            if showingCustomBreakPicker {
                HStack(spacing: 8) {
                    Text("Custom")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Stepper("\(customMinutes) min", value: $customMinutes, in: 1...60)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    Spacer()
                    Button("Start") {
                        coordinator.startCustomBreak(seconds: customMinutes * 60, message: nil)
                        showingCustomBreakPicker = false
                        coordinator.closeQuickLook()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.accentTeal)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                .transition(a11y.isReduceMotionEnabled ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private func compactActionButton(title: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.8))
        }
        .buttonStyle(.pressShrink)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
    }

    // MARK: - Footer

    private var footerLinks: some View {
        HStack {
            footerLink(title: "Stats", icon: "chart.bar.fill") {
                coordinator.openSettings(tab: .stats)
                coordinator.closeQuickLook()
            }
            Spacer()
            footerLink(title: "Restart", icon: "arrow.clockwise") {
                coordinator.restartCycle()
            }
            Spacer()
            footerLink(title: "Settings", icon: "gearshape.fill") {
                coordinator.openSettings(tab: .screenBreaks)
                coordinator.closeQuickLook()
            }
        }
    }

    private func footerLink(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule(style: .continuous).fill(Color.clear))
        }
        .buttonStyle(.pressShrink)
    }

    // MARK: - Helpers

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

    private var isActiveStatus: Bool {
        switch coordinator.engineState {
        case .running, .preBreakWarning, .onBreak: return true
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

// MARK: - 7-Day Mini Sparkline

private struct MiniScoreSparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = values.count

            if count <= 1 {
                let val = values.first ?? 100
                let y = h * (1.0 - CGFloat(max(0, min(100, val))) / 100.0)
                Circle()
                    .fill(tint)
                    .frame(width: 5, height: 5)
                    .position(x: w * 0.5, y: max(3, min(h - 3, y)))
            } else {
                let points: [CGPoint] = values.enumerated().map { idx, val in
                    let x = w * CGFloat(idx) / CGFloat(count - 1)
                    let norm = max(0.0, min(100.0, val)) / 100.0
                    let y = (h - 6) * (1.0 - CGFloat(norm)) + 3
                    return CGPoint(x: x, y: y)
                }

                let linePath = smoothedPath(points: points)
                let fillPath = buildFillPath(linePath: linePath, points: points, height: h)

                ZStack {
                    fillPath
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.28), tint.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    linePath
                        .stroke(tint, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    if let last = points.last {
                        Circle()
                            .fill(tint)
                            .frame(width: 5, height: 5)
                            .position(last)
                    }
                }
            }
        }
    }

    private func buildFillPath(linePath: Path, points: [CGPoint], height: CGFloat) -> Path {
        var fill = linePath
        if let last = points.last, let first = points.first {
            fill.addLine(to: CGPoint(x: last.x, y: height))
            fill.addLine(to: CGPoint(x: first.x, y: height))
            fill.closeSubpath()
        }
        return fill
    }

    private func smoothedPath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for i in 1..<points.count {
            let prev = points[i - 1]
            let curr = points[i]
            let midX = (prev.x + curr.x) * 0.5
            path.addCurve(
                to: curr,
                control1: CGPoint(x: midX, y: prev.y),
                control2: CGPoint(x: midX, y: curr.y)
            )
        }
        return path
    }
}
