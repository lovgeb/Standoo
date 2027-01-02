import AppKit
import StandooCore
import SwiftUI

struct QuickLookPopoverView: View {
    let coordinator: AppCoordinator
    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    @State private var showingCustomBreakPicker = false
    @State private var customMinutes: Int = 5
    @State private var customBreakMessage: String = ""
    @State private var statusPulse: Bool = false
    @State private var confirmingRestart = false
    @State private var scoreCache = SevenDayScoreCache()

    private var presentation: TimerPresentationModel {
        coordinator.timerPresentation()
    }

    private var reduceMotion: Bool {
        motionPolicy.shouldReduceMotion(
            environmentReduceMotion: envReduceMotion || a11y.isReduceMotionEnabled,
            pauseAnimations: coordinator.settings.pauseAnimations
        )
    }

    private var activeBreakKind: BreakKind {
        if case .onBreak(let session) = coordinator.engineState {
            return session.kind
        }
        return coordinator.nextBreakKind
    }

    private var heroAccent: Color {
        if presentation.isMutedRing {
            if presentation.visualTone == .smartPaused {
                return DesignTokens.accentAmber.opacity(0.75)
            }
            return Color.secondary.opacity(0.62)
        }
        switch activeBreakKind {
        case .standUp: return DesignTokens.accentIndigo
        case .long: return DesignTokens.accentTeal
        case .planned: return DesignTokens.accentAmber
        case .short, .custom: return DesignTokens.accentMint
        }
    }

    private var heroSecondary: Color {
        if presentation.isMutedRing {
            if presentation.visualTone == .smartPaused {
                return DesignTokens.accentWarmAmber.opacity(0.55)
            }
            return Color.secondary.opacity(0.42)
        }
        switch activeBreakKind {
        case .standUp: return DesignTokens.accentOrchid
        case .long: return DesignTokens.accentMint
        case .planned: return DesignTokens.accentWarmAmber
        case .short, .custom: return DesignTokens.accentTeal
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            RadialGradient(
                colors: [
                    heroAccent.opacity(
                        presentation.isMutedRing
                            ? (colorScheme == .dark ? 0.08 : 0.05)
                            : (colorScheme == .dark ? 0.18 : 0.12)
                    ),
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
        .frame(minWidth: 332, idealWidth: 348, maxWidth: 420)
        .background(popoverBackground)
        .onAppear {
            confirmingRestart = false
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    statusPulse = true
                }
            }
        }
        .onDisappear {
            confirmingRestart = false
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
        let model = presentation
        return HStack(spacing: 8) {
            HStack(spacing: 7) {
                ZStack {
                    if !reduceMotion && model.isActivePulse {
                        Circle()
                            .fill(statusColor(for: model.visualTone).opacity(statusPulse ? 0.12 : 0.42))
                            .frame(width: 14, height: 14)
                    }
                    Circle()
                        .fill(statusColor(for: model.visualTone))
                        .frame(width: 7.5, height: 7.5)
                        .decorativeAccessibilityHidden()
                }
                Text("Standoo")
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                Text(model.headerStatusText)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(0.76))
                    .monospacedDigit()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer()

            AccessibleIconButton(
                accessibilityLabel: confirmingRestart ? "Cancel restart cycle" : "Restart focus cycle",
                help: model.canRestartCycle
                    ? (confirmingRestart ? "Cancel cycle restart" : "Restart current focus cycle")
                    : "Restart unavailable while stopped or on a break",
                minHitTarget: 28
            ) {
                withAnimation(reduceMotion ? nil : MotionTokens.editorOption) {
                    confirmingRestart.toggle()
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(confirmingRestart ? DesignTokens.accentAmber : Color.primary.opacity(0.78))
                    .frame(width: 28, height: 28)
                    .background(
                        Circle().fill(
                            confirmingRestart
                                ? DesignTokens.accentAmber.opacity(0.18)
                                : DesignTokens.subtleSurface(for: colorScheme)
                        )
                    )
                    .overlay(Circle().strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1))
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 14))
            .disabled(!model.canRestartCycle)
            .opacity(model.canRestartCycle ? 1.0 : 0.42)
        }
    }

    // MARK: - Flagship Hero Countdown Ring

    private var heroCountdownRingCard: some View {
        let model = presentation
        return VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                heroAccent.opacity(
                                    model.isMutedRing
                                        ? (colorScheme == .dark ? 0.10 : 0.06)
                                        : (colorScheme == .dark ? 0.24 : 0.18)
                                ),
                                .clear
                            ],
                            center: .center,
                            startRadius: 20,
                            endRadius: 82
                        )
                    )
                    .frame(width: 158, height: 158)
                    .allowsHitTesting(false)

                Circle()
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 8)
                    .frame(width: 136, height: 136)
                    .decorativeAccessibilityHidden()

                Circle()
                    .trim(from: 0, to: CGFloat(model.ringProgress))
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
                    .shadow(color: model.isMutedRing ? .clear : heroAccent.opacity(0.45), radius: 7)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: model.ringProgress)
                    .decorativeAccessibilityHidden()

                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: model.heroSymbolName)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(heroAccent)
                            .decorativeAccessibilityHidden()
                        Text(model.heroTitle)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.primary.opacity(model.isMutedRing ? 0.64 : 0.76))
                            .lineLimit(1)
                    }

                    // Crisp identity transition eliminates ghosted/double-exposed digits mid-tick
                    Text(model.primaryReadout)
                        .font(.system(size: model.primaryReadout.count > 6 ? 22 : 32, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(model.isMutedRing ? Color.primary.opacity(0.72) : Color.primary)
                        .contentTransition(.identity)
                        .animation(nil, value: model.primaryReadout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text(model.subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(model.isMutedRing ? 0.60 : 0.72))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 14)
            }

            ergonomicCycleDotsRow
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
        .opticalGlass(.clear, cornerRadius: 16, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.heroAccessibilityLabel)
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
                    .foregroundStyle(Color.primary.opacity(0.76))
                HStack(spacing: 5) {
                    ForEach(0..<cycleTarget, id: \.self) { idx in
                        let isLast = (idx == cycleTarget - 1)
                        let isComplete = (idx < filled)
                        let isCurrent = (idx == filled)
                        Capsule(style: .continuous)
                            .fill(
                                isComplete
                                    ? heroAccent
                                    : (isCurrent ? heroAccent.opacity(0.45) : Color.primary.opacity(0.18))
                            )
                            .frame(width: isLast ? 14 : (isCurrent ? 11 : 7), height: 6)
                            .overlay(
                                isLast
                                    ? Capsule(style: .continuous).strokeBorder(heroSecondary.opacity(0.55), lineWidth: 0.8)
                                    : nil
                            )
                            .animation(reduceMotion ? nil : MotionTokens.settingsGridAndStep, value: filled)
                    }
                }
                Text("\(filled + 1)/\(cycleTarget)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.primary.opacity(0.78))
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

    // MARK: - Instant One-Click Wellness Cue Preview Bar

    @ViewBuilder
    private var wellnessMicroTriggerBar: some View {
        let wellness = coordinator.settings.wellness
        let hasAnyBuiltIn = wellness.blink.isEnabled || wellness.posture.isEnabled || wellness.standUp.isEnabled
        if hasAnyBuiltIn {
            VStack(alignment: .leading, spacing: 5) {
                Text("WELLNESS CUE PREVIEWS")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(Color.primary.opacity(0.52))
                HStack(spacing: 6) {
                    if wellness.blink.isEnabled {
                        microTriggerButton(title: "Blink Cue", icon: "eye", tint: DesignTokens.textTeal) {
                            coordinator.previewBuiltInWellness(.blink)
                        }
                    }
                    if wellness.posture.isEnabled {
                        microTriggerButton(title: "Posture", icon: "arrow.up.and.down.circle", tint: DesignTokens.accentOrchid) {
                            coordinator.previewBuiltInWellness(.posture)
                        }
                    }
                    if wellness.standUp.isEnabled {
                        microTriggerButton(title: "Stand Cue", icon: "figure.walk", tint: Color.primary.opacity(0.72)) {
                            coordinator.previewBuiltInWellness(.standUp)
                        }
                    }
                }
            }
        }
    }

    private func microTriggerButton(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(tint)
                    .decorativeAccessibilityHidden()
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(0.84))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(DesignTokens.subtleSurface(for: colorScheme).opacity(0.75))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme).opacity(0.85), lineWidth: 0.8)
            )
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 14))
        .help("Preview \(title) on screen without starting a full break")
        .accessibilityLabel("Preview \(title)")
    }

    // MARK: - Screen Score Badge + 7-Day Mini Sparkline

    private var scoreSparklineStrip: some View {
        let score = coordinator.currentScore
        let scoreTint = score.hasActivity ? DesignTokens.scoreColor(for: score.totalScore) : Color.secondary
        let recentScores = sevenDayScoreValues

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.12), lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: score.hasActivity ? CGFloat(score.totalScore) / 100.0 : 0)
                    .stroke(scoreTint, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(score.hasActivity ? "\(score.totalScore)" : "--")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 42, height: 42)
            .decorativeAccessibilityHidden()

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Screen Score")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    Text(score.gradeLabel)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(scoreTint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(colorScheme == .dark ? Color.black.opacity(0.28) : Color.white.opacity(0.85))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(scoreTint.opacity(0.45), lineWidth: 0.75)
                        )
                }
                HStack(spacing: 6) {
                    HStack(spacing: 3.5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(DesignTokens.textTeal)
                            .decorativeAccessibilityHidden()
                        Text("\(coordinator.todayCompletedBreaks) taken")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.primary.opacity(0.76))
                    }
                    Text("·")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.primary.opacity(0.55))
                    HStack(spacing: 3.5) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(DesignTokens.textIndigo)
                            .decorativeAccessibilityHidden()
                        Text("\(coordinator.todayStandBreaksCompleted) stand")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.primary.opacity(0.76))
                    }
                }
            }

            Spacer(minLength: 4)

            MiniScoreSparkline(values: recentScores, tint: scoreTint)
                .frame(width: 70, height: 28)
                .help("7-day Screen Score trend")
                .decorativeAccessibilityHidden()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Screen Score: "
                + (score.hasActivity ? "\(score.totalScore) out of 100, \(score.gradeLabel)" : score.gradeLabel)
                + ", \(coordinator.todayCompletedBreaks) breaks taken, "
                + "\(coordinator.todayStandBreaksCompleted) stand breaks"
        )
    }

    private var sevenDayScoreValues: [Double] {
        let entries = scoreCache.scores(
            recentStats: coordinator.cachedRecentStats,
            recentStatsRevision: coordinator.recentStatsRevision,
            todayDateKey: coordinator.todayDateKey,
            todayScore: coordinator.currentScore.totalScore,
            targetIntervalMinutes: coordinator.settings.workIntervalMinutes
        )
        let values = entries.map { Double($0.totalScore) }
        return values.isEmpty ? [Double(coordinator.currentScore.totalScore)] : values
    }

    // MARK: - Context Banners (Timer Status / Restart Confirm / Undo / Deferred / Upcoming Planned)

    @ViewBuilder
    private var contextBannerSection: some View {
        if let banner = presentation.contextBanner {
            timerStatusBanner(banner)
        }
        if confirmingRestart {
            restartConfirmationBanner
        }
        if let updateVersion = coordinator.updater.availableUpdateVersion {
            updateAvailableBanner(version: updateVersion)
        }
        if let decision = coordinator.lastNaturalBreakDecision {
            naturalBreakUndoBanner(decision)
        }
        if let deferred = coordinator.deferredPlannedBreak {
            deferredPlannedBanner(deferred)
        } else if let upcoming = coordinator.nextUpcomingPlannedBreak {
            upcomingPlannedRow(upcoming)
        }
    }

    private func timerStatusBanner(_ banner: TimerPresentationModel.ContextBanner) -> some View {
        let tint: Color = banner.tone == .smartPaused ? DesignTokens.textAmber : Color.secondary
        let primaryExclusion = banner.attributions.first(where: { $0.exclusionAction != nil })?.exclusionAction
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: banner.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.top, 1)
                    .decorativeAccessibilityHidden()
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(banner.title)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                    Text(banner.detail)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.primary.opacity(0.76))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(banner.title): \(banner.detail)")

            if banner.tone == .smartPaused {
                HStack(spacing: 6) {
                    if let exclusion = primaryExclusion {
                        Button(exclusion.buttonTitle) {
                            coordinator.applySmartPauseExclusion(exclusion)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .minimumHitTarget()
                        .accessibilityLabel(exclusion.buttonTitle)
                    }
                    Button("Resume") {
                        coordinator.overrideSmartPause()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .minimumHitTarget()
                    .accessibilityLabel("Resume timer and override Smart Pause")

                    Spacer(minLength: 0)

                    Button("Settings") {
                        coordinator.openSettings(tab: .smartPause)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(DesignTokens.textTeal)
                    .minimumHitTarget()
                    .accessibilityLabel("Open Smart Pause settings")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    banner.tone == .smartPaused
                        ? DesignTokens.textAmber.opacity(0.14)
                        : DesignTokens.subtleSurface(for: colorScheme)
                )
        )
    }

    private var restartConfirmationBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.clockwise.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(DesignTokens.textAmber)
                .decorativeAccessibilityHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text("Restart focus cycle?")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                Text("Resets cycle progress and wellness timers.")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.primary.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Cancel") {
                withAnimation(reduceMotion ? nil : MotionTokens.editorOption) {
                    confirmingRestart = false
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .minimumHitTarget()
            Button("Restart") {
                confirmingRestart = false
                coordinator.restartCycle()
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.ctaAmber)
            .controlSize(.small)
            .minimumHitTarget()
            .accessibilityLabel("Confirm restart focus cycle")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textAmber.opacity(0.14)))
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
    }

    private func updateAvailableBanner(version: SemanticVersion) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(DesignTokens.textTeal)
                .decorativeAccessibilityHidden()
            Text("Standoo v\(version.description) available")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Download") {
                coordinator.updater.openAvailableUpdate()
                coordinator.closeQuickLook()
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.ctaTeal)
            .controlSize(.small)
            .minimumHitTarget()
            .accessibilityLabel("Download Standoo version \(version.description)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textTeal.opacity(0.14)))
    }

    private func naturalBreakUndoBanner(_ decision: NaturalBreakDecision) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.counterclockwise.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(DesignTokens.textMint)
                .decorativeAccessibilityHidden()
            Text(decision.headline)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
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
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textTeal.opacity(0.14)))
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
                .font(.system(size: 12))
                .foregroundStyle(DesignTokens.textAmber)
                .decorativeAccessibilityHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text("\(info.plannedBreak.name) waiting")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                Text(detailText)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.primary.opacity(0.76))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Now") {
                coordinator.startPlannedBreakNow(info.plannedBreak, remainingSeconds: info.remainingSeconds)
                coordinator.closeQuickLook()
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.ctaAmber)
            .controlSize(.small)
            .minimumHitTarget()
            .accessibilityLabel("Start \(info.plannedBreak.name) now")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textAmber.opacity(0.14)))
    }

    private func upcomingPlannedRow(_ item: PlannedBreak) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.icon)
                .font(.system(size: 11))
                .foregroundStyle(DesignTokens.textAmber)
                .decorativeAccessibilityHidden()
            Text(item.name)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.primary.opacity(0.84))
            Spacer()
            Text(item.formattedTime)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.primary.opacity(0.76))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme).opacity(0.7)))
    }

}

extension QuickLookPopoverView {
    // MARK: - Tactile Action Grid

    private var actionsSection: some View {
        let model = presentation
        let canPostponeNow = model.canPostpone && coordinator.canPostponeToday
        let canSkipNow = model.canAdvanceSkip && coordinator.canAdvanceSkipToday
        let postponeBadge = MenuBarStateFormatter.quotaBadge(remaining: coordinator.postponesRemainingToday)
        let skipBadge = MenuBarStateFormatter.quotaBadge(remaining: coordinator.advanceSkipsRemainingToday)

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    coordinator.startNextBreakNow()
                    coordinator.closeQuickLook()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eye")
                            .font(.system(size: 12, weight: .semibold))
                            .decorativeAccessibilityHidden()
                        Text("Start Break")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(DesignTokens.ctaInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8.5)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(DesignTokens.ctaTeal)
                    )
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 10))
                .disabled(!model.canStartBreakNow)
                .opacity(model.canStartBreakNow ? 1.0 : 0.45)
                .accessibilityLabel("Start break now")

                Button {
                    coordinator.startStandBreakNow()
                    coordinator.closeQuickLook()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentIndigo)
                            .decorativeAccessibilityHidden()
                        Text("Stand Break")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8.5)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DesignTokens.interactiveBorder, lineWidth: 1))
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 10))
                .disabled(!model.canStartBreakNow)
                .opacity(model.canStartBreakNow ? 1.0 : 0.45)
                .help("Start a full-screen stand-up break now")
                .accessibilityLabel("Start full stand-up break")
            }

            Button {
                coordinator.startLongBreakNow()
                coordinator.closeQuickLook()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DesignTokens.accentAmber)
                        .decorativeAccessibilityHidden()
                    Text("Start Long Break")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme).opacity(0.6)))
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 7))
            .disabled(!model.canStartBreakNow)
            .opacity(model.canStartBreakNow ? 1.0 : 0.45)
            .accessibilityLabel("Start Long Break")

            HStack(spacing: 6) {
                compactActionButton(
                    title: "+5m",
                    subtitle: postponeBadge,
                    accessibilityLabel: "Postpone break by 5 minutes, \(postponeBadge)",
                    helpText: MenuBarStateFormatter.postponeHelpText(
                        minutes: 5,
                        remaining: coordinator.postponesRemainingToday,
                        isStateEligible: model.canPostpone
                    ),
                    disabled: !canPostponeNow
                ) {
                    coordinator.postponeBreak(by: 300)
                }

                if coordinator.settings.allowAdvanceSkip {
                    let penalty = ScreenScoreCalculator.advanceSkipPenalty
                    compactActionButton(
                        title: "Skip -\(penalty)",
                        subtitle: skipBadge,
                        accessibilityLabel: "Skip next break, minus \(penalty) Screen Score, \(skipBadge)",
                        helpText: MenuBarStateFormatter.advanceSkipHelpText(
                            remaining: coordinator.advanceSkipsRemainingToday,
                            penalty: penalty,
                            isStateEligible: model.canAdvanceSkip
                        ),
                        disabled: !canSkipNow
                    ) {
                        coordinator.skipOrAdvanceSkip()
                    }
                } else {
                    compactActionButton(
                        title: "+15m",
                        subtitle: postponeBadge,
                        accessibilityLabel: "Postpone break by 15 minutes, \(postponeBadge)",
                        helpText: MenuBarStateFormatter.postponeHelpText(
                            minutes: 15,
                            remaining: coordinator.postponesRemainingToday,
                            isStateEligible: model.canPostpone
                        ),
                        disabled: !canPostponeNow
                    ) {
                        coordinator.postponeBreak(by: 900)
                    }
                }

                if model.showsResume {
                    Button {
                        coordinator.resumeManual()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .decorativeAccessibilityHidden()
                            Text("Resume")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(DesignTokens.ctaInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.ctaTeal))
                    }
                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                    .accessibilityLabel("Resume Standoo")
                } else {
                    Menu {
                        Button("For 15 minutes") { coordinator.pauseManual(for: 900) }
                        Button("For 30 minutes") { coordinator.pauseManual(for: 1800) }
                        Button("For 1 hour") { coordinator.pauseManual(for: 3600) }
                        Button("For 2 hours") { coordinator.pauseManual(for: 7200) }
                        Divider()
                        Button("Until I resume") { coordinator.pauseManual(for: nil) }
                    } label: {
                        Text("Pause")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.trailing, 10)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .overlay(alignment: .trailing) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.primary.opacity(0.72))
                            .padding(.trailing, 10)
                            .allowsHitTesting(false)
                            .decorativeAccessibilityHidden()
                    }
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.8)
                    )
                    .disabled(!model.canPause)
                    .opacity(model.canPause ? 1.0 : 0.45)
                    .help(model.canPause ? "Pause break reminders" : "Pause is unavailable in the current state")
                    .accessibilityLabel("Pause duration menu")
                }

                AccessibleIconButton(
                    accessibilityLabel: "Custom break timer",
                    help: "Custom break timer",
                    minHitTarget: 30
                ) {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : MotionTokens.editorOption) {
                        showingCustomBreakPicker.toggle()
                    }
                } label: {
                    Image(systemName: "timer")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(showingCustomBreakPicker ? DesignTokens.accentMint : Color.primary.opacity(0.85))
                        .frame(width: 30, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(showingCustomBreakPicker ? DesignTokens.accentTeal.opacity(0.20) : DesignTokens.subtleSurface(for: colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.8)
                        )
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
            }

            if showingCustomBreakPicker {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Custom")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.primary.opacity(0.78))
                        Stepper("\(customMinutes) min", value: $customMinutes, in: 1...60)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit()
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
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private func compactActionButton(
        title: String,
        subtitle: String,
        accessibilityLabel: String,
        helpText: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(subtitle)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(0.62))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.8))
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
        .accessibilityLabel(accessibilityLabel)
        .help(helpText)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
    }

    // MARK: - Footer

    private var footerLinks: some View {
        HStack(spacing: 4) {
            footerLink(title: "Stats", icon: "chart.bar.fill") {
                coordinator.openSettings(tab: .stats)
                coordinator.closeQuickLook()
            }
            Spacer()
            footerLink(title: "Settings", icon: "gearshape.fill") {
                coordinator.openSettings(tab: .screenBreaks)
                coordinator.closeQuickLook()
            }
            Spacer()
            footerLink(title: "Quit", icon: "power") {
                coordinator.quitApp()
            }
        }
    }

    private func footerLink(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
                    .decorativeAccessibilityHidden()
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
            .foregroundStyle(Color.primary.opacity(0.76))
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .minimumHitTarget(minSize: 24)
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
        .accessibilityLabel(title)
    }

    // MARK: - Helpers

    private func statusColor(for tone: TimerPresentationModel.VisualTone) -> Color {
        switch tone {
        case .running, .warning: return DesignTokens.textMint
        case .onBreak: return DesignTokens.textTeal
        case .smartPaused: return DesignTokens.textAmber
        case .paused, .muted: return .secondary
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
