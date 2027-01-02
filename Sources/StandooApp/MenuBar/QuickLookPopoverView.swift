import AppKit
import StandooCore
import SwiftUI

struct QuickLookPopoverView: View {
    let coordinator: AppCoordinator
    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    @State private var statusPulse: Bool = false
    @State private var confirmingRestart = false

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

    private func heroAccent(for statePresentation: TimerStatePresentation) -> Color {
        if statePresentation.isMutedRing {
            if statePresentation.visualTone == .smartPaused {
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

    private func heroSecondary(for statePresentation: TimerStatePresentation) -> Color {
        if statePresentation.isMutedRing {
            if statePresentation.visualTone == .smartPaused {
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
        let statePresentation = coordinator.timerStatePresentation()
        let accent = heroAccent(for: statePresentation)
        let secondary = heroSecondary(for: statePresentation)

        ZStack(alignment: .top) {
            RadialGradient(
                colors: [
                    accent.opacity(
                        statePresentation.isMutedRing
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
                QuickLookHeaderSection(
                    coordinator: coordinator,
                    statePresentation: statePresentation,
                    colorScheme: colorScheme,
                    reduceMotion: reduceMotion,
                    statusPulse: statusPulse,
                    confirmingRestart: $confirmingRestart
                )
                QuickLookHeroCard(
                    coordinator: coordinator,
                    statePresentation: statePresentation,
                    heroAccent: accent,
                    heroSecondary: secondary,
                    colorScheme: colorScheme,
                    reduceMotion: reduceMotion
                )
                QuickLookScoreStrip(
                    coordinator: coordinator,
                    colorScheme: colorScheme
                )
                QuickLookContextBannersSection(
                    coordinator: coordinator,
                    contextBanner: statePresentation.contextBanner,
                    colorScheme: colorScheme,
                    reduceMotion: reduceMotion,
                    confirmingRestart: $confirmingRestart
                )
                QuickLookActionsSection(
                    coordinator: coordinator,
                    statePresentation: statePresentation,
                    colorScheme: colorScheme,
                    reduceMotion: reduceMotion
                )
                Divider().opacity(0.35)
                QuickLookFooterLinks(coordinator: coordinator)
            }
            .padding(16)
        }
        .frame(minWidth: 332, idealWidth: 348, maxWidth: 420)
        .background {
            popoverBackground
        }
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
}

// MARK: - Header

private struct QuickLookHeaderSection: View {
    let coordinator: AppCoordinator
    let statePresentation: TimerStatePresentation
    let colorScheme: ColorScheme
    let reduceMotion: Bool
    let statusPulse: Bool
    @Binding var confirmingRestart: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                ZStack {
                    if !reduceMotion && statePresentation.isActivePulse {
                        Circle()
                            .fill(statusColor(for: statePresentation.visualTone).opacity(statusPulse ? 0.12 : 0.42))
                            .frame(width: 14, height: 14)
                    }
                    Circle()
                        .fill(statusColor(for: statePresentation.visualTone))
                        .frame(width: 7.5, height: 7.5)
                        .decorativeAccessibilityHidden()
                }
                Text("Standoo")
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                QuickLookHeaderStatusBadge(coordinator: coordinator, colorScheme: colorScheme)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer()

            AccessibleIconButton(
                accessibilityLabel: confirmingRestart ? "Cancel restart cycle" : "Restart focus cycle",
                help: statePresentation.canRestartCycle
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
                    .background {
                        Circle().fill(
                            confirmingRestart
                                ? DesignTokens.accentAmber.opacity(0.18)
                                : DesignTokens.subtleSurface(for: colorScheme)
                        )
                    }
                    .overlay {
                        Circle().strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1)
                    }
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 14))
            .disabled(!statePresentation.canRestartCycle)
            .opacity(statePresentation.canRestartCycle ? 1.0 : 0.42)
        }
    }

    private func statusColor(for tone: TimerPresentationModel.VisualTone) -> Color {
        switch tone {
        case .running, .warning: return DesignTokens.textMint
        case .onBreak: return DesignTokens.textTeal
        case .smartPaused: return DesignTokens.textAmber
        case .paused, .muted: return .secondary
        }
    }
}

private struct QuickLookHeaderStatusBadge: View {
    let coordinator: AppCoordinator
    let colorScheme: ColorScheme

    var body: some View {
        let state = coordinator.engineState
        let pauseRemaining: Int?
        if case .manualPaused = state {
            pauseRemaining = coordinator.manualPauseRemainingSeconds
        } else {
            pauseRemaining = nil
        }
        let headerText = TimerLiveReadout.headerStatusText(
            state: state,
            manualPauseRemainingSeconds: pauseRemaining
        )

        return Text(headerText)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(Color.primary.opacity(0.76))
            .monospacedDigit()
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background {
                Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
            }
            .lineLimit(1)
    }
}

// MARK: - Flagship Hero Countdown Ring

private struct QuickLookHeroCard: View {
    let coordinator: AppCoordinator
    let statePresentation: TimerStatePresentation
    let heroAccent: Color
    let heroSecondary: Color
    let colorScheme: ColorScheme
    let reduceMotion: Bool

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                heroAccent.opacity(
                                    statePresentation.isMutedRing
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

                QuickLookHeroProgressRing(
                    coordinator: coordinator,
                    heroAccent: heroAccent,
                    heroSecondary: heroSecondary,
                    isMutedRing: statePresentation.isMutedRing,
                    reduceMotion: reduceMotion
                )

                QuickLookHeroLiveReadout(
                    coordinator: coordinator,
                    heroSymbolName: statePresentation.heroSymbolName,
                    heroTitle: statePresentation.heroTitle,
                    heroAccent: heroAccent,
                    isMutedRing: statePresentation.isMutedRing
                )
            }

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
                            .overlay {
                                if isLast {
                                    Capsule(style: .continuous)
                                        .strokeBorder(heroSecondary.opacity(0.55), lineWidth: 0.8)
                                }
                            }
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
}

private struct QuickLookHeroProgressRing: View {
    let coordinator: AppCoordinator
    let heroAccent: Color
    let heroSecondary: Color
    let isMutedRing: Bool
    let reduceMotion: Bool

    var body: some View {
        let progress = TimerLiveReadout.ringProgress(
            state: coordinator.engineState,
            secondsUntilNextBreak: coordinator.secondsUntilNextBreak,
            effectiveIntervalTargetSeconds: coordinator.effectiveIntervalTargetSeconds
        )

        Circle()
            .trim(from: 0, to: CGFloat(progress))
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
            .shadow(color: isMutedRing ? .clear : heroAccent.opacity(0.45), radius: 7)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: progress)
            .decorativeAccessibilityHidden()
    }
}

private struct QuickLookHeroLiveReadout: View {
    let coordinator: AppCoordinator
    let heroSymbolName: String
    let heroTitle: String
    let heroAccent: Color
    let isMutedRing: Bool

    var body: some View {
        let readout = coordinator.timerLiveReadout()

        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: heroSymbolName)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(heroAccent)
                    .decorativeAccessibilityHidden()
                Text(heroTitle)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(isMutedRing ? 0.64 : 0.76))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            // Crisp identity transition eliminates ghosted/double-exposed digits mid-tick
            Text(readout.primaryReadout)
                .font(.system(size: readout.primaryReadout.count > 6 ? 22 : 32, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isMutedRing ? Color.primary.opacity(0.72) : Color.primary)
                .contentTransition(.identity)
                .animation(nil, value: readout.primaryReadout)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(readout.subtitle)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.primary.opacity(isMutedRing ? 0.60 : 0.72))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 14)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(readout.heroAccessibilityLabel)
    }
}

// MARK: - Screen Score Badge + 7-Day Mini Sparkline

private struct QuickLookScoreStrip: View {
    let coordinator: AppCoordinator
    let colorScheme: ColorScheme
    @State private var scoreCache = SevenDayScoreCache()

    var body: some View {
        let score = coordinator.currentScore
        let scoreTint = score.hasActivity ? DesignTokens.scoreColor(for: score.totalScore) : Color.secondary
        let recentScores = sevenDayScoreValues

        HStack(spacing: 12) {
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
                        .background {
                            Capsule(style: .continuous)
                                .fill(colorScheme == .dark ? Color.black.opacity(0.28) : Color.white.opacity(0.85))
                        }
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(scoreTint.opacity(0.45), lineWidth: 0.75)
                        }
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
                .equatable()
                .frame(width: 70, height: 28)
                .help("7-day Screen Score trend")
                .decorativeAccessibilityHidden()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1)
        }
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
}

// MARK: - 7-Day Mini Sparkline

private struct MiniScoreSparkline: View, Equatable {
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
