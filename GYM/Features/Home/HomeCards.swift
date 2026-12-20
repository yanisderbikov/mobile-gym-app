import SwiftUI

// Cards of the home screen: a workout, the running workout and a ready-made template.

/// One workout "плашка" of the home list: name, exercise count and when it was last done.
struct HomeWorkoutCard: View {
    @Environment(\.theme) private var theme

    let workout: Workout
    /// `true` while this workout is the one being performed right now.
    let isRunning: Bool
    /// "Сегодня / Вчера" is relative to this day.
    let today: Date

    private var subtitle: String {
        let count = workout.entries.isEmpty ? "Нет упражнений" : Fmt.exercises(workout.entries.count)
        let status: String
        if isRunning {
            status = "идёт сейчас"
        } else if let date = workout.lastPerformedAt {
            status = Fmt.relativeDay(date, now: today)
        } else {
            status = "ещё не выполнялась"
        }
        return "\(count) · \(status)"
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(workout.name)
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HomeChevron()
        }
        .frame(minHeight: Metrics.minTap)
        .gymCard()
    }
}

/// Shown on top of the home list while a workout is running: one tap brings the user back to it.
struct HomeResumeCard: View {
    @Environment(\.theme) private var theme

    let session: WorkoutSession
    let action: () -> Void

    private var progressText: String {
        let total = session.totalSets
        // Genitive after "из": "из 1 подхода", "из 3 подходов", "из 21 подхода".
        let word = Fmt.plural(total, "подхода", "подходов", "подходов")
        return "\(session.doneSets) из \(total) \(word)"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(theme.positive)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(theme.heading("Идёт тренировка"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    Text(session.title)
                        .font(.headline)
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.leading)

                    // Timer and progress side by side; one under the other when the text is large.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            timer
                            progress
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            timer
                            progress
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HomeChevron()
            }
            .gymCard(highlighted: true)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityHint("Вернуться к тренировке")
    }

    private var timer: some View {
        TimelineView(.periodic(from: session.startedAt, by: 1)) { context in
            Text(Fmt.duration(session.duration(now: context.date)))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        }
    }

    private var progress: some View {
        Text(progressText)
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(theme.textSecondary)
            .lineLimit(1)
    }
}

/// A ready-made workout offered on the empty home screen and in the "new workout" sheet.
struct HomePresetCard: View {
    @Environment(\.theme) private var theme

    let preset: WorkoutPreset

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(preset.name)
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
                Text(preset.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Fmt.exercises(preset.homeExerciseIDs.count))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.textTertiary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .foregroundStyle(theme.tint)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Metrics.minTap)
        .gymCard()
    }
}

/// Trailing "opens a screen" glyph of the home cards.
private struct HomeChevron: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.bold))
            .foregroundStyle(theme.textTertiary)
            .accessibilityHidden(true)
    }
}

extension WorkoutPreset {
    /// Exercises of the preset that really exist in the catalog (a stale id never becomes a nameless row).
    var homeExerciseIDs: [String] {
        exerciseIDs.filter { ExerciseCatalog.byID[$0] != nil }
    }
}
