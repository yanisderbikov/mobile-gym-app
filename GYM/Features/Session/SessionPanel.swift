import SwiftUI

/// The two inputs the value box of the panel turns into.
enum SessionPanelField: Hashable {
    case weight
    case reps
}

/// What the panel can ask its screen to do.
struct SessionPanelActions {
    var beginEditing: () -> Void
    var endEditing: () -> Void
    /// ">" — the current set is done.
    var complete: () -> Void
    /// "<" — the previous set is not done again.
    var undo: () -> Void
    var swap: (SessionExercise) -> Void
    var add: () -> Void
    /// Finish and record the progress (already confirmed).
    var finish: () -> Void
    /// Cancel a workout in which nothing was done (already confirmed).
    var discard: () -> Void
    /// Cancel a workout with completed sets: the screen asks once more.
    var confirmDiscard: () -> Void
}

/// Bottom panel of the active workout — everything about the current set in one place, like on the sketch:
/// the exercise name, the "30 кг × 10" box, "<" and ">", and under them "Заменить" and "Закончить".
/// Tapping the box turns it into two inputs with the keyboard.
struct SessionPanel: View {
    let session: WorkoutSession
    var focus: FocusState<SessionPanelField?>.Binding
    let isEditing: Bool
    let actions: SessionPanelActions

    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var isFinishDialogPresented = false

    private static let boxHeight: CGFloat = 64
    private static let repsBoxWidth: CGFloat = 72

    private var boxShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(theme.stroke)
                .frame(height: 1)
                .accessibilityHidden(true)
            content
                .padding(.horizontal, Metrics.screenPadding)
                .padding(.vertical, 12)
        }
        .background(theme.surface.ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder
    private var content: some View {
        if let exercise = session.currentExercise,
           let position = session.currentPosition,
           exercise.sets.indices.contains(position.setIndex) {
            activeContent(exercise: exercise, setIndex: position.setIndex)
        } else if session.isAllDone {
            completedContent
        } else {
            emptyContent
        }
    }

    // MARK: - Current set

    private func activeContent(exercise: SessionExercise, setIndex: Int) -> some View {
        let set = exercise.sets[setIndex]
        let definition = store.exercise(exercise.exerciseID)
        let bodyweight = definition.isBodyweight

        return VStack(alignment: .leading, spacing: 12) {
            if !isEditing {
                titleBlock(name: definition.name, setNumber: setIndex + 1, setCount: exercise.sets.count)
            }

            HStack(alignment: .center, spacing: 12) {
                valueSlot(exercise: exercise, set: set, bodyweight: bodyweight)
                if isEditing {
                    Button("Готово", action: actions.endEditing)
                        .buttonStyle(PrimaryButtonStyle())
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    undoButton
                    completeButton
                }
            }

            if !isEditing {
                if !bodyweight && set.weight == 0 {
                    // First time with this exercise: the weight is not known yet.
                    Text("Нажми на «\(Fmt.setLine(set.spec, bodyweight: false))», чтобы указать вес")
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Button {
                        actions.swap(exercise)
                    } label: {
                        Label("Заменить", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityHint("Заменить упражнение на аналог")

                    Button {
                        isFinishDialogPresented = true
                    } label: {
                        Label("Закончить", systemImage: "flag.checkered")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityHint("Закончить тренировку")
                    .modifier(finishDialog)
                }
            }
        }
    }

    private func titleBlock(name: String, setNumber: Int, setCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(theme.heading(name))
                .font(.headline)
                .foregroundStyle(theme.textPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)

            HStack(alignment: .center, spacing: 12) {
                Text("Подход \(setNumber) из \(setCount)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if let pulse = store.watchPulse, pulse.sessionID == session.id {
                    TimelineView(.periodic(from: .now, by: 5)) { context in
                        if context.date.timeIntervalSince(pulse.date) < 30 {
                            HStack(spacing: 3) {
                                Image(systemName: "heart.fill").foregroundStyle(theme.tint)
                                Text("\(pulse.bpm)").monospacedDigit().foregroundStyle(theme.textPrimary)
                            }
                            .font(.footnote.bold())
                            .fixedSize()
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Пульс \(pulse.bpm)")
                        }
                    }
                }
                restClock
            }
            // Room for the rest button, so the panel does not jump when the rest starts and ends.
            .frame(minHeight: 32)
        }
    }

    /// The phone and watch count down from the same completion timestamp.
    @ViewBuilder
    private var restClock: some View {
        if let end = store.restEnd(of: session) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = ceil(end.timeIntervalSince(context.date))
                if remaining > 0 {
                    Button {
                        Haptics.light()
                        store.skipRest()
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            restLabel(remaining, withWord: true)
                            restLabel(remaining, withWord: false)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Отдых \(Fmt.duration(remaining))")
                    .accessibilityHint("Пропустить отдых")
                }
            }
        }
    }

    private func restLabel(_ remaining: TimeInterval, withWord: Bool) -> some View {
        HStack(spacing: 5) {
            if withWord {
                Text("Отдых").foregroundStyle(theme.textSecondary)
            } else {
                Image(systemName: "timer").foregroundStyle(theme.textSecondary)
            }
            Text(Fmt.duration(remaining))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
            Image(systemName: "xmark")
                .font(.caption2.bold())
                .foregroundStyle(theme.textSecondary)
        }
        .font(.subheadline)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(minHeight: 32)
        .background(theme.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.stroke, lineWidth: 1))
        // Reaches up, never down: the ">" button is right below.
        .padding(.top, 12)
        .contentShape(Rectangle())
        .padding(.top, -12)
    }

    // MARK: Value box and inputs

    /// The box and the inputs share one slot. The inputs are always in the hierarchy — invisible and covered
    /// by the box until needed — so the weight field can take focus in the same instant the box is tapped.
    private func valueSlot(exercise: SessionExercise, set: SessionSet, bodyweight: Bool) -> some View {
        ZStack {
            inputs(exercise: exercise, set: set, bodyweight: bodyweight)
                .id(set.id)
                .opacity(isEditing ? 1 : 0)
                .accessibilityHidden(!isEditing)
            valueBox(set: set, bodyweight: bodyweight)
                .opacity(isEditing ? 0 : 1)
                .allowsHitTesting(!isEditing)
                .accessibilityHidden(isEditing)
        }
        .frame(maxWidth: .infinity)
    }

    private func valueBox(set: SessionSet, bodyweight: Bool) -> some View {
        let text = Fmt.setLine(set.spec, bodyweight: bodyweight)
        return Button(action: actions.beginEditing) {
            HStack(spacing: 6) {
                Text(text)
                    .font(.system(size: 30, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .foregroundStyle(theme.textPrimary)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
                Image(systemName: "pencil")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.textTertiary)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: Self.boxHeight)
            .background(theme.surfaceRaised, in: boxShape)
            .overlay(boxShape.strokeBorder(theme.stroke, lineWidth: 1))
            // The full rectangle: the box must cover the inputs lying under it.
            .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("Вес и повторы")
        .accessibilityValue(text)
        .accessibilityHint("Изменить")
    }

    private func inputs(exercise: SessionExercise, set: SessionSet, bodyweight: Bool) -> some View {
        HStack(alignment: .center, spacing: 6) {
            inputBox(.weight) {
                HStack(alignment: .center, spacing: 4) {
                    NumericField(
                        kind: .weight,
                        value: set.weight,
                        focus: focus,
                        field: SessionPanelField.weight,
                        font: .system(size: 22, weight: .bold)
                    ) { value in
                        store.updateSessionSet(exerciseID: exercise.id, setID: set.id, weight: value)
                    }
                    .accessibilityLabel(bodyweight ? "Дополнительный вес, килограммы" : "Вес, килограммы")
                    Text(bodyweight ? "+кг" : "кг")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize()
                        .accessibilityHidden(true)
                }
            }
            .frame(minWidth: 90, maxWidth: .infinity)

            Text("×")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(theme.textSecondary)
                .fixedSize()
                .accessibilityHidden(true)

            inputBox(.reps) {
                NumericField(
                    kind: .reps,
                    value: Double(set.reps),
                    focus: focus,
                    field: SessionPanelField.reps,
                    font: .system(size: 22, weight: .bold)
                ) { value in
                    store.updateSessionSet(exerciseID: exercise.id, setID: set.id, reps: Int(value.rounded()))
                }
                .accessibilityLabel("Повторы")
            }
            .frame(width: Self.repsBoxWidth)
        }
    }

    /// Input box: the whole box is the tap target, the focused one gets the bold border.
    private func inputBox<Content: View>(_ field: SessionPanelField, @ViewBuilder content: () -> Content) -> some View {
        let isFocused = focus.wrappedValue == field
        return content()
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: Self.boxHeight)
            .background(theme.surfaceRaised, in: boxShape)
            .overlay(
                boxShape.strokeBorder(isFocused ? theme.strokeStrong : theme.stroke, lineWidth: isFocused ? 2 : 1)
            )
            .contentShape(boxShape)
            .onTapGesture { focus.wrappedValue = field }
    }

    // MARK: - Shared controls

    private var undoButton: some View {
        Button(action: actions.undo) {
            Image(systemName: "chevron.left")
        }
        .buttonStyle(CircleButtonStyle(diameter: 56, prominent: false))
        .disabled(!session.canUndo)
        .accessibilityLabel("Вернуть предыдущий подход")
    }

    private var completeButton: some View {
        Button(action: actions.complete) {
            Image(systemName: "chevron.right")
        }
        .buttonStyle(CircleButtonStyle(diameter: 68, prominent: true))
        .accessibilityLabel("Подход выполнен")
    }

    private var finishDialog: SessionFinishDialog {
        SessionFinishDialog(
            isPresented: $isFinishDialogPresented,
            doneSets: session.doneSets,
            totalSets: session.totalSets,
            forgottenSince: session.isForgotten(at: Date()) ? session.lastCompletionDate : nil,
            onFinish: actions.finish,
            onDiscard: actions.discard,
            onConfirmDiscard: actions.confirmDiscard
        )
    }

    // MARK: - Everything is done

    private var completedContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(theme.heading("Все подходы выполнены"))
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Закончи тренировку или добавь упражнение")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Same geometry as the row of the current set: "<" stays where it was, and the switched-off ">"
            // takes the second tap of a double tap, so the workout cannot be finished by accident.
            HStack(alignment: .center, spacing: 12) {
                Button(action: actions.add) {
                    Label("Упражнение", systemImage: "plus")
                }
                .buttonStyle(SecondaryButtonStyle(minHeight: Self.boxHeight))
                .accessibilityLabel("Добавить упражнение")
                undoButton
                completeButton
                    .disabled(true)
            }

            HStack(alignment: .center, spacing: 12) {
                Button("Закончить и сохранить", action: actions.finish)
                    .buttonStyle(PrimaryButtonStyle())
                Button(action: actions.confirmDiscard) {
                    Image(systemName: "trash")
                        .foregroundStyle(theme.destructive)
                }
                .buttonStyle(CircleButtonStyle(diameter: Metrics.primaryButtonHeight, prominent: false))
                .accessibilityLabel("Отменить тренировку без сохранения")
            }
        }
    }

    // MARK: - No exercises left

    private var emptyContent: some View {
        VStack(spacing: 12) {
            Button(action: actions.add) {
                Label("Добавить упражнение", systemImage: "plus")
            }
            .buttonStyle(PrimaryButtonStyle())

            Button("Отменить тренировку") {
                isFinishDialogPresented = true
            }
            .buttonStyle(SecondaryButtonStyle(destructive: true))
            .modifier(finishDialog)
        }
    }
}

/// "Закончить": confirms finishing, or offers to cancel the workout when nothing was done.
/// Attached to the button that opens it, so the dialog is anchored to that button.
private struct SessionFinishDialog: ViewModifier {
    @Binding var isPresented: Bool
    let doneSets: Int
    let totalSets: Int
    /// Time of the last set when the workout was left open long ago.
    let forgottenSince: Date?
    let onFinish: () -> Void
    let onDiscard: () -> Void
    let onConfirmDiscard: () -> Void

    private var title: String {
        doneSets == 0 ? "Ни одного подхода не выполнено" : "Закончить тренировку?"
    }

    private var message: String {
        guard doneSets > 0 else { return "Тренировка не будет записана." }
        let done = "Выполнено \(SessionText.setsOutOf(doneSets, totalSets))."
        guard let forgottenSince else { return "\(done) Прогресс будет записан." }
        return "\(done) Время окончания — по последнему подходу: \(SessionText.moment(forgottenSince))."
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(title, isPresented: $isPresented, titleVisibility: .visible) {
            if doneSets == 0 {
                Button("Отменить тренировку", role: .destructive, action: onDiscard)
                Button("Продолжить", role: .cancel) {}
            } else {
                Button("Закончить и сохранить", action: onFinish)
                Button("Отменить без сохранения", role: .destructive, action: onConfirmDiscard)
                Button("Продолжить тренировку", role: .cancel) {}
            }
        } message: {
            Text(message)
        }
    }
}
