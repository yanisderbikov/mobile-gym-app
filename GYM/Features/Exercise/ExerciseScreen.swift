import SwiftUI

/// Where the exercise screen was opened from.
enum ExerciseContext: Hashable {
    /// From a workout template or the progress tab: edits the remembered plan of the exercise.
    case plan(exerciseID: String)
    /// From the running workout: edits the sets of `AppStore.activeSession` (id of the `SessionExercise`).
    case session(sessionExerciseID: UUID)
}

/// "При нажатии на упр. открывается экран с подсказкой по выполнению и всеми подходами,
/// которые там же можно изменить". Pushed onto an existing NavigationStack.
struct ExerciseScreen: View {
    let context: ExerciseContext
    /// Opened from the progress tab: the user came for the statistics.
    var statsFirst = false

    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    /// One focus value for every weight / reps box on the screen.
    @FocusState private var focus: ExerciseSetField?

    @State private var editRequest: ExerciseEditRequest?
    @State private var swapRequest: ExerciseSwapRequest?
    @State private var setPendingRemoval: ExerciseSetRowModel?
    @State private var isRemoveExerciseConfirmPresented = false
    /// The screen has nothing left to show once the open sheet is gone (exercise deleted or swapped away).
    @State private var closesAfterSheet = false
    @State private var didClose = false

    var body: some View {
        Group {
            if let exerciseID = resolvedExerciseID {
                content(store.exercise(exerciseID))
            } else {
                missingView
            }
        }
        .screenBackground()
        .gymInlineTitle("Упражнение")
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .toolbar {
            if let definition = editableDefinition {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Изменить") { openEdit(definition, focusesNotes: false) }
                }
            }
        }
        .sheet(item: $editRequest, onDismiss: sheetDismissed) { request in
            ExerciseEditSheet(
                exercise: request.exercise,
                allowsDelete: request.allowsDelete,
                focusesNotes: request.focusesNotes
            ) {
                closesAfterSheet = true
            }
            .exerciseSheetChrome(theme: theme, store: store)
        }
        .sheet(item: $swapRequest, onDismiss: sheetDismissed) { request in
            ExercisePickerView(mode: .swap(from: request.from, excluded: request.excluded)) { ids in
                swap(request, to: ids.first)
            }
            .exerciseSheetChrome(theme: theme, store: store)
        }
        .onAppear(perform: closeIfMissing)
        .onChange(of: resolvedExerciseID == nil) { _, _ in
            closeIfMissing()
        }
    }

    // MARK: - Data

    private var sessionInfo: (session: WorkoutSession, exercise: SessionExercise)? {
        guard case .session(let id) = context,
              let session = store.activeSession,
              let exercise = session.exercise(id) else { return nil }
        return (session, exercise)
    }

    /// `nil` when the screen lost its subject: the workout was finished or the exercise was removed from it.
    private var resolvedExerciseID: String? {
        switch context {
        case .plan(let exerciseID): return exerciseID
        case .session: return sessionInfo?.exercise.exerciseID
        }
    }

    private var isSessionContext: Bool {
        if case .session = context { return true }
        return false
    }

    /// The exercise when it is a user-made one that still exists in the store (only those can be edited).
    private var editableDefinition: ExerciseDef? {
        guard let exerciseID = resolvedExerciseID else { return nil }
        return store.customExercises.first { $0.id == exerciseID }
    }

    private var rows: [ExerciseSetRowModel] {
        switch context {
        case .plan(let exerciseID):
            return store.plan(for: exerciseID).map { ExerciseSetRowModel(id: $0.id, spec: $0.spec, status: .planned) }
        case .session:
            guard let info = sessionInfo else { return [] }
            let isCurrentExercise = info.session.currentExercise?.id == info.exercise.id
            let currentSetID = isCurrentExercise ? info.session.currentSet?.id : nil
            return info.exercise.sets.map { set in
                let status: ExerciseSetRowModel.Status
                if set.isDone {
                    status = .done
                } else if set.id == currentSetID {
                    status = .current
                } else {
                    status = .upcoming
                }
                return ExerciseSetRowModel(id: set.id, spec: set.spec, status: status)
            }
        }
    }

    /// How the exercise is recorded: today's card in a workout, the remembered setting otherwise.
    private func style(_ definition: ExerciseDef) -> ExerciseStyle {
        sessionInfo.map { store.style(of: $0.exercise) } ?? store.style(for: definition.id)
    }

    /// Field the keyboard's "Далее" jumps to: weight → reps → weight of the next set.
    private var nextField: ExerciseSetField? {
        guard let current = focus else { return nil }
        let order = rows.flatMap {
            [ExerciseSetField(setID: $0.id, kind: .weight), ExerciseSetField(setID: $0.id, kind: .reps)]
        }
        guard let index = order.firstIndex(of: current), index + 1 < order.count else { return nil }
        return order[index + 1]
    }

    // MARK: - Content

    private func content(_ definition: ExerciseDef) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(definition)
                    if statsFirst { stats(definition) }
                    techniqueSection(definition)
                    setsSection(definition)
                    if let info = sessionInfo {
                        sessionActions(session: info.session, exercise: info.exercise)
                    }
                    if !statsFirst { stats(definition) }
                }
                .padding(.horizontal, Metrics.screenPadding)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if focus != nil {
                    // Number pads have no Return key: "Готово" closes the keyboard, "Далее" walks weight → reps → next set.
                    KeyboardBar(leading: keyboardActions) { focus = nil }
                } else if !statsFirst {
                    // Everything is saved at once, but "back" alone leaves the user wondering whether it was.
                    ExerciseBottomBar {
                        Button("Готово") {
                            Haptics.success()
                            close()
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
            .onChange(of: focus) { oldValue, newValue in
                guard let newValue else { return }
                // When the keyboard is only just coming up, wait for it: then "centre" means
                // the centre of the area that stays visible above the keyboard.
                let delay: Duration = oldValue == nil ? .milliseconds(350) : .zero
                Task { @MainActor in
                    try? await Task.sleep(for: delay)
                    guard focus == newValue else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(newValue.setID, anchor: .center)
                    }
                }
            }
        }
    }

    private func stats(_ definition: ExerciseDef) -> some View {
        ExerciseStatsSection(stats: store.stats(for: definition.id), style: store.style(for: definition.id))
    }

    private var keyboardActions: [KeyboardBar.Action] {
        var actions: [KeyboardBar.Action] = []
        if let next = nextField {
            actions.append(KeyboardBar.Action(id: "next", title: "Далее", accessibilityLabel: "Следующее поле") { focus = next })
        }
        if let current = focus, current.kind == .reps, let row = rows.first(where: { $0.id == current.setID }) {
            let title = row.spec.toFailure ? "Убрать отказ" : "До отказа"
            actions.append(KeyboardBar.Action(id: "failure", title: title, accessibilityLabel: title) { toggleFailure(row) })
        }
        return actions
    }

    /// Shown for a moment while the screen pops itself; the button is the way out should that ever fail.
    private var missingView: some View {
        EmptyStateView(
            systemImage: "dumbbell",
            title: "Упражнения здесь больше нет",
            message: "Тренировка закончилась, или упражнение из неё убрали.",
            actionTitle: "Вернуться",
            action: { dismiss() }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Header

    private func header(_ definition: ExerciseDef) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(theme.heading(definition.name))
                .font(.title2.weight(.bold))
                .foregroundStyle(theme.textPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            ExerciseFlowLayout(spacing: 8, lineSpacing: 8) {
                if let status = sessionStatus {
                    ExerciseStatusBadge(text: status.text, systemImage: status.systemImage)
                }
                Badge(definition.muscle.title)
                if definition.equipment.title != definition.muscle.title {
                    Badge(definition.equipment.title)
                }
                if definition.isArchived {
                    Badge("Удалено из списка")
                }
            }
            if let replaced = sessionInfo?.exercise.replacedExerciseID {
                Text("Вместо «\(store.exercise(replaced).name)»")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sessionStatus: (text: String, systemImage: String)? {
        guard let info = sessionInfo else { return nil }
        if info.exercise.isCompleted {
            return ("Выполнено", "checkmark")
        }
        if info.session.currentExercise?.id == info.exercise.id {
            return ("Делаешь сейчас", "circle.fill")
        }
        return nil
    }

    // MARK: Technique

    private func techniqueSection(_ definition: ExerciseDef) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Техника выполнения")
            if definition.hint.isEmpty {
                emptyTechniqueCard
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(definition.hint.enumerated()), id: \.offset) { index, line in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(theme.textSecondary)
                                .frame(minWidth: 20, alignment: .leading)
                            Text(line)
                                .font(.body)
                                .foregroundStyle(theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .gymCard()
            }
        }
    }

    private var emptyTechniqueCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let definition = editableDefinition {
                Text("Добавь свои заметки по технике")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    openEdit(definition, focusesNotes: true)
                } label: {
                    Label("Добавить заметки", systemImage: "square.and.pencil")
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                Text("Для этого упражнения подсказки пока нет")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .gymCard()
    }

    // MARK: Sets

    private func setsSection(_ definition: ExerciseDef) -> some View {
        let style = style(definition)
        let isComplex = style.options.isComplex
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                SectionTitle(isComplex ? "Как записывать" : "Подходы")
                if let info = sessionInfo, !isComplex {
                    Text("\(info.exercise.doneCount) из \(info.exercise.sets.count)")
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .accessibilityLabel("Выполнено \(info.exercise.doneCount) из \(info.exercise.sets.count)")
                }
            }
            // What is already done today was done one way or the other.
            if sessionInfo?.exercise.isStarted != true {
                ExerciseModePicker(isComplex: isComplex) { value in
                    afterTyping {
                        withAnimation(.easeInOut(duration: 0.2)) { store.setComplex(value, for: definition.id) }
                    }
                }
            }
            if isComplex {
                ExerciseComplexCard()
            } else {
                recordingChips(definition, style: style)
                setsEditor(style: style)
            }
            if let caption = setsCaption {
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    /// Switches for the whole exercise; a single set is made "до отказа" from the bar above the keyboard.
    private func recordingChips(_ definition: ExerciseDef, style: ExerciseStyle) -> some View {
        let open = rows.filter { $0.status != .done }
        // With everything done the switch is a note about what was done.
        let scope = open.isEmpty ? rows : open
        let isToFailure = !scope.isEmpty && scope.allSatisfy(\.spec.toFailure)
        return ExerciseFlowLayout(spacing: 8, lineSpacing: 0) {
            ExerciseChip(title: "До отказа", isSelected: isToFailure) {
                Haptics.light()
                afterTyping {
                    switch context {
                    case .plan(let exerciseID): store.setPlanToFailure(!isToFailure, exerciseID: exerciseID)
                    case .session(let id): store.setSessionToFailure(!isToFailure, exerciseID: id)
                    }
                }
            }
            ExerciseChip(title: style.side.prefix(1).uppercased() + style.side.dropFirst(), isSelected: style.options.perSide) {
                Haptics.light()
                store.setPerSide(!style.options.perSide, for: definition.id)
            }
        }
    }

    private func setsEditor(style: ExerciseStyle) -> some View {
        ExerciseSetsEditor(
            rows: rows,
            style: style,
            focus: $focus,
            onWeight: { setID, weight in updateSet(setID, weight: weight) },
            onReps: { setID, reps in updateSet(setID, reps: reps) },
            onAdd: addSet,
            onRemove: requestRemoval
        )
        .confirmationDialog(
            "Удалить выполненный подход?",
            isPresented: Binding(
                get: { setPendingRemoval != nil },
                set: { if !$0 { setPendingRemoval = nil } }
            ),
            titleVisibility: .visible,
            presenting: setPendingRemoval
        ) { row in
            Button("Удалить подход", role: .destructive) { removeSet(row.id) }
            Button("Отмена", role: .cancel) {}
        } message: { row in
            Text("«\(Fmt.setLine(row.spec, style))» пропадёт из этой тренировки.")
        }
    }

    private var setsCaption: String? {
        switch context {
        case .plan(let exerciseID):
            if store.activeSession?.exercises.contains(where: { $0.exerciseID == exerciseID }) == true {
                return "Это упражнение есть в идущей тренировке. Меняй вес и подходы там: после неё запомнятся они."
            }
            return store.options(for: exerciseID).isComplex
                ? "Сохраняется сразу. Прежние вес и подходы не пропадут, если передумаешь."
                : "Сохраняется сразу. Эти вес и подходы подставятся, когда будешь делать упражнение в следующий раз."
        case .session:
            guard let info = sessionInfo, !info.exercise.options.isComplex else { return nil }
            let main = info.session.exercises.first {
                $0.exerciseID == info.exercise.exerciseID && $0.isStarted && $0.updatesPlan
            }
            if let main, main.id != info.exercise.id {
                return "Это дополнительный заход: в следующий раз подставятся вес и подходы первого."
            }
            guard info.exercise.isStarted else { return "Вес и подходы запомнятся, если сделаешь хотя бы один подход." }
            return info.exercise.updatesPlan
                ? "Вес и подходы запомнятся, когда закончишь тренировку."
                : "Вес и повторы запомнятся, а число подходов останется прежним."
        }
    }

    // MARK: Session actions

    private func sessionActions(session: WorkoutSession, exercise: SessionExercise) -> some View {
        let isCurrent = session.currentExercise?.id == exercise.id
        return VStack(spacing: 10) {
            if exercise.hasUndoneSets && !isCurrent {
                Button("Делать сейчас") {
                    store.makeCurrent(exercise.id)
                    Haptics.light()
                    close()
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            if exercise.hasUndoneSets {
                Button {
                    openSwap(session: session, exercise: exercise)
                } label: {
                    Label("Заменить на аналог", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            if session.exercises.count > 1 {
                Button {
                    focus = nil
                    isRemoveExerciseConfirmPresented = true
                } label: {
                    Label("Убрать из тренировки", systemImage: "trash")
                }
                .buttonStyle(SecondaryButtonStyle(destructive: true))
                .confirmationDialog(
                    "Убрать упражнение из тренировки?",
                    isPresented: $isRemoveExerciseConfirmPresented,
                    titleVisibility: .visible
                ) {
                    Button("Убрать", role: .destructive) {
                        store.removeSessionExercise(exercise.id)
                        Haptics.light()
                        close()
                    }
                    Button("Отмена", role: .cancel) {}
                } message: {
                    Text(exercise.isStarted
                         ? "Выполненные подходы этого упражнения не сохранятся."
                         : "Оно пропадёт только из сегодняшней тренировки.")
                }
            }
        }
    }

    // MARK: - Actions

    private func updateSet(_ setID: UUID, weight: Double? = nil, reps: Int? = nil) {
        switch context {
        case .plan(let exerciseID):
            if reps == 0 {
                // The field never hands over a typed 0: it restores a set to failure after an edit was given up.
                store.updatePlanSet(exerciseID: exerciseID, setID: setID, toFailure: true)
            } else {
                store.updatePlanSet(exerciseID: exerciseID, setID: setID, weight: weight, reps: reps)
            }
        case .session(let id):
            store.updateSessionSet(exerciseID: id, setID: setID, weight: weight, reps: reps)
        }
    }

    /// Runs a change once the number being typed has been saved: it is handed over when the field loses focus,
    /// one update later, and would otherwise undo the change.
    private func afterTyping(_ change: @escaping () -> Void) {
        guard focus != nil else { return change() }
        focus = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            change()
        }
    }

    private func toggleFailure(_ row: ExerciseSetRowModel) {
        Haptics.light()
        let toFailure = !row.spec.toFailure
        switch context {
        case .plan(let exerciseID):
            afterTyping { store.updatePlanSet(exerciseID: exerciseID, setID: row.id, toFailure: toFailure) }
        case .session(let id):
            // The keyboard stays: now the number that came out can be typed.
            store.updateSessionSet(exerciseID: id, setID: row.id, toFailure: toFailure)
        }
    }

    private func addSet() {
        withAnimation(.easeInOut(duration: 0.2)) {
            switch context {
            case .plan(let exerciseID): store.addPlanSet(exerciseID: exerciseID)
            case .session(let id): store.addSessionSet(exerciseID: id)
            }
        }
        Haptics.light()
    }

    /// Removing a planned or not yet done set is trivially reversible; a completed one is asked about first.
    private func requestRemoval(_ row: ExerciseSetRowModel) {
        if row.status == .done {
            focus = nil
            setPendingRemoval = row
        } else {
            removeSet(row.id)
        }
    }

    private func removeSet(_ setID: UUID) {
        if focus?.setID == setID {
            focus = nil
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            switch context {
            case .plan(let exerciseID): store.removePlanSet(exerciseID: exerciseID, setID: setID)
            case .session(let id): store.removeSessionSet(exerciseID: id, setID: setID)
            }
        }
        Haptics.light()
    }

    private func openEdit(_ definition: ExerciseDef, focusesNotes: Bool) {
        focus = nil
        editRequest = ExerciseEditRequest(
            exercise: definition,
            // Deleting an exercise in the middle of the workout that uses it would only confuse.
            allowsDelete: !isSessionContext && !definition.isArchived,
            focusesNotes: focusesNotes
        )
    }

    private func openSwap(session: WorkoutSession, exercise: SessionExercise) {
        focus = nil
        swapRequest = ExerciseSwapRequest(
            sessionExerciseID: exercise.id,
            from: exercise.exerciseID,
            excluded: Set(session.exercises.map(\.exerciseID))
        )
    }

    private func swap(_ request: ExerciseSwapRequest, to newExerciseID: String?) {
        guard let newExerciseID else { return }
        store.swapSessionExercise(request.sessionExerciseID, to: newExerciseID)
        Haptics.light()
        // A not yet started exercise is replaced in place and the screen simply shows the analog.
        // A partly done one is split: this screen would keep the finished half, so go back to the workout.
        if store.activeSession?.exercise(request.sessionExerciseID)?.exerciseID != newExerciseID {
            closesAfterSheet = true
        }
    }

    private func sheetDismissed() {
        guard closesAfterSheet else { return }
        closesAfterSheet = false
        close()
    }

    private func closeIfMissing() {
        if resolvedExerciseID == nil {
            close()
        }
    }

    /// Leaves the screen exactly once, however many reasons to leave arrive.
    private func close() {
        guard !didClose else { return }
        didClose = true
        focus = nil
        dismiss()
    }
}

// MARK: - Helpers

private struct ExerciseEditRequest: Identifiable {
    let id = UUID()
    let exercise: ExerciseDef
    let allowsDelete: Bool
    let focusesNotes: Bool
}

/// Captured when the picker opens, so the sheet does not change under the user while the swap is applied.
private struct ExerciseSwapRequest: Identifiable {
    let id = UUID()
    let sessionExerciseID: UUID
    let from: String
    let excluded: Set<String>
}

/// Status of the exercise inside the running workout.
private struct ExerciseStatusBadge: View {
    @Environment(\.theme) private var theme
    let text: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 9, weight: .bold))
                .accessibilityHidden(true)
            Text(text)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(theme.onAccent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(theme.accent, in: Capsule())
    }
}
