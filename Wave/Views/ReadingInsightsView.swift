import SwiftUI
import SwiftData
import Charts

struct ReadingInsightsView: View {
    @Query(sort: \ReadingStats.date, order: .reverse) private var allStats: [ReadingStats]
    @Query private var readingProgress: [ReadingProgress]
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) private var theme: ReadingTheme = .light
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var statCardLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
    }

    private var last7DaysStats: [ReadingStats] {
        let sevenDaysAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return allStats.filter { $0.date >= sevenDaysAgo }.sorted { $0.date < $1.date }
    }

    private var weeklyArticles: Int {
        last7DaysStats.reduce(0) { $0 + $1.articlesRead }
    }

    private var weeklyMinutes: Int {
        last7DaysStats.reduce(0) { $0 + $1.readingMinutes }
    }

    private var currentStreak: Int {
        // Count consecutive days with articles read, starting from today
        var streak = 0
        let today = Calendar.current.startOfDay(for: Date())
        for dayOffset in 0..<365 {
            guard let checkDate = Calendar.current.date(byAdding: .day, value: -dayOffset, to: today) else { break }
            if allStats.contains(where: { Calendar.current.isDate($0.date, inSameDayAs: checkDate) && $0.articlesRead > 0 }) {
                streak += 1
            } else if dayOffset > 0 { // Allow today to not have reads yet
                break
            }
        }
        return streak
    }

    private var allCategoryTotals: [(category: String, count: Int)] {
        var totals: [String: Int] = [:]
        for stat in allStats {
            for (cat, count) in stat.categories {
                totals[cat, default: 0] += count
            }
        }
        return totals.sorted { $0.value > $1.value }.map { (category: $0.key, count: $0.value) }
    }

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.lg) {
                    // Summary stat cards
                    statCardLayout {
                        InsightStatCard(
                            title: String(localized: "Diese Woche"),
                            value: "\(weeklyArticles)",
                            subtitle: String(localized: "Artikel"),
                            icon: "doc.text.fill"
                        )
                        InsightStatCard(
                            title: String(localized: "Lesezeit"),
                            value: "\(weeklyMinutes)",
                            subtitle: String(localized: "Min."),
                            icon: "clock.fill"
                        )
                        InsightStatCard(
                            title: String(localized: "Serie"),
                            value: "\(currentStreak)",
                            subtitle: String(localized: "Tage"),
                            icon: "flame.fill"
                        )
                    }

                    // Weekly activity bar chart
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                        Text("Wochenaktivität")
                            .font(.callout.weight(.semibold))

                        Chart(chartData, id: \.date) { item in
                            BarMark(
                                x: .value("Tag", item.date, unit: .day),
                                y: .value("Artikel", item.articlesRead)
                            )
                            .foregroundStyle(DesignTokens.Colors.accent.gradient)
                            .cornerRadius(4)
                        }
                        .frame(height: 200)
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                            }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading)
                        }
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)

                    // Category breakdown
                    if !allCategoryTotals.isEmpty {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                            Text("Kategorien")
                                .font(.callout.weight(.semibold))

                            ForEach(allCategoryTotals.prefix(5), id: \.category) { item in
                                HStack {
                                    Text(FeedCategory.displayName(for: item.category))
                                        .font(.subheadline)
                                    Spacer()
                                    Text(verbatim: "\(item.count)")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)
                    }

                    // Empty state
                    if allStats.isEmpty {
                        ContentUnavailableView(
                            "Noch keine Leseaktivität",
                            systemImage: "chart.bar",
                            description: Text("Lies Artikel, um deine Statistiken zu sehen.")
                        )
                    }
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle("Deine Leseaktivität")
    }

    /// Generate chart data for last 7 days, filling in missing days with 0
    private var chartData: [ReadingStats] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).reversed().map { daysAgo in
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            if let existing = last7DaysStats.first(where: { calendar.isDate($0.date, inSameDayAs: date) }) {
                return existing
            }
            return ReadingStats(date: date) // Empty placeholder
        }
    }
}

// MARK: - Stat Card Component

private struct InsightStatCard: View {
    let title: String
    let value: String
    let subtitle: String
    let icon: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(DesignTokens.Colors.accent)
            Text(value)
                .font(.title2.bold())
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .glassCard(padding: false)
    }
}
