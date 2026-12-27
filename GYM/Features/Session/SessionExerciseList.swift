import SwiftUI

/// The exercise cards of the active workout with their status: выполнено / в процессе / далее.
/// Scrolls between the header and the bottom panel and keeps the current exercise in view.
struct SessionExerciseList: View {
    let session: WorkoutSession
    /// The bottom panel is in input mode: taps here only close the keyboard.
    let isEditing: Bool
    /// An exercise that was just added and should be scrolled into view.
    let revealExerciseID: UUID?
    let onOpen: (UUID) -> Void
    let onAdd: () -> Void
    let onEndEditing: () -> Void

    @Environment(AppStore.self) private var store
    @State private var didInitialScroll = false

    private var currentID: UUID? { session.currentExercise?.id }

    var body: some View {
        if session.exercises.isEmpty {
            emptyState
        } else {
            list
        }
    }

    // MARK: List

    private var list: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(session.exercises) { exercise in
                    row(exercise)
                }
                addRow
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .contentMargins(.vertical, 6, for: .scrollContent)
            // While the keyboard is up, a tap anywhere in the list finishes the input.
            .simultaneousGesture(
                TapGesture().onEnded { onEndEditing() },
                including: isEditing ? .all : .subviews
            )
            .onChange(of: currentID) { _, id in
                scroll(proxy, to: id)
            }
            .onChange(of: revealExerciseID) { _, id in
                scroll(proxy, to: id)
            }
            .task(id: isEditing) {
                // The keyboard shrinks the list: bring the edited exercise back into view once it has settled.
                guard isEditing else { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                scroll(proxy, to: currentID)
            }
            .task {
                // Reopened in the middle of a long workout: start at the current exercise.
                guard !didInitialScroll else { return }
                didInitialScroll = true
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled, let id = currentID else { return }
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to id: UUID?) {
        guard let id else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    private func row(_ exercise: SessionExercise) -> some View {
        let definition = store.exercise(exercise.exerciseID)
        let card = SessionExerciseCard(
            name: definition.name,
            exercise: exercise,
            style: store.style(of: exercise),
            progress: session.progress(of: exercise.id)
        )
        return Button {
            if isEditing {
                onEndEditing()
            } else {
                onOpen(exercise.id)
            }
        } label: {
            card
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(definition.name)
        .accessibilityValue(card.spokenStatus)
        .accessibilityHint("Открыть упражнение")
        .gymListRow()
    }

    private var addRow: some View {
        Button {
            if isEditing {
                onEndEditing()
            } else {
                onAdd()
            }
        } label: {
            Label("Добавить упражнение", systemImage: "plus")
        }
        .buttonStyle(SecondaryButtonStyle())
        .gymListRow()
    }

    // MARK: Empty

    private var emptyState: some View {
        ScrollView {
            EmptyStateView(
                systemImage: "dumbbell",
                title: "Упражнений нет",
                message: "Добавь упражнение, чтобы продолжить тренировку."
            )
            .padding(.vertical, 48)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One "плашка" of the active workout: the name, how many sets are done and what the sets are.
private struct SessionExerciseCard: View {
    let name: String
    let exercise: SessionExercise
    let style: ExerciseStyle
    let progress: ExerciseProgress

    @Environment(\.theme) private var theme

    private var values: String {
        SessionText.setValues(exercise.sets.map(\.spec), style)
    }

    private var detail: String {
        guard !exercise.sets.isEmpty else { return "Нет подходов" }
        if style.options.isComplex { return "Без весов и подходов" }
        return "\(exercise.doneCount) из \(exercise.sets.count) · \(values)"
    }

    private var statusText: String {
        switch progress {
        case .done: return "Выполнено"
        case .current: return "В процессе"
        case .upcoming: return "Далее"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            statusIcon
                .font(.system(size: 24, weight: .semibold))
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        }
        .gymCard(highlighted: progress == .current)
        .opacity(progress == .done ? 0.75 : 1)
    }

    /// VoiceOver: "В процессе. 2 из 3 подходов, 30 кг × 10".
    var spokenStatus: String {
        guard !style.options.isComplex else { return "\(statusText). \(values)" }
        return "\(statusText). \(SessionText.setsOutOf(exercise.doneCount, exercise.sets.count)), \(values)"
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch progress {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(theme.positive)
        case .current:
            Image(systemName: "record.circle")
                .foregroundStyle(theme.tint)
        case .upcoming:
            Image(systemName: "circle")
                .foregroundStyle(theme.textTertiary)
        }
    }
}
