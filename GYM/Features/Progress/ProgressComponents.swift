import SwiftUI

// MARK: - Segments

enum ProgressSegment: String, CaseIterable, Identifiable {
    case history
    case exercises

    var id: String { rawValue }

    var title: String {
        switch self {
        case .history: return "История"
        case .exercises: return "Упражнения"
        }
    }
}

/// Two-segment switch drawn with the theme colours (the system segmented control ignores them).
struct ProgressSegmentControl: View {
    @Environment(\.theme) private var theme
    @Binding var selection: ProgressSegment
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ProgressSegment.allCases) { segment in
                let isSelected = segment == selection
                Button {
                    guard !isSelected else { return }
                    Haptics.light()
                    selection = segment
                } label: {
                    Text(segment.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(isSelected ? theme.onAccent : theme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTap)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: Metrics.controlRadius - 4, style: .continuous)
                                    .fill(theme.accent)
                                    .padding(4)
                                    .matchedGeometryEffect(id: "selection", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background(theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
                .strokeBorder(theme.stroke, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .animation(.easeOut(duration: 0.18), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }
}

// MARK: - Stat tile

/// Compact card with a number and a caption under it. Put several into an `HStack` for equal widths.
struct ProgressStatTile: View {
    @Environment(\.theme) private var theme
    let value: String
    let caption: String
    /// VoiceOver text; defaults to "caption: value".
    var spokenText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        // Without this a stack that gets a fixed height shrinks scalable text instead of using the free space.
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .gymCard(padding: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenText ?? "\(caption): \(value)")
    }
}

/// Small arrow that marks a card as tappable.
struct ProgressChevron: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.textTertiary)
            .accessibilityHidden(true)
    }
}

/// First row of a tappable card: the name on the left, the arrow on its first line.
struct ProgressCardTitle: View {
    @Environment(\.theme) private var theme
    let text: String
    var lineLimit = 2

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(text)
                .font(.headline)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(lineLimit)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            ProgressChevron()
        }
    }
}

// MARK: - History card

/// A finished workout in the history list: title, "Вчера · 52 мин", "12 подходов · 3,4 т".
struct ProgressHistoryCard: View {
    @Environment(\.theme) private var theme
    let row: ProgressOverview.SessionRow
    /// Start of the current day.
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressCardTitle(text: row.title)
                .padding(.bottom, 2)
            detail("\(Fmt.relativeDay(row.date, now: today)) · \(Fmt.durationWords(row.duration))")
            detail(row.isComplexOnly ? "Комплекс" : "\(Fmt.sets(row.doneSets)) · \(Fmt.volume(row.volumeKg))")
        }
        // Without this a stack that gets a fixed height shrinks scalable text instead of using the free space.
        .fixedSize(horizontal: false, vertical: true)
        .gymCard()
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }
}

// MARK: - Exercise card

/// An exercise with statistics: name, what was done last time and the personal record.
/// Reads its own statistics, so only the rows that are on screen walk the history.
struct ProgressExerciseCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let exerciseID: String
    /// Start of the current day.
    let today: Date

    var body: some View {
        let exercise = store.exercise(exerciseID)
        let stats = store.stats(for: exerciseID)
        let record = Self.recordText(stats, exercise: exercise)

        VStack(alignment: .leading, spacing: 8) {
            ProgressCardTitle(text: exercise.name, lineLimit: 3)

            Group {
                if typeSize >= .xLarge {
                    // Large text: one column, so nothing has to be squeezed next to the record.
                    VStack(alignment: .leading, spacing: 2) {
                        lastTime(stats.last, exercise: exercise)
                        if let record {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                recordCaption
                                recordValue(record)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        }
                    }
                } else {
                    HStack(alignment: .lastTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            lastTime(stats.last, exercise: exercise)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let record {
                            VStack(alignment: .trailing, spacing: 2) {
                                recordCaption
                                recordValue(record)
                            }
                            .lineLimit(1)
                            .fixedSize()
                        }
                    }
                }
            }
            .font(.subheadline)
            .monospacedDigit()
        }
        // Without this a stack that gets a fixed height shrinks scalable text instead of using the free space.
        .fixedSize(horizontal: false, vertical: true)
        .gymCard()
    }

    /// "Прошлый раз · Вчера" and under it "80 кг × 8 · 4 подхода". Two short lines on purpose:
    /// together they do not fit into one line on an iPhone, and a wrapped line breaks in ugly places.
    @ViewBuilder
    private func lastTime(_ last: ExerciseStatPoint?, exercise: ExerciseDef) -> some View {
        if let last {
            Text("Прошлый раз · \(Fmt.relativeDay(last.date, now: today))")
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            // One line that shrinks a little when needed: a wrapped line would end with a lonely "·".
            // "На каждую ногу" is left to the exercise screen: here it would shrink the numbers.
            Text(Fmt.planSummary(last.sets, exercise.style(ExerciseOptions(isComplex: last.options.isComplex))))
                .fontWeight(.medium)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var recordCaption: some View {
        Text("Рекорд")
            .foregroundStyle(theme.textSecondary)
    }

    private func recordValue(_ record: String) -> some View {
        Text(record)
            .fontWeight(.bold)
            .foregroundStyle(theme.textPrimary)
    }

    /// Heaviest weight ever, or the most reps in one set for exercises done without weight.
    private static func recordText(_ stats: ExerciseStats, exercise: ExerciseDef) -> String? {
        if let weight = stats.bestWeight, weight > 0 {
            return Fmt.weightLabel(weight, bodyweight: exercise.isBodyweight)
        }
        if let reps = stats.bestReps, reps > 0 {
            return exercise.isTimed ? exercise.countLabel(reps) : "\(reps) повт."
        }
        return nil
    }
}
