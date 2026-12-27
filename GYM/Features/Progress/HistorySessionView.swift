import SwiftUI

/// A finished workout from the history.
struct HistorySessionView: View {
    let sessionID: UUID

    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    /// Copy of the record, so the screen keeps its content while it slides away after the record was deleted.
    @State private var snapshot: WorkoutSession?
    @State private var isConfirmingDelete = false

    var body: some View {
        let stored = store.historySession(sessionID)
        let shown = stored ?? snapshot

        Group {
            if let shown {
                HistorySessionContent(session: shown, summary: store.summary(for: shown))
            } else {
                missing
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
        .gymInlineTitle(shown?.title ?? "Тренировка")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.warning()
                    isConfirmingDelete = true
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Удалить запись")
                .disabled(stored == nil)
            }
        }
        .confirmationDialog(
            "Удалить запись о тренировке?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                Haptics.medium()
                // The screen closes itself as soon as the record is gone (see the task below).
                store.deleteHistorySession(sessionID)
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Статистика упражнений изменится.")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear {
            if snapshot == nil { snapshot = stored }
        }
        .task(id: stored == nil) {
            guard store.historySession(sessionID) == nil else { return }
            if snapshot == nil {
                // Opened for a record that no longer exists: let the push animation finish before going back.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
            }
            dismiss()
        }
    }

    private var missing: some View {
        // No button here: the screen goes back by itself, and the navigation bar still has the back arrow.
        EmptyStateView(
            systemImage: "tray",
            title: "Запись не найдена",
            message: "Похоже, эту тренировку удалили из истории."
        )
    }
}

// MARK: - Content

private struct HistorySessionContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    let session: WorkoutSession
    let summary: SessionSummary

    /// The navigation bar cuts long names, so they are repeated in full under the date.
    private var showsFullTitle: Bool { session.title.count > 18 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                tiles
                if !summary.records.isEmpty {
                    records
                }
                exercises
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ProgressDates.sessionRange(start: session.startedAt, end: session.finishedAt))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if showsFullTitle {
                Text(session.title)
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var tiles: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ProgressStatTile(value: Fmt.durationWords(summary.duration), caption: "Время")
                if summary.isComplexOnly {
                    ProgressStatTile(value: "\(summary.exercisesDone)", caption: "Комплексы")
                } else {
                    ProgressStatTile(value: "\(summary.doneSets) из \(summary.totalSets)", caption: "Подходы")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !summary.isComplexOnly {
                HStack(spacing: 10) {
                    ProgressStatTile(value: "\(summary.totalReps)", caption: "Повторения")
                    ProgressStatTile(value: Fmt.volume(summary.volumeKg), caption: "Поднято")
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var records: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(summary.records.count == 1 ? "Новый рекорд" : "Новые рекорды")
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(summary.records.enumerated()), id: \.element.id) { index, record in
                    if index > 0 {
                        HistorySessionDivider()
                    }
                    HistorySessionRecordRow(record: record, exercise: store.exercise(record.exerciseID))
                }
            }
            .gymCard()
        }
    }

    private var exercises: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Упражнения")
                .padding(.horizontal, 4)
            if session.exercises.isEmpty {
                Text("В этой тренировке не было упражнений.")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .gymCard()
            } else {
                ForEach(session.exercises) { exercise in
                    HistorySessionExerciseCard(exercise: exercise)
                }
            }
        }
    }
}

private struct HistorySessionDivider: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Rectangle()
            .fill(theme.stroke)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Record

/// "Присед со штангой — 85 кг, было 82,5 кг".
private struct HistorySessionRecordRow: View {
    @Environment(\.theme) private var theme
    let record: SessionRecord
    let exercise: ExerciseDef

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "trophy.fill")
                .font(.headline)
                .foregroundStyle(theme.positive)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.name)
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        newValue
                        oldValue
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        newValue
                        oldValue
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var newValue: some View {
        Text(newText)
            .font(.title3.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(theme.textPrimary)
            .lineLimit(1)
    }

    private var oldValue: some View {
        Text(oldText)
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(theme.textSecondary)
            .lineLimit(1)
    }

    private var newText: String {
        switch record.kind {
        case .weight: return Fmt.weightLabel(record.value, bodyweight: exercise.isBodyweight)
        case .reps: return exercise.countLabel(Int(record.value.rounded()))
        }
    }

    private var oldText: String {
        switch record.kind {
        case .weight:
            guard record.previous > 0 || !exercise.isBodyweight else { return "было без веса" }
            return "было \(Fmt.weightLabel(record.previous, bodyweight: exercise.isBodyweight))"
        case .reps:
            return "было \(exercise.countLabel(Int(record.previous.rounded())))"
        }
    }
}

// MARK: - Exercise

/// One exercise of the workout: the name opens its statistics, below are all its sets.
private struct HistorySessionExerciseCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    let exercise: SessionExercise

    var body: some View {
        let definition = store.exercise(exercise.exerciseID)

        VStack(alignment: .leading, spacing: 6) {
            NavigationLink(value: Route.exerciseStats(exercise.exerciseID)) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(definition.name)
                            .font(.headline)
                            .foregroundStyle(theme.textPrimary)
                            .lineLimit(3)
                            .minimumScaleFactor(0.8)
                            .multilineTextAlignment(.leading)
                        if let replacedID = exercise.replacedExerciseID {
                            Text("Замена упражнения «\(store.exercise(replacedID).name)»")
                                .font(.caption)
                                .foregroundStyle(theme.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        // Said once for the exercise: repeated in every row it would push the check marks down.
                        if exercise.options.perSide {
                            Text("Повторы \(definition.muscle.side)")
                                .font(.caption)
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ProgressChevron()
                }
                .frame(minHeight: Metrics.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(CardButtonStyle())
            .accessibilityHint("Открыть статистику упражнения")

            HistorySessionDivider()

            VStack(spacing: 0) {
                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                    HistorySessionSetRow(
                        number: index + 1,
                        set: set,
                        style: definition.style(ExerciseOptions(isComplex: exercise.options.isComplex))
                    )
                }
            }
        }
        .gymCard()
    }
}

/// "1   80 кг × 8   ✓"; a set that was skipped is dimmed and marked "не выполнен".
private struct HistorySessionSetRow: View {
    @Environment(\.theme) private var theme
    let number: Int
    let set: SessionSet
    let style: ExerciseStyle

    var body: some View {
        let line = Fmt.setLine(set.spec, style)

        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                index
                value(line)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 0)
                status
            }
            // Very large text: the status moves under the value instead of squeezing it.
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                index
                VStack(alignment: .leading, spacing: 2) {
                    value(line)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    status
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(style.options.isComplex ? "" : "Подход \(number): ")\(line), \(set.isDone ? "выполнен" : "не выполнен")")
    }

    @ViewBuilder
    private var index: some View {
        if !style.options.isComplex {
            Text("\(number)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .frame(minWidth: 24, alignment: .leading)
        }
    }

    private func value(_ line: String) -> some View {
        Text(line)
            .font(.body.weight(set.isDone ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(set.isDone ? theme.textPrimary : theme.textSecondary)
    }

    @ViewBuilder
    private var status: some View {
        if set.isDone {
            Image(systemName: "checkmark")
                .font(.footnote.weight(.bold))
                .foregroundStyle(theme.positive)
        } else {
            Text("не выполнен")
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
        }
    }
}
