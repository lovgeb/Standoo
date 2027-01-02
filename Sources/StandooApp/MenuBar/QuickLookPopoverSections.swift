import StandooCore
import SwiftUI

// MARK: - Context Banners (Timer Status / Restart Confirm / Undo / Deferred / Upcoming Planned)

struct QuickLookContextBannersSection: View {
    let coordinator: AppCoordinator
    let contextBanner: TimerPresentationModel.ContextBanner?
    let colorScheme: ColorScheme
    let reduceMotion: Bool
    @Binding var confirmingRestart: Bool

    var body: some View {
        if let banner = contextBanner {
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
        return HStack(alignment: .top, spacing: 8) {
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
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    banner.tone == .smartPaused
                        ? DesignTokens.textAmber.opacity(0.14)
                        : DesignTokens.subtleSurface(for: colorScheme)
                )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(banner.title): \(banner.detail)")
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
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textAmber.opacity(0.14))
        }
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
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textTeal.opacity(0.14))
        }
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
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textTeal.opacity(0.14))
        }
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
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.textAmber.opacity(0.14))
        }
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
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme).opacity(0.7))
        }
    }
}

// MARK: - Tactile Action Grid

struct QuickLookActionsSection: View {
    let coordinator: AppCoordinator
    let statePresentation: TimerStatePresentation
    let colorScheme: ColorScheme
    let reduceMotion: Bool

    @State private var showingCustomBreakPicker = false
    @State private var customMinutes: Int = 5
    @State private var customBreakMessage: String = ""

    var body: some View {
        let canPostponeNow = statePresentation.canPostpone && coordinator.canPostponeCurrentBreak
        let canSkipNow = statePresentation.canAdvanceSkip && coordinator.canAdvanceSkipToday
        let isHardcoreLocked = coordinator.settings.skipDifficulty == .hardcore
        let postponeBadge = MenuBarStateFormatter.quotaBadge(remaining: coordinator.postponesRemainingToday)
        let skipBadge = MenuBarStateFormatter.quotaBadge(remaining: coordinator.advanceSkipsRemainingToday)

        VStack(spacing: 8) {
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
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(DesignTokens.ctaTeal)
                    }
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 10))
                .disabled(!statePresentation.canStartBreakNow)
                .opacity(statePresentation.canStartBreakNow ? 1.0 : 0.45)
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
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DesignTokens.interactiveBorder, lineWidth: 1)
                    }
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 10))
                .disabled(!statePresentation.canStartBreakNow)
                .opacity(statePresentation.canStartBreakNow ? 1.0 : 0.45)
                .help("Start a full-screen stand-up break now")
                .accessibilityLabel("Start full stand-up break")
            }

            if coordinator.settings.longBreakEnabled {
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
                            .foregroundStyle(DesignTokens.mutedText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme).opacity(0.6))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(DesignTokens.interactiveBorder, lineWidth: 1)
                    }
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 7))
                .disabled(!statePresentation.canStartBreakNow)
                .opacity(statePresentation.canStartBreakNow ? 1.0 : 0.45)
                .accessibilityLabel("Start Long Break")
            }

            HStack(spacing: 6) {
                compactActionButton(
                    title: "+5m",
                    subtitle: postponeBadge,
                    accessibilityLabel: "Postpone break by 5 minutes, \(postponeBadge)",
                    helpText: MenuBarStateFormatter.postponeHelpText(
                        minutes: 5,
                        remaining: coordinator.postponesRemainingToday,
                        isStateEligible: statePresentation.canPostpone,
                        remainingInCycle: coordinator.postponesRemainingInCurrentCycle,
                        maxPerBreak: coordinator.maxPostponesPerBreak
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
                            isStateEligible: statePresentation.canAdvanceSkip,
                            isHardcoreLocked: isHardcoreLocked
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
                            isStateEligible: statePresentation.canPostpone,
                            remainingInCycle: coordinator.postponesRemainingInCurrentCycle,
                            maxPerBreak: coordinator.maxPostponesPerBreak
                        ),
                        disabled: !canPostponeNow
                    ) {
                        coordinator.postponeBreak(by: 900)
                    }
                }

                if statePresentation.showsResume {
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
                        .background {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.ctaTeal)
                        }
                    }
                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                    .accessibilityLabel("Resume Standoo")
                } else {
                    AccessibleMenuButton(
                        accessibilityLabel: "Pause duration menu",
                        cornerRadius: 8
                    ) {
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
                            .padding(.vertical, 8)
                            .overlay(alignment: .trailing) {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(Color.primary.opacity(0.72))
                                    .padding(.trailing, 10)
                                    .allowsHitTesting(false)
                                    .decorativeAccessibilityHidden()
                            }
                            .background {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(DesignTokens.interactiveBorder, lineWidth: 1)
                            }
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(!statePresentation.canPause)
                    .opacity(statePresentation.canPause ? 1.0 : 0.45)
                    .help(statePresentation.canPause ? "Pause break reminders" : "Pause is unavailable in the current state")
                }

                AccessibleIconButton(
                    accessibilityLabel: "Custom break timer",
                    help: statePresentation.canStartBreakNow
                        ? "Custom break timer"
                        : "Custom break is unavailable during an active break",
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
                        .background {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(showingCustomBreakPicker ? DesignTokens.accentTeal.opacity(0.20) : DesignTokens.subtleSurface(for: colorScheme))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(DesignTokens.interactiveBorder, lineWidth: 1)
                        }
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                .disabled(!statePresentation.canStartBreakNow)
                .opacity(statePresentation.canStartBreakNow ? 1.0 : 0.45)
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
                        .disabled(!statePresentation.canStartBreakNow)
                        .opacity(statePresentation.canStartBreakNow ? 1.0 : 0.45)
                        .accessibilityLabel("Start \(customMinutes)-minute custom break")
                    }
                    TextField("Optional break message…", text: $customBreakMessage)
                        .textFieldStyle(.roundedBorder)
                        .font(DesignTokens.Typography.caption)
                        .accessibilityLabel("Optional custom break message")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                }
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: statePresentation.canStartBreakNow) { _, canStart in
            if !canStart {
                showingCustomBreakPicker = false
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
                    .foregroundStyle(DesignTokens.mutedText)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DesignTokens.interactiveBorder, lineWidth: 1)
            }
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
        .accessibilityLabel(accessibilityLabel)
        .help(helpText)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
    }
}

// MARK: - Footer

struct QuickLookFooterLinks: View {
    let coordinator: AppCoordinator

    var body: some View {
        let wellness = coordinator.settings.wellness
        let hasAnyBuiltIn = wellness.blink.isEnabled || wellness.posture.isEnabled || wellness.standUp.isEnabled

        HStack(spacing: 4) {
            footerLink(title: "Stats", icon: "chart.bar.fill") {
                coordinator.openSettings(tab: .stats)
                coordinator.closeQuickLook()
            }
            Spacer()
            if hasAnyBuiltIn {
                cuesMenu(wellness: wellness)
                Spacer()
            }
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

    private func cuesMenu(wellness: WellnessConfig) -> some View {
        Menu {
            if wellness.blink.isEnabled {
                Button {
                    coordinator.previewBuiltInWellness(.blink)
                } label: {
                    Label("Blink Cue", systemImage: "eye")
                }
            }
            if wellness.posture.isEnabled {
                Button {
                    coordinator.previewBuiltInWellness(.posture)
                } label: {
                    Label("Posture", systemImage: "arrow.up.and.down.circle")
                }
            }
            if wellness.standUp.isEnabled {
                Button {
                    coordinator.previewBuiltInWellness(.standUp)
                } label: {
                    Label("Stand Cue", systemImage: "figure.walk")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .medium))
                    .decorativeAccessibilityHidden()
                Text("Cues")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
            .foregroundStyle(Color.primary.opacity(0.76))
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .minimumHitTarget(minSize: 24)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Preview wellness cues on screen without starting a full break")
        .accessibilityLabel("Wellness cue previews")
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
}
