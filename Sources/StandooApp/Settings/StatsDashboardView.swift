import Charts
import StandooCore
import SwiftUI

struct StatsDashboardView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var ringProgress: CGFloat = 0
    @State private var selectedDayKey: String?

    var body: some View {
        let stats = coordinator.todayStats
        let score = coordinator.currentScore
        let recent = coordinator.recentSevenDaysStats()
        let selectedDay = recent.first(where: { $0.dateKey == selectedDayKey }) ?? recent.last ?? stats

        SettingsPageContainer(tab: .stats) {
            Button {
                coordinator.refreshRecentStats()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Refresh")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                )
            }
            .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
        } content: {
            // Editorial Screen Score Hero Card
            heroScoreCard(score: score, stats: stats)

            // KPI Metric Cards Grid
            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                spacing: 12
            ) {
                metricCard(
                    title: "Screen Time",
                    value: TimeFormatting.formatDurationSummary(stats.totalActiveSeconds),
                    icon: "display",
                    color: DesignTokens.accentIndigo
                )
                metricCard(
                    title: "Breaks Taken",
                    value: "\(stats.completedBreaks)",
                    icon: "checkmark.circle.fill",
                    color: DesignTokens.accentMint
                )
                metricCard(
                    title: "Stand Breaks",
                    value: "\(stats.standBreaksCompleted)",
                    icon: "figure.stand",
                    color: DesignTokens.accentWarmAmber
                )
                metricCard(
                    title: "Longest Session",
                    value: TimeFormatting.formatDurationSummary(score.longestSessionSeconds),
                    icon: "flame.fill",
                    color: DesignTokens.accentCoral
                )
            }

            // 7-Day Smooth Trend Card
            trendCard(recent: recent, selectedDay: selectedDay)

            // Active Apps & Website Domains Side by Side
            HStack(alignment: .top, spacing: 14) {
                usageListCard(
                    title: "Active Apps",
                    icon: "app.badge.fill",
                    accent: DesignTokens.accentTeal,
                    items: topApps(from: stats),
                    emptyText: "App focus breakdown appears automatically as you work."
                )
                usageListCard(
                    title: "Website Domains",
                    icon: "globe",
                    accent: DesignTokens.accentIndigo,
                    items: topWebsites(from: stats),
                    emptyText: "Opt in to browsers below to log hostnames only (never paths)."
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
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(browser.isEnabled ? DesignTokens.accentMint.opacity(colorScheme == .dark ? 0.14 : 0.10) : DesignTokens.subtleSurface(for: colorScheme))
                                )
                                .selectableTile(isSelected: browser.isEnabled, cornerRadius: 10, accentColor: DesignTokens.accentMint)
                            }
                            .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
        .onAppear {
            selectedDayKey = stats.dateKey
            animateRing(to: CGFloat(score.totalScore) / 100.0)
        }
        .onChange(of: score.totalScore) { _, newValue in
            animateRing(to: CGFloat(newValue) / 100.0)
        }
    }

    // MARK: - Hero Ring Card

    private func heroScoreCard(score: ScreenScoreBreakdown, stats: DailyStats) -> some View {
        let accent = DesignTokens.scoreColor(for: score.totalScore)
        return HStack(spacing: 28) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accent.opacity(colorScheme == .dark ? 0.24 : 0.16), .clear],
                            center: .center,
                            startRadius: 24,
                            endRadius: 86
                        )
                    )
                    .frame(width: 164, height: 164)

                Circle()
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 13)
                    .frame(width: 136, height: 136)

                Circle()
                    .trim(from: 0, to: ringProgress)
                    .stroke(
                        AngularGradient(
                            colors: [accent.opacity(0.65), accent, DesignTokens.accentMint, accent],
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(270)
                        ),
                        style: StrokeStyle(lineWidth: 13, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: accent.opacity(0.35), radius: 8, x: 0, y: 0)
                    .frame(width: 136, height: 136)

                VStack(spacing: 4) {
                    Text("\(score.totalScore)")
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(a11y.isReduceMotionEnabled ? .identity : .numericText())
                    SettingsPillBadge(text: score.gradeLabel, color: accent)
                }
            }
            .frame(width: 164, height: 164)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Text("Today's Screen Score")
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
                    color: DesignTokens.accentTeal
                )
                scoreBar(
                    title: "Break Adherence",
                    detail: "\(stats.skippedBreaks) skipped · \(stats.advanceSkipsUsed) advance",
                    value: score.breakAdherenceScore,
                    maxValue: 40,
                    color: DesignTokens.accentMint
                )

                Text("Advance skips cost 4 points; regular skips cost 6. Staying near your natural \(coordinator.settings.workIntervalMinutes)-minute focus window maximizes recovery.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .background {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            if a11y.isReduceTransparencyEnabled {
                shape.fill(OpticalCapabilities.opaqueFaceColor(for: colorScheme))
            } else {
                shape
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.76))
                    .background(shape.fill(.regularMaterial))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [accent.opacity(0.32), Color.white.opacity(colorScheme == .dark ? 0.08 : 0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.07), radius: 14, x: 0, y: 6)
    }

    private func scoreBar(title: String, detail: String, value: Int, maxValue: Int, color: Color) -> some View {
        let ratio = max(0, min(1, CGFloat(value) / CGFloat(max(1, maxValue))))
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                Text("· \(detail)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(value)/\(maxValue)")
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
                        .frame(width: max(6, geo.size.width * ratio))
                        .animation(a11y.isReduceMotionEnabled ? nil : MotionTokens.customOpen, value: ratio)
                }
            }
            .frame(height: 7)
        }
    }

    // MARK: - KPI Card

    private func metricCard(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsIconBadge(symbol: icon, color: color, size: 28, isActive: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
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
        .glassCard(cornerRadius: 15, padding: 14)
    }

    // MARK: - 7-Day Trend Card

    private func trendCard(recent: [DailyStats], selectedDay: DailyStats) -> some View {
        let selectedScore = ScreenScoreCalculator.calculate(
            stats: selectedDay,
            targetIntervalMinutes: coordinator.settings.workIntervalMinutes
        )

        return SettingsSectionCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("7-Day Screen Score Trend")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                        Text("Consistent short breaks compound into calmer, sharper afternoons.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        SettingsPillBadge(
                            text: String(selectedDay.dateKey.suffix(5)),
                            color: .secondary
                        )
                        SettingsPillBadge(
                            text: "\(selectedScore.totalScore) · \(selectedScore.gradeLabel)",
                            color: DesignTokens.scoreColor(for: selectedScore.totalScore)
                        )
                    }
                }

                Chart {
                    RuleMark(y: .value("Goal", 80))
                        .foregroundStyle(DesignTokens.accentMint.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    ForEach(recent) { day in
                        let dayScore = ScreenScoreCalculator.calculate(
                            stats: day,
                            targetIntervalMinutes: coordinator.settings.workIntervalMinutes
                        ).totalScore
                        let label = String(day.dateKey.suffix(5))

                        AreaMark(
                            x: .value("Day", label),
                            y: .value("Score", dayScore)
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
                            y: .value("Score", dayScore)
                        )
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .foregroundStyle(DesignTokens.softGradient)

                        PointMark(
                            x: .value("Day", label),
                            y: .value("Score", dayScore)
                        )
                        .symbolSize(day.dateKey == selectedDay.dateKey ? 78 : 34)
                        .foregroundStyle(
                            day.dateKey == selectedDay.dateKey
                                ? DesignTokens.scoreColor(for: dayScore)
                                : DesignTokens.accentTeal.opacity(0.75)
                        )
                    }
                }
                .chartYScale(domain: 0...100)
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
                .frame(height: 185)

                // Day selector pills
                HStack(spacing: 6) {
                    ForEach(recent) { day in
                        let dayScore = ScreenScoreCalculator.calculate(
                            stats: day,
                            targetIntervalMinutes: coordinator.settings.workIntervalMinutes
                        ).totalScore
                        let active = day.dateKey == selectedDay.dateKey
                        Button {
                            withAnimation(MotionTokens.settingsGridAndStep) {
                                selectedDayKey = day.dateKey
                            }
                        } label: {
                            Text("\(String(day.dateKey.suffix(5)))  \(dayScore)")
                                .font(.system(size: 10.5, weight: active ? .bold : .medium, design: .rounded))
                                .monospacedDigit()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(active ? DesignTokens.scoreColor(for: dayScore).opacity(0.18) : Color.clear)
                                )
                                .foregroundStyle(active ? DesignTokens.scoreColor(for: dayScore) : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }
            .padding(.vertical, 10)
        }
    }

    // MARK: - Usage List Card

    private func usageListCard(
        title: String,
        icon: String,
        accent: Color,
        items: [(name: String, seconds: Int)],
        emptyText: String
    ) -> some View {
        SettingsSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    SettingsIconBadge(symbol: icon, color: accent, size: 24, isActive: true)
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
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
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(row.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(TimeFormatting.formatDurationSummary(row.seconds))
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
                        }
                    }
                }
            }
            .padding(.bottom, 10)
        }
    }

    private func animateRing(to target: CGFloat) {
        let clamped = max(0, min(1, target))
        if a11y.isReduceMotionEnabled {
            ringProgress = clamped
        } else {
            withAnimation(MotionTokens.postureSettle.delay(0.08)) {
                ringProgress = clamped
            }
        }
    }

    private func topApps(from stats: DailyStats) -> [(name: String, seconds: Int)] {
        stats.appUsageSeconds
            .map { (key, secs) in (name: stats.appDisplayNames[key] ?? key, seconds: secs) }
            .sorted { $0.seconds > $1.seconds }
    }

    private func topWebsites(from stats: DailyStats) -> [(name: String, seconds: Int)] {
        stats.websiteUsageSeconds
            .map { (key, secs) in (name: key, seconds: secs) }
            .sorted { $0.seconds > $1.seconds }
    }
}
