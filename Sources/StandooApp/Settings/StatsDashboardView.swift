import Accessibility
import Charts
import StandooCore
import SwiftUI

struct StatsDashboardView: View {
    @Bindable var coordinator: AppCoordinator
    let permissions: SystemPermissionsManager
    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var ringProgress: CGFloat = 0
    @State private var selectedDayKey: String?
    @State private var weekOffset: Int = 0
    @State private var displayedWeekStats: [DailyStats] = []
    @State private var scoreCache = SevenDayScoreCache()
    @State private var usageCache = UsageRankingCache(refreshInterval: 10)

    init(coordinator: AppCoordinator) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self.permissions = coordinator.permissions
    }

    var body: some View {
        let todayStats = coordinator.todayStats
        let todayScore = coordinator.currentScore
        let recent: [DailyStats] =
            weekOffset == 0
            ? coordinator.recentSevenDaysStats()
            : (displayedWeekStats.isEmpty ? coordinator.statsWeekWindow(weekOffset: weekOffset) : displayedWeekStats)
        let recentScores = scoreCache.scores(
            recentStats: recent,
            recentStatsRevision: weekOffset == 0 ? coordinator.recentStatsRevision : nil,
            todayDateKey: todayStats.dateKey,
            todayScore: todayScore.totalScore,
            targetIntervalMinutes: coordinator.settings.workIntervalMinutes
        )
        let selectedDay = recent.first(where: { $0.dateKey == selectedDayKey }) ?? recent.last ?? todayStats
        let isViewingToday = (selectedDay.dateKey == todayStats.dateKey)
        let selectedScore =
            isViewingToday
            ? todayScore
            : (scoreCache.breakdown(for: selectedDay.dateKey)
                ?? ScreenScoreCalculator.calculate(
                    stats: selectedDay,
                    targetIntervalMinutes: coordinator.settings.workIntervalMinutes
                ))
        let apps = usageCache.topApps(from: selectedDay)
        let websites = usageCache.topWebsites(from: selectedDay)
        let targetSeconds = coordinator.settings.workIntervalMinutes * 60
        let isLongestOverTarget = selectedScore.longestSessionSeconds > targetSeconds
        let isMedianOverTarget = selectedScore.medianSessionSeconds > targetSeconds
        let canPageBackward = recent.first.map { coordinator.hasStatsBefore(dateKey: $0.dateKey) } ?? false

        SettingsPageContainer(tab: .stats) {
            Button {
                usageCache.invalidate()
                coordinator.refreshRecentStats()
                reloadDisplayedWeek(preservingSelection: true)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .decorativeAccessibilityHidden()
                    Text("Refresh")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                }
            }
            .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
            .minimumHitTarget()
        } content: {
            // Editorial Screen Score Hero Card
            heroScoreCard(score: selectedScore, stats: selectedDay, isToday: isViewingToday)

            // KPI Metric Cards Grid
            LazyVGrid(
                columns: [
                    GridItem(.flexible()),
                    GridItem(.flexible()),
                    GridItem(.flexible()),
                    GridItem(.flexible()),
                    GridItem(.flexible())
                ],
                spacing: 10
            ) {
                metricCard(
                    title: "Screen Time",
                    value: TimeFormatting.formatDurationSummary(selectedDay.totalActiveSeconds),
                    icon: "display",
                    color: DesignTokens.accentIndigo
                )
                metricCard(
                    title: "Breaks Taken",
                    value: "\(selectedDay.completedBreaks)",
                    icon: "checkmark.circle.fill",
                    color: DesignTokens.accentMint
                )
                metricCard(
                    title: "Stand Breaks",
                    value: "\(selectedDay.standBreaksCompleted)",
                    icon: "figure.stand",
                    color: DesignTokens.accentWarmAmber
                )
                metricCard(
                    title: "Longest Session",
                    value: TimeFormatting.formatDurationSummary(selectedScore.longestSessionSeconds),
                    icon: "flame.fill",
                    color: isLongestOverTarget ? DesignTokens.accentCoral : DesignTokens.accentTeal
                )
                metricCard(
                    title: "Median Session",
                    value: TimeFormatting.formatDurationSummary(selectedScore.medianSessionSeconds),
                    icon: "chart.bar.xaxis",
                    color: isMedianOverTarget ? DesignTokens.accentCoral : DesignTokens.accentTeal
                )
            }

            // 7-Day Smooth Trend Card
            trendCard(
                recent: recent,
                recentScores: recentScores,
                selectedDay: selectedDay,
                selectedScore: selectedScore,
                todayScore: todayScore,
                isViewingToday: isViewingToday,
                canPageBackward: canPageBackward
            )

            // Active Apps & Website Domains Side by Side
            HStack(alignment: .top, spacing: 14) {
                usageListCard(
                    title: "Active Apps",
                    icon: "app.badge.fill",
                    accent: DesignTokens.accentTeal,
                    items: apps,
                    emptyText: isViewingToday
                        ? "App focus breakdown appears automatically as you work."
                        : "No app focus time recorded on \(Self.spokenDate(from: selectedDay.dateKey))."
                )
                usageListCard(
                    title: "Website Domains",
                    icon: "globe",
                    accent: DesignTokens.accentIndigo,
                    items: websites,
                    emptyText: isViewingToday
                        ? "Opt in to browsers below to log hostnames only (never paths)."
                        : "No website domains recorded on \(Self.spokenDate(from: selectedDay.dateKey))."
                )
            }

            // Privacy-First Browser Domain Tracking
            SettingsSectionCard(
                "Privacy-First Tracking",
                footer: "Everything stays strictly on your Mac. Full URLs, query parameters, and page titles are never read or stored."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsToggleRow(
                        title: "Track Active App Usage",
                        subtitle: "Measure daily focus time per frontmost application.",
                        icon: "macwindow",
                        iconColor: DesignTokens.accentTeal,
                        isOn: $coordinator.settings.trackAppUsage
                    )
                    SettingsRowDivider()
                    Text("Browser Hostname Opt-In")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach($coordinator.settings.browserTracking) { $browser in
                            let isDenied =
                                permissions.deniedAutomationBundleIDs.contains(browser.bundleIdentifier)
                                || permissions.automationStatuses[browser.bundleIdentifier] == .denied
                            Button {
                                browser.isEnabled.toggle()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: browser.isEnabled ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(browser.isEnabled ? DesignTokens.accentMint : .secondary.opacity(0.45))
                                    Text(browser.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    if browser.isEnabled && isDenied {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.caption2)
                                            .foregroundStyle(DesignTokens.accentAmber)
                                            .help("Automation access denied for \(browser.displayName)")
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(
                                            browser.isEnabled
                                                ? DesignTokens.accentMint.opacity(colorScheme == .dark ? 0.14 : 0.10)
                                                : DesignTokens.subtleSurface(for: colorScheme)
                                        )
                                }
                                .selectableTile(isSelected: browser.isEnabled, cornerRadius: 10, accentColor: DesignTokens.accentMint)
                            }
                            .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: motionPolicy.shouldReduceMotion))
                            .accessibilityLabel("\(browser.displayName) hostname tracking")
                            .accessibilityAddTraits(browser.isEnabled ? .isSelected : [])
                        }
                    }
                    .padding(.bottom, 4)

                    let deniedBrowsers = coordinator.settings.browserTracking.filter {
                        $0.isEnabled
                            && (permissions.deniedAutomationBundleIDs.contains($0.bundleIdentifier)
                                || permissions.automationStatuses[$0.bundleIdentifier] == .denied)
                    }
                    if !deniedBrowsers.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(DesignTokens.accentAmber)
                            Text(
                                "Automation access denied for \(deniedBrowsers.map { $0.displayName }.joined(separator: ", ")). Polling is paused until enabled in System Settings."
                            )
                            .font(.caption)
                            .foregroundStyle(DesignTokens.accentAmber)
                            Spacer()
                            Button("Retry") {
                                permissions.retryAutomation()
                            }
                            .controlSize(.small)
                            Button("Open Automation Settings") {
                                permissions.openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                            }
                            .controlSize(.small)
                        }
                        .padding(.bottom, 6)
                    }
                }
            }
        }
        .onAppear {
            if selectedDayKey == nil {
                selectedDayKey = todayStats.dateKey
            }
            animateRing(to: selectedScore.hasActivity ? CGFloat(selectedScore.totalScore) / 100.0 : 0)
            permissions.refreshAutomationStatuses(for: coordinator.settings.browserTracking)
        }
        .onChange(of: selectedDayKey) { _, _ in
            animateRing(to: selectedScore.hasActivity ? CGFloat(selectedScore.totalScore) / 100.0 : 0)
        }
        .onChange(of: selectedScore.totalScore) { _, newValue in
            animateRing(to: selectedScore.hasActivity ? CGFloat(newValue) / 100.0 : 0)
        }
        .onChange(of: selectedScore.hasActivity) { _, hasActivity in
            animateRing(to: hasActivity ? CGFloat(selectedScore.totalScore) / 100.0 : 0)
        }
    }

    // MARK: - Hero Ring Card

    private func heroScoreCard(score: ScreenScoreBreakdown, stats: DailyStats, isToday: Bool) -> some View {
        let display = ScreenScoreDisplayState(
            score: score,
            completedBreaksToday: stats.completedBreaks,
            emptyTint: DesignTokens.accentTeal
        )
        let accent = display.ringTint
        return HStack(spacing: 24) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accent.opacity(colorScheme == .dark ? 0.22 : 0.14), .clear],
                            center: .center,
                            startRadius: 22,
                            endRadius: 80
                        )
                    )
                    .frame(width: 140, height: 140)

                Circle()
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 11)
                    .frame(width: 118, height: 118)

                Circle()
                    .trim(from: 0, to: ringProgress)
                    .stroke(
                        AngularGradient(
                            colors: [accent.opacity(0.65), accent, DesignTokens.accentMint, accent],
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(270)
                        ),
                        style: StrokeStyle(lineWidth: 11, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: accent.opacity(0.30), radius: 7, x: 0, y: 0)
                    .frame(width: 118, height: 118)

                VStack(spacing: 3) {
                    Text(display.scoreText)
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(motionPolicy.shouldReduceMotion ? .identity : .numericText())
                    SettingsPillBadge(text: score.gradeLabel, color: accent)
                }
            }
            .frame(width: 140, height: 140)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Screen Score")
            .accessibilityValue(score.hasActivity ? "\(score.totalScore) out of 100, \(score.gradeLabel)" : score.gradeLabel)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(isToday ? "Today's Screen Score" : Self.spokenDate(from: stats.dateKey))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    Spacer()
                    Text(stats.dateKey)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                scoreBar(
                    title: "Session Discipline",
                    detail: "Target \(coordinator.settings.workIntervalMinutes)m rhythm",
                    value: score.sessionDisciplineScore,
                    maxValue: 60,
                    color: DesignTokens.accentTeal,
                    hasActivity: score.hasActivity
                )
                scoreBar(
                    title: "Break Adherence",
                    detail: "\(stats.skippedBreaks) skipped · \(stats.advanceSkipsUsed) advance",
                    value: score.breakAdherenceScore,
                    maxValue: 40,
                    color: DesignTokens.accentMint,
                    hasActivity: score.hasActivity
                )

                Text(
                    "Advance skips cost 4 points; regular skips cost 6. Staying near your natural \(coordinator.settings.workIntervalMinutes)-minute focus window maximizes recovery."
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            let useSolidHighContrast = DesignTokens.usesSolidHighContrastSurface(
                reduceTransparency: reduceTransparency,
                colorSchemeContrast: colorSchemeContrast,
                monitor: a11y
            )
            if useSolidHighContrast {
                shape.fill(Color(nsColor: .controlBackgroundColor))
            } else {
                shape
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.76))
                    .background {
                        shape.fill(.regularMaterial)
                    }
            }
        }
        .overlay {
            Group {
                let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                let useSolidHighContrast = DesignTokens.usesSolidHighContrastSurface(
                    reduceTransparency: reduceTransparency,
                    colorSchemeContrast: colorSchemeContrast,
                    monitor: a11y
                )
                if useSolidHighContrast {
                    shape.strokeBorder(DesignTokens.controlTrack, lineWidth: 1.5)
                } else {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [accent.opacity(0.30), Color.white.opacity(colorScheme == .dark ? 0.08 : 0.45)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                }
            }
            .allowsHitTesting(false)
        }
        .shadow(
            color: DesignTokens.usesSolidHighContrastSurface(
                reduceTransparency: reduceTransparency,
                colorSchemeContrast: colorSchemeContrast,
                monitor: a11y
            )
                ? .clear
                : .black.opacity(colorScheme == .dark ? 0.26 : 0.07),
            radius: 14,
            x: 0,
            y: 6
        )
    }

    private func scoreBar(title: String, detail: String, value: Int, maxValue: Int, color: Color, hasActivity: Bool) -> some View {
        let ratio = hasActivity ? max(0, min(1, CGFloat(value) / CGFloat(max(1, maxValue)))) : 0
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                Text("· \(detail)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(hasActivity ? "\(value)/\(maxValue)" : "--/\(maxValue)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07))
                    Capsule(style: .continuous)
                        .fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: hasActivity ? max(6, geo.size.width * ratio) : 0)
                        .animation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.customOpen, value: ratio)
                }
            }
            .frame(height: 7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(hasActivity ? "\(value) out of \(maxValue)" : "No activity yet")
    }

    // MARK: - KPI Card

    private func metricCard(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SettingsIconBadge(symbol: icon, color: color, size: 26, isActive: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(a11y.isReduceMotionEnabled ? .identity : .numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 15, padding: 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }

    // MARK: - 7-Day Trend Card

    private func trendCard(
        recent: [DailyStats],
        recentScores: [DailyScoreEntry],
        selectedDay: DailyStats,
        selectedScore: ScreenScoreBreakdown,
        todayScore: ScreenScoreBreakdown,
        isViewingToday: Bool,
        canPageBackward: Bool
    ) -> some View {
        let activeEntries = recentScores.filter { entry in
            entry.totalScore > 0 || (entry.dateKey == coordinator.todayDateKey && todayScore.hasActivity)
        }
        let rangeSubtitle: String = {
            guard let first = recent.first?.dateKey, let last = recent.last?.dateKey else {
                return "Consistent short breaks compound into calmer, sharper afternoons."
            }
            if weekOffset == 0 {
                return "Consistent short breaks compound into calmer, sharper afternoons."
            }
            return "\(Self.spokenDate(from: first)) – \(Self.spokenDate(from: last))"
        }()

        return SettingsSectionCard {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("7-Day Screen Score Trend")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .accessibilityAddTraits(.isHeader)
                        Text(rangeSubtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        AccessibleIconButton(
                            accessibilityLabel: "Previous week",
                            help: canPageBackward ? "Show previous 7 days" : "No earlier recorded stats",
                            minHitTarget: 26
                        ) {
                            weekOffset -= 1
                            reloadDisplayedWeek(preservingSelection: false)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 24, height: 24)
                                .background {
                                    Circle().fill(DesignTokens.subtleSurface(for: colorScheme))
                                }
                                .overlay {
                                    Circle().strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                                }
                        }
                        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 12))
                        .disabled(!canPageBackward)
                        .opacity(canPageBackward ? 1.0 : 0.4)

                        AccessibleIconButton(
                            accessibilityLabel: "Next week",
                            help: weekOffset < 0 ? "Show next 7 days" : "Already viewing current week",
                            minHitTarget: 26
                        ) {
                            weekOffset = min(0, weekOffset + 1)
                            reloadDisplayedWeek(preservingSelection: false)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 24, height: 24)
                                .background {
                                    Circle().fill(DesignTokens.subtleSurface(for: colorScheme))
                                }
                                .overlay {
                                    Circle().strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                                }
                        }
                        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 12))
                        .disabled(weekOffset >= 0)
                        .opacity(weekOffset < 0 ? 1.0 : 0.4)

                        if weekOffset < 0 || !isViewingToday {
                            Button("Today") {
                                weekOffset = 0
                                displayedWeekStats = []
                                selectedDayKey = coordinator.todayDateKey
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .minimumHitTarget()
                        }

                        SettingsPillBadge(
                            text: String(selectedDay.dateKey.suffix(5)),
                            color: .secondary
                        )
                        SettingsPillBadge(
                            text: selectedScore.hasActivity ? "\(selectedScore.totalScore) · \(selectedScore.gradeLabel)" : selectedScore.gradeLabel,
                            color: selectedScore.hasActivity ? DesignTokens.scoreColor(for: selectedScore.totalScore) : .secondary
                        )
                    }
                }

                if activeEntries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.bar")
                            .font(.title2.weight(.light))
                            .foregroundStyle(.secondary)
                            .decorativeAccessibilityHidden()
                        Text("No Screen Score history yet. Complete a focus session to start your 7-day trend.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .padding(.vertical, 8)
                } else {
                    SevenDayTrendChartView(
                        recentScores: recentScores,
                        activeEntries: activeEntries,
                        selectedDayKey: selectedDay.dateKey
                    )
                    .equatable()
                }

                // Day selector pills
                HStack(spacing: 6) {
                    ForEach(recentScores) { entry in
                        let active = entry.dateKey == selectedDay.dateKey
                        Button {
                            withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                                selectedDayKey = entry.dateKey
                            }
                        } label: {
                            Text("\(entry.shortLabel)  \(entry.totalScore)")
                                .font(.system(size: 10.5, weight: active ? .bold : .medium, design: .rounded))
                                .monospacedDigit()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background {
                                    Capsule(style: .continuous)
                                        .fill(active ? DesignTokens.pillBacking(for: colorScheme) : Color.clear)
                                }
                                .overlay {
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            active ? DesignTokens.scoreColor(for: entry.totalScore).opacity(0.55) : Color.clear,
                                            lineWidth: active ? 1 : 0
                                        )
                                }
                                .foregroundStyle(active ? DesignTokens.scoreColor(for: entry.totalScore) : .secondary)
                        }
                        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                    }
                    Spacer()
                }
            }
            .padding(.vertical, 8)
        }
    }

    // MARK: - Usage List Card

    private func usageListCard(
        title: String,
        icon: String,
        accent: Color,
        items: [UsageRankingItem],
        emptyText: String
    ) -> some View {
        SettingsSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    SettingsIconBadge(symbol: icon, color: accent, size: 24, isActive: true)
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !items.isEmpty {
                        Text("\(items.count)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 6)

                if items.isEmpty {
                    Text(emptyText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    let maxSec = max(1, items.first?.seconds ?? 1)
                    VStack(spacing: 9) {
                        ForEach(Array(items.prefix(6).enumerated()), id: \.offset) { _, row in
                            let formatted = TimeFormatting.formatDurationSummary(row.seconds)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(row.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(formatted)
                                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule(style: .continuous)
                                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                                        Capsule(style: .continuous)
                                            .fill(accent.opacity(0.85))
                                            .frame(width: max(5, geo.size.width * CGFloat(row.seconds) / CGFloat(maxSec)))
                                    }
                                }
                                .frame(height: 5)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(row.name)
                            .accessibilityValue(formatted)
                        }
                    }
                }
            }
            .padding(.bottom, 10)
        }
    }

    private func reloadDisplayedWeek(preservingSelection: Bool) {
        let loaded = coordinator.statsWeekWindow(weekOffset: weekOffset)
        displayedWeekStats = weekOffset == 0 ? [] : loaded
        if preservingSelection, let current = selectedDayKey, loaded.contains(where: { $0.dateKey == current }) {
            return
        }
        selectedDayKey = loaded.last?.dateKey ?? coordinator.todayStats.dateKey
    }

    private func animateRing(to target: CGFloat) {
        let clamped = max(0, min(1, target))
        if motionPolicy.shouldReduceMotion {
            ringProgress = clamped
        } else {
            withAnimation(MotionTokens.postureSettle.delay(0.08)) {
                ringProgress = clamped
            }
        }
    }

    private static let keyParser: DateFormatter = {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private static let spokenFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .long
        df.timeStyle = .none
        return df
    }()

    fileprivate static func spokenDate(from dateKey: String) -> String {
        if let date = keyParser.date(from: dateKey) {
            return spokenFormatter.string(from: date)
        }
        return dateKey
    }
}

private struct SevenDayTrendChartView: View, Equatable {
    let recentScores: [DailyScoreEntry]
    let activeEntries: [DailyScoreEntry]
    let selectedDayKey: String

    var body: some View {
        Chart {
            RuleMark(y: .value("Goal", 80))
                .foregroundStyle(DesignTokens.accentMint.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

            ForEach(recentScores) { entry in
                let label = entry.shortLabel

                AreaMark(
                    x: .value("Day", label),
                    y: .value("Score", entry.totalScore)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(
                    LinearGradient(
                        colors: [DesignTokens.accentTeal.opacity(0.30), DesignTokens.accentTeal.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Day", label),
                    y: .value("Score", entry.totalScore)
                )
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .foregroundStyle(DesignTokens.softGradient)

                PointMark(
                    x: .value("Day", label),
                    y: .value("Score", entry.totalScore)
                )
                .symbolSize(entry.dateKey == selectedDayKey ? 78 : 34)
                .foregroundStyle(
                    entry.dateKey == selectedDayKey
                        ? DesignTokens.scoreColor(for: entry.totalScore)
                        : DesignTokens.accentTeal.opacity(0.75)
                )
                .accessibilityLabel(StatsDashboardView.spokenDate(from: entry.dateKey))
                .accessibilityValue("\(entry.totalScore) out of 100")
            }
        }
        .chartYScale(domain: 0...108)
        .chartYAxis {
            AxisMarks(values: [0, 50, 80, 100]) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel()
                    .font(.system(size: 10, design: .rounded))
            }
        }
        .chartXAxis {
            AxisMarks {
                AxisValueLabel()
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
            }
        }
        .frame(height: 128)
        .accessibilityChartDescriptor(
            SevenDayScoreChartDescriptor(
                entries: activeEntries.map { (StatsDashboardView.spokenDate(from: $0.dateKey), $0.totalScore) }
            )
        )
    }
}

private struct SevenDayScoreChartDescriptor: AXChartDescriptorRepresentable {
    let entries: [(dateLabel: String, score: Int)]

    func makeChartDescriptor() -> AXChartDescriptor {
        let xAxis = AXCategoricalDataAxisDescriptor(
            title: "Date",
            categoryOrder: entries.map(\.dateLabel)
        )
        let yAxis = AXNumericDataAxisDescriptor(
            title: "Screen Score",
            range: 0...100,
            gridlinePositions: [0, 25, 50, 75, 100]
        ) { value in
            "\(Int(value.rounded())) out of 100"
        }
        let points = entries.map { entry in
            AXDataPoint(
                x: entry.dateLabel,
                y: Double(entry.score),
                label: "\(entry.dateLabel): \(entry.score) out of 100"
            )
        }
        let series = AXDataSeriesDescriptor(
            name: "Daily Screen Score",
            isContinuous: false,
            dataPoints: points
        )
        let scores = entries.map(\.score)
        let summary: String
        if let minScore = scores.min(), let maxScore = scores.max() {
            summary = "7-day Screen Score trend ranging from \(minScore) to \(maxScore) out of 100."
        } else {
            summary = "No daily Screen Score data recorded yet."
        }
        return AXChartDescriptor(
            title: "7-Day Screen Score Trend",
            summary: summary,
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: [series]
        )
    }
}
