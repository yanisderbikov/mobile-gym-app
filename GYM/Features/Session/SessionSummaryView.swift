import SwiftUI

/// Shown in the same full-screen cover right after a workout was finished and recorded.
struct SessionSummaryView: View {
    let summary: SessionSummary
    let onDone: () -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                hero
                tiles
                if !summary.records.isEmpty {
                    records
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.top, 32)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Готово", action: onDone)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, Metrics.screenPadding)
                .padding(.vertical, 12)
                .background(theme.background, ignoresSafeAreaEdges: .bottom)
        }
        .screenBackground()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72, weight: .semibold))
                .foregroundStyle(theme.positive)
                .accessibilityHidden(true)
            Text(theme.heading("Тренировка записана"))
                .font(.title2.weight(.bold))
                .foregroundStyle(theme.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(summary.session.title)
                .font(.headline)
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if !summary.isComplexOnly {
                Text("Веса и подходы запомнены — в следующий раз упражнения начнутся с них.")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Totals

    private var tiles: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                tile(value: Fmt.durationWords(summary.duration), caption: "Время")
                if summary.isComplexOnly {
                    tile(value: "\(summary.exercisesDone)", caption: "Комплексы")
                } else {
                    tile(value: "\(summary.doneSets) из \(summary.totalSets)", caption: "Подходы")
                }
            }
            if !summary.isComplexOnly {
                GridRow {
                    tile(value: "\(summary.totalReps)", caption: "Повторения")
                    tile(value: Fmt.volume(summary.volumeKg), caption: "Поднято")
                }
            }
        }
    }

    private func tile(value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(caption)
                .font(.footnote)
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .gymCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(value)
    }

    // MARK: Records

    private var records: some View {
        VStack(spacing: 10) {
            SectionTitle(summary.records.count == 1 ? "Новый рекорд" : "Новые рекорды")
            ForEach(summary.records) { record in
                recordRow(record)
            }
        }
    }

    private func recordRow(_ record: SessionRecord) -> some View {
        let exercise = store.exercise(record.exerciseID)
        let values = recordValues(record, exercise: exercise)
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.name)
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Было: \(values.previous)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(values.new)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
        }
        .gymCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Новый рекорд. \(exercise.name)")
        .accessibilityValue("\(values.new), было \(values.previous)")
    }

    /// New and previous best of a record: kilograms for weight records, reps otherwise.
    private func recordValues(_ record: SessionRecord, exercise: ExerciseDef) -> (new: String, previous: String) {
        let bodyweight = exercise.isBodyweight
        switch record.kind {
        case .weight:
            let prefix = bodyweight ? "+" : ""
            let new = "\(prefix)\(Fmt.weight(record.value)) кг"
            let previous: String
            if record.previous > 0 {
                previous = "\(prefix)\(Fmt.weight(record.previous)) кг"
            } else {
                previous = bodyweight ? "без веса" : "0 кг"
            }
            return (new, previous)
        case .reps:
            return (
                exercise.countLabel(Int(record.value.rounded())),
                exercise.countLabel(Int(record.previous.rounded()))
            )
        }
    }
}
