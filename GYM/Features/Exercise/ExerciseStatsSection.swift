import Charts
import SwiftUI

/// "Статистика" block of the exercise screen: last time, best result, progress chart, recent sessions.
struct ExerciseStatsSection: View {
    let stats: ExerciseStats
    let style: ExerciseStyle

    @Environment(\.theme) private var theme

    /// Sessions shown on the chart (the most recent ones).
    private static let chartLimit = 30
    private static let historyLimit = 5

    /// Exercises done without any weight are tracked by reps instead of kilograms.
    private var usesReps: Bool { (stats.bestWeight ?? 0) <= 0 }

    /// The words of a past workout follow how the exercise was recorded that day.
    private func style(of point: ExerciseStatPoint) -> ExerciseStyle {
        var style = style
        style.options = point.options
        return style
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Статистика")
            if let last = stats.last {
                lastTimeCard(last)
                tiles
                let points = chartPoints
                if points.count >= 2 {
                    chartCard(points)
                }
                if stats.sessionsCount >= 2 {
                    historyCard
                }
            } else {
                emptyCard
            }
        }
    }

    // MARK: Empty

    private var emptyCard: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.textTertiary)
                .accessibilityHidden(true)
            Text("Здесь появится история, когда выполнишь упражнение")
                .font(.subheadline)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .gymCard()
    }

    // MARK: Last time

    private func lastTimeCard(_ point: ExerciseStatPoint) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Прошлый раз")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.textSecondary)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                Text(Fmt.relativeDay(point.date))
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if point.options.isComplex || ExerciseText.isUniform(point.sets) {
                Text(ExerciseText.planSummary(point.sets, style(of: point)))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(point.sets.enumerated()), id: \.offset) { index, set in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(theme.textTertiary)
                                .frame(minWidth: 22, alignment: .leading)
                            Text(Fmt.setLine(set, style(of: point)))
                                .font(.body.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(theme.textPrimary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .gymCard()
    }

    // MARK: Tiles

    private var tiles: some View {
        HStack(alignment: .top, spacing: 10) {
            if stats.isComplexOnly {
                // No numbers, only how often it was done.
            } else if usesReps {
                tile(value: (stats.bestReps ?? 0) > 0 ? "\(stats.bestReps ?? 0)" : "–", label: style.timed ? "Макс. секунд" : "Макс. повторений")
            } else {
                tile(value: Fmt.weightLabel(stats.bestWeight ?? 0, bodyweight: style.bodyweight), label: "Лучший вес")
            }
            tile(
                value: "\(stats.sessionsCount)",
                label: Fmt.plural(stats.sessionsCount, "Тренировка", "Тренировки", "Тренировок")
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .gymCard(padding: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }

    // MARK: Chart

    private struct ChartPoint: Identifiable {
        let id: UUID
        /// Position on the x axis: sessions are spaced evenly, oldest first.
        let index: Int
        let date: Date
        let value: Double
    }

    private var chartPoints: [ChartPoint] {
        // A complex or a set to failure without a count has no value to draw.
        let measured = stats.points.filter { !$0.options.isComplex && (!usesReps || $0.topReps > 0) }
        return measured.suffix(Self.chartLimit).enumerated().map { offset, point in
            ChartPoint(
                id: point.id,
                index: offset,
                date: point.date,
                value: usesReps ? Double(point.topReps) : point.topWeight
            )
        }
    }

    private var chartTitle: String {
        if usesReps { return style.timed ? "Макс. секунд за тренировку" : "Макс. повторений за тренировку" }
        return style.bodyweight ? "Доп. вес за тренировку, кг" : "Лучший вес за тренировку, кг"
    }

    private func chartCard(_ points: [ChartPoint]) -> some View {
        let yRange = yDomain(points)
        return VStack(alignment: .leading, spacing: 12) {
            Text(chartTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Chart(points) { point in
                LineMark(
                    x: .value("Тренировка", Double(point.index)),
                    y: .value("Результат", point.value)
                )
                .foregroundStyle(theme.tint)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(
                    x: .value("Тренировка", Double(point.index)),
                    y: .value("Результат", point.value)
                )
                .foregroundStyle(theme.tint)
                .symbolSize(points.count > 16 ? 22 : 40)
            }
            .chartXScale(domain: -0.4...(Double(points.count - 1) + 0.4))
            .chartYScale(domain: yRange)
            .chartXAxis {
                AxisMarks(values: xTicks(count: points.count)) { value in
                    AxisGridLine()
                        .foregroundStyle(theme.stroke)
                    AxisValueLabel(anchor: xLabelAnchor(value, count: points.count)) {
                        if let index = xIndex(value), points.indices.contains(index) {
                            Text(Fmt.shortDate(points[index].date))
                                .font(.caption2)
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: yTicks(yRange)) { value in
                    AxisGridLine()
                        .foregroundStyle(theme.stroke)
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(Fmt.weight(number))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .frame(height: 160)
            .accessibilityLabel("График. \(chartTitle)")
        }
        .gymCard()
    }

    private func xIndex(_ value: AxisValue) -> Int? {
        value.as(Double.self).map { Int($0.rounded()) }
    }

    /// Dates under the first, the middle and the last session (under every one while there are at most three).
    private func xTicks(count: Int) -> [Double] {
        guard count > 1 else { return [0] }
        let last = count - 1
        switch count {
        case ...3: return (0...last).map(Double.init)
        case 4: return [0, Double(last)]
        default: return [0, Double(last / 2), Double(last)]
        }
    }

    /// With many sessions the outer points sit close to the card edges: their labels grow inwards
    /// so a date is never cut off. With two or three points there is room to centre every label.
    private func xLabelAnchor(_ value: AxisValue, count: Int) -> UnitPoint {
        guard count > 3, let index = xIndex(value) else { return .top }
        if index <= 0 { return .topLeading }
        if index >= count - 1 { return .topTrailing }
        return .top
    }

    /// Value range with some air above and below, so a flat line does not stick to an edge.
    private func yDomain(_ points: [ChartPoint]) -> ClosedRange<Double> {
        let values = points.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let padding = max((high - low) * 0.2, usesReps ? 1 : 2.5)
        return max(0, low - padding)...(high + padding)
    }

    /// At most five round grid values inside the range (whole numbers for reps).
    private func yTicks(_ range: ClosedRange<Double>) -> [Double] {
        let steps: [Double] = usesReps
            ? [1, 2, 5, 10, 20, 50, 100, 200, 500]
            : [0.5, 1, 2.5, 5, 10, 20, 25, 50, 100, 200, 500]
        let span = range.upperBound - range.lowerBound
        let step = steps.first { span / $0 <= 4 } ?? 500
        var ticks: [Double] = []
        var value = (range.lowerBound / step).rounded(.up) * step
        while value <= range.upperBound + 0.0001, ticks.count < 8 {
            ticks.append(value)
            value += step
        }
        return ticks
    }

    // MARK: History

    private var historyCard: some View {
        let recent = Array(stats.points.suffix(Self.historyLimit).reversed())
        return VStack(alignment: .leading, spacing: 0) {
            Text("Последние тренировки")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textSecondary)
                .padding(.bottom, 4)
            ForEach(Array(recent.enumerated()), id: \.element.id) { index, point in
                if index > 0 {
                    Rectangle()
                        .fill(theme.stroke)
                        .frame(height: 1)
                }
                historyRow(point)
                    .padding(.vertical, 10)
            }
        }
        .gymCard(padding: Metrics.cardPadding)
    }

    private func historyRow(_ point: ExerciseStatPoint) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(Fmt.relativeDay(point.date))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Text(ExerciseText.setsDetail(point.sets, style(of: point)))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
