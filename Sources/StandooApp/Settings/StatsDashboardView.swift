import Accessibility
import Charts
import StandooCore
import SwiftUI

struct StatsDashboardView: View {
    @ObservedObject var coordinator: AppCoordinator

    @ScaledMetric(relativeTo: .title) private var scoreGaugeSize: CGFloat = 118

    var body: some View {
        let stats = coordinator.todayStats
        let score = coordinator.currentScore
        let recent = coordinator.recentSevenDaysStats()
        let activeDays: [(day: DailyStats, score: Int, spokenDate: String)] = recent.compactMap { day in
            let breakdown = ScreenScoreCalculator.calculate(
                stats: day,
                targetIntervalMinutes: coordinator.settings.workIntervalMinutes
            )
            guard breakdown.hasActivity else { return nil }
            return (day: day, score: breakdown.totalScore, spokenDate: Self.spokenDate(from: day.dateKey))
        }

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Stats & Screen Score")
                            .font(DesignTokens.Typography.sectionTitle)
                            .accessibilityAddTraits(.isHeader)
                        Text("Today · \(stats.dateKey)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        coordinator.refreshRecentStats()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .minimumHitTarget()
                }

                // Score hero card
                HStack(spacing: 24) {
                    ZStack {
                        Circle()
                            .stroke(DesignTokens.controlTrack, lineWidth: 12)
                            .decorativeAccessibilityHidden()
                        Circle()
                            .trim(from: 0, to: score.hasActivity ? CGFloat(score.totalScore) / 100.0 : 0)
                            .stroke(
                                score.hasActivity ? DesignTokens.scoreColor(for: score.totalScore) : Color.secondary.opacity(0.25),
                                style: StrokeStyle(lineWidth: 12, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .decorativeAccessibilityHidden()
                        VStack(spacing: 2) {
                            Text(score.hasActivity ? "\(score.totalScore)" : "--")
                                .font(DesignTokens.Typography.scoreValue)
                                .monospacedDigit()
                            Text(score.gradeLabel)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: scoreGaugeSize, height: scoreGaugeSize)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Screen Score")
                    .accessibilityValue(score.hasActivity ? "\(score.totalScore) out of 100, \(score.gradeLabel)" : score.gradeLabel)

                    VStack(alignment: .leading, spacing: 12) {
                        scoreBar(title: "Session Discipline", value: score.sessionDisciplineScore, max: 60, color: DesignTokens.textTeal, hasActivity: score.hasActivity)
                        scoreBar(title: "Break Adherence", value: score.breakAdherenceScore, max: 40, color: DesignTokens.textMint, hasActivity: score.hasActivity)
                        Text("Advance skips deduct 4 points; regular skips deduct 6 points. Keep sessions close to your \(coordinator.settings.workIntervalMinutes)m rhythm.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .glassCard(cornerRadius: 16, padding: 18)

                // Key metrics grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    metricCard(title: "Screen Time", value: TimeFormatting.formatDurationSummary(stats.totalActiveSeconds), icon: "display")
                    metricCard(title: "Breaks Taken", value: "\(stats.completedBreaks)", icon: "checkmark.circle")
                    metricCard(title: "Stand Breaks", value: "\(stats.standBreaksCompleted)", icon: "figure.stand")
                    metricCard(title: "Longest Session", value: TimeFormatting.formatDurationSummary(score.longestSessionSeconds), icon: "flame")
                }

                // 7-day Screen Score trend chart with Audio Graphs support
                VStack(alignment: .leading, spacing: 10) {
                    Text("7-Day Screen Score Trend")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if activeDays.isEmpty {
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
                        .padding(.vertical, 12)
                    } else {
                        Chart {
                            ForEach(activeDays, id: \.day.id) { entry in
                                BarMark(
                                    x: .value("Day", String(entry.day.dateKey.suffix(5))),
                                    y: .value("Score", entry.score)
                                )
                                .foregroundStyle(DesignTokens.scoreColor(for: entry.score).gradient)
                                .cornerRadius(5)
                                .accessibilityLabel(entry.spokenDate)
                                .accessibilityValue("\(entry.score) out of 100")
                            }
                        }
                        .chartYScale(domain: 0...100)
                        .frame(minHeight: 170)
                        .accessibilityChartDescriptor(
                            SevenDayScoreChartDescriptor(
                                entries: activeDays.map { ($0.spokenDate, $0.score) }
                            )
                        )
                    }
                }
                .glassCard(cornerRadius: 14, padding: 16)

                // Top Apps & Websites side by side
                HStack(alignment: .top, spacing: 14) {
                    usageListCard(
                        title: "Active Apps",
                        items: topApps(from: stats),
                        emptyText: "App usage appears as you focus."
                    )
                    usageListCard(
                        title: "Website Domains",
                        items: topWebsites(from: stats),
                        emptyText: "Enable browsers below to track domains only."
                    )
                }

                // Browser tracking opt-in privacy toggles
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Browser Domain Tracking (Privacy-First)")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Toggle("Track App Usage", isOn: $coordinator.settings.trackAppUsage)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    Text("Only website hostnames (e.g., docs.apple.com) are stored locally. Full URLs and paths are never saved.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach($coordinator.settings.browserTracking) { $browser in
                            Toggle(browser.displayName, isOn: $browser.isEnabled)
                                .controlSize(.small)
                        }
                    }
                }
                .glassCard(cornerRadius: 14, padding: 16)
            }
            .padding(22)
        }
    }

    private func scoreBar(title: String, value: Int, max: Int, color: Color, hasActivity: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(hasActivity ? "\(value) / \(max)" : "-- / \(max)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: hasActivity ? Double(value) : 0, total: Double(max))
                .tint(hasActivity ? color : .secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(hasActivity ? "\(value) out of \(max)" : "No activity yet")
    }

    private func metricCard(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(DesignTokens.Typography.calloutEmphasis)
                .foregroundStyle(DesignTokens.textTeal)
                .decorativeAccessibilityHidden()
            Text(value)
                .font(DesignTokens.Typography.metricValue)
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 12, padding: 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }

    private func usageListCard(title: String, items: [(name: String, seconds: Int)], emptyText: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if items.isEmpty {
                Text(emptyText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                let maxSec = max(1, items.first?.seconds ?? 1)
                ForEach(Array(items.prefix(6).enumerated()), id: \.offset) { _, row in
                    let formatted = TimeFormatting.formatDurationSummary(row.seconds)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(row.name).font(.caption.weight(.medium))
                            Spacer()
                            Text(formatted)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(row.seconds), total: Double(maxSec))
                            .tint(DesignTokens.textTeal)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.name)
                    .accessibilityValue(formatted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .glassCard(cornerRadius: 14, padding: 14)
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

    private static func spokenDate(from dateKey: String) -> String {
        if let date = keyParser.date(from: dateKey) {
            return spokenFormatter.string(from: date)
        }
        return dateKey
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
