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
    @Binding var isFinishDialogPresented: Bool
    let actions: SessionPanelActions

    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme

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
        let style = store.style(of: exercise)

        return VStack(alignment: .leading, spacing: 12) {
            if isEditing {
                editingChips(exercise: exercise, set: set, style: style)
            } else {
                titleBlock(
                    name: definition.name,
                    position: style.options.isComplex
                        ? "Без весов и подходов"
                        : "Подход \(setIndex + 1) из \(exercise.sets.count)"
                )
            }

            HStack(alignment: .center, spacing: 12) {
                valueSlot(exercise: exercise, set: set, style: style)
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
                if let hint = hint(set: set, style: style) {
                    Text(hint)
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

    private func hint(set: SessionSet, style: ExerciseStyle) -> String? {
        if style.options.isComplex { return "Сделай комплекс и нажми стрелку: он запишется в историю." }
        let value = boxText(set.spec, style).value
        // First time with this exercise: the weight is not known yet.
        if !style.bodyweight && set.weight == 0 { return "Нажми на «\(value)», чтобы указать вес" }
        if set.toFailure && set.reps == 0 { return "Получившееся число можно вписать: нажми на «\(value)»" }
        return nil
    }

    /// Switches of the current set and its exercise, on top of the inputs.
    private func editingChips(exercise: SessionExercise, set: SessionSet, style: ExerciseStyle) -> some View {
        HStack(spacing: 8) {
            Chip(title: "До отказа", isSelected: set.toFailure) {
                Haptics.light()
                store.updateSessionSet(exerciseID: exercise.id, setID: set.id, toFailure: !set.toFailure)
            }
            Chip(title: style.side.prefix(1).uppercased() + style.side.dropFirst(), isSelected: style.options.perSide) {
                Haptics.light()
                store.setPerSide(!style.options.perSide, for: exercise.exerciseID)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: Metrics.minTap)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func titleBlock(name: String, position: String) -> some View {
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
                Text(position)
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
                            restLabel(remaining, withWord: false, compact: true)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Отдых \(Fmt.duration(remaining))")
                    .accessibilityHint("Пропустить отдых")
                }
            }
        }
    }

    private func restLabel(_ remaining: TimeInterval, withWord: Bool, compact: Bool = false) -> some View {
        HStack(spacing: 5) {
            if withWord {
                Text("Отдых").foregroundStyle(theme.textSecondary)
            } else if !compact {
                Image(systemName: "timer").foregroundStyle(theme.textSecondary)
            }
            Text(Fmt.duration(remaining))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .fixedSize()
            if !compact {
                Image(systemName: "xmark")
                    .font(.caption2.bold())
                    .foregroundStyle(theme.textSecondary)
            }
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
    private func valueSlot(exercise: SessionExercise, set: SessionSet, style: ExerciseStyle) -> some View {
        ZStack {
            inputs(exercise: exercise, set: set, style: style)
                .id(set.id)
                .opacity(isEditing ? 1 : 0)
                .accessibilityHidden(!isEditing)
            valueBox(set: set, style: style)
                .opacity(isEditing ? 0 : 1)
                .allowsHitTesting(!isEditing)
                .accessibilityHidden(isEditing)
        }
        .frame(maxWidth: .infinity)
    }

    /// The box says the numbers large and the words under them: "12 кг × 10" / "на каждую ногу".
    private func boxText(_ spec: SetSpec, _ style: ExerciseStyle) -> (value: String, note: String?) {
        if style.options.isComplex { return ("Комплекс", nil) }
        var value = Fmt.weightLabel(spec.weight, bodyweight: style.bodyweight)
        var notes: [String] = []
        if spec.reps > 0 || !spec.toFailure { value += " × \(spec.reps)\(style.timed ? " с" : "")" }
        if spec.toFailure { notes.append("до отказа") }
        if style.options.perSide { notes.append(style.side) }
        return (value, notes.isEmpty ? nil : notes.joined(separator: ", "))
    }

    private func valueBox(set: SessionSet, style: ExerciseStyle) -> some View {
        let text = boxText(set.spec, style)
        let isComplex = style.options.isComplex
        return Button(action: actions.beginEditing) {
            HStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text(text.value)
                        .font(.system(size: text.note == nil ? 30 : 26, weight: .bold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.4)
                        .foregroundStyle(theme.textPrimary)
                        .contentTransition(.numericText())
                    if let note = text.note {
                        Text(note)
                            .font(.system(size: 14, weight: .semibold))
                            .minimumScaleFactor(0.6)
                            .foregroundStyle(theme.textSecondary)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                if !isComplex {
                    Image(systemName: "pencil")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.textTertiary)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: Self.boxHeight)
            .background(theme.surfaceRaised, in: boxShape)
            .overlay(boxShape.strokeBorder(theme.stroke, lineWidth: 1))
            // The full rectangle: the box must cover the inputs lying under it.
            .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        // A complex has nothing to edit.
        .allowsHitTesting(!isComplex)
        .accessibilityLabel(isComplex ? "Комплекс" : "Вес и повторы")
        .accessibilityValue(isComplex ? "Без весов и подходов" : Fmt.setLine(set.spec, style))
        .accessibilityHint(isComplex ? "" : "Изменить")
    }

    private func inputs(exercise: SessionExercise, set: SessionSet, style: ExerciseStyle) -> some View {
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
                    .accessibilityLabel(style.bodyweight ? "Дополнительный вес, килограммы" : "Вес, килограммы")
                    Text(style.bodyweight ? "+кг" : "кг")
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
                    font: .system(size: 22, weight: .bold),
                    emptyPlaceholder: "–",
                    showsPlaceholderForZero: true
                ) { value in
                    store.updateSessionSet(exerciseID: exercise.id, setID: set.id, reps: Int(value.rounded()))
                }
                .accessibilityLabel(style.timed ? "Секунды" : "Повторы")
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
            progress: SessionText.progress(session),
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
                Text(theme.heading("Всё выполнено"))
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
    /// "3 из 10 подходов".
    let progress: String
    /// Time of the last set when the workout was left open long ago.
    let forgottenSince: Date?
    let onFinish: () -> Void
    let onDiscard: () -> Void
    let onConfirmDiscard: () -> Void

    private var title: String {
        doneSets == 0 ? "Пока ничего не выполнено" : "Закончить тренировку?"
    }

    private var message: String {
        guard doneSets > 0 else { return "Тренировка не будет записана." }
        let done = "Выполнено \(progress)."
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
