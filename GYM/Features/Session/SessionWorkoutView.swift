import SwiftUI

/// Sheets of the running workout. The values are captured when the sheet opens, so the picker keeps
/// a stable configuration even though the session changes underneath it.
private enum SessionSheet: Identifiable {
    case add(excluded: Set<String>)
    case swap(sessionExerciseID: UUID, from: String, excluded: Set<String>)

    var id: String {
        switch self {
        case .add: return "add"
        case .swap(let sessionExerciseID, _, _): return "swap-\(sessionExerciseID.uuidString)"
        }
    }
}

/// The running workout: the header with the clock, the exercise list and the pinned bottom panel.
struct SessionWorkoutView: View {
    let session: WorkoutSession
    /// `false` while the exercise screen is pushed on top.
    let isFrontmost: () -> Bool
    let onOpenExercise: (UUID) -> Void
    /// Finish and record the progress (the confirmation already happened).
    let onFinish: () -> Void

    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.theme) private var theme

    @FocusState private var focus: SessionPanelField?
    /// The value box of the panel is replaced by the two inputs.
    @State private var isEditing = false
    /// A field really got focus since input mode began.
    @State private var focusArrived = false
    @State private var sheet: SessionSheet?
    @State private var isDiscardAlertPresented = false
    @State private var isForgottenAlertPresented = false
    @State private var isFinishDialogPresented = false
    @State private var revealExerciseID: UUID?
    /// "<" and ">" ignore taps until this moment: a second tap on "Готово" must not land on the arrows
    /// that reappear in the same place.
    @State private var arrowsLockedUntil = Date.distantPast
    /// Guards "<" and ">" against an accidental double tap.
    @State private var lastArrowTap = Date.distantPast

    var body: some View {
        VStack(spacing: 0) {
            SessionHeader(session: session, onMinimize: minimize)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    TapGesture().onEnded { endEditing() },
                    including: isEditing ? .all : .subviews
                )
            SessionExerciseList(
                session: session,
                isEditing: isEditing,
                revealExerciseID: revealExerciseID,
                onOpen: onOpenExercise,
                onAdd: presentAdd,
                onEndEditing: endEditing
            )
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SessionPanel(
                session: session,
                focus: $focus,
                isEditing: isEditing,
                isFinishDialogPresented: $isFinishDialogPresented,
                actions: panelActions
            )
        }
        .screenBackground()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        // The header is part of the content (a system title would truncate the workout name);
        // the title below only names the back button of the exercise screen.
        .navigationTitle("Тренировка")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $sheet) { item in
            sheetContent(item)
                .environment(store)
                .environment(router)
                .sessionSheetTheme(theme)
        }
        .alert("Отменить тренировку?", isPresented: $isDiscardAlertPresented) {
            Button("Отменить тренировку", role: .destructive) { discard() }
            Button("Назад", role: .cancel) {}
        } message: {
            Text("Выполненные подходы не сохранятся.")
        }
        .alert("Тренировка не закончена", isPresented: $isForgottenAlertPresented) {
            Button("Сохранить", action: onFinish)
            Button("Продолжить", role: .cancel) { router.continuedAfter = session.lastCompletionDate }
        } message: {
            if let last = session.lastCompletionDate {
                Text("Последний подход был \(SessionText.moment(last)). Сохранить тренировку с этим временем окончания?")
            }
        }
        .task { await askAboutForgottenWorkout() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await askAboutForgottenWorkout() }
        }
        .onChange(of: session.lastCompletionDate) { isForgottenAlertPresented = false }
        .onChange(of: focus) { _, newFocus in
            focusChanged(to: newFocus)
        }
    }

    // MARK: - Panel

    private var panelActions: SessionPanelActions {
        SessionPanelActions(
            beginEditing: beginEditing,
            endEditing: endEditing,
            complete: completeSet,
            undo: undoSet,
            swap: presentSwap,
            add: presentAdd,
            finish: onFinish,
            discard: discard,
            confirmDiscard: { isDiscardAlertPresented = true }
        )
    }

    private func acceptArrowTap() -> Bool {
        let now = Date()
        guard now >= arrowsLockedUntil, now.timeIntervalSince(lastArrowTap) >= 0.25 else { return false }
        lastArrowTap = now
        return true
    }

    /// ">" — the set is done, the panel moves on to the next one.
    private func completeSet() {
        guard acceptArrowTap() else { return }
        withAnimation(SessionMotion.quick) {
            store.completeCurrentSet()
        }
        Haptics.medium()
        if store.activeSession?.isAllDone == true {
            Haptics.success()
        }
    }

    /// "<" — the previous set is current and not done again.
    private func undoSet() {
        guard acceptArrowTap() else { return }
        withAnimation(SessionMotion.quick) {
            store.undoLastSet()
        }
        Haptics.light()
    }

    // MARK: - Inline editing of weight and reps

    private func beginEditing() {
        // What is missing in a set to failure is the number that came out, the weight is known.
        var first = SessionPanelField.weight
        if let set = session.currentSet, let exercise = session.currentExercise, set.toFailure,
           set.weight > 0 || store.isBodyweight(exercise.exerciseID) {
            first = .reps
        }
        focusArrived = false
        withAnimation(SessionMotion.quick) {
            isEditing = true
        }
        focus = first
        Task { @MainActor in
            // Belt and braces: ask once more if the keyboard did not come up.
            try? await Task.sleep(for: .milliseconds(250))
            if isEditing, !focusArrived, focus == nil {
                focus = first
            }
        }
    }

    /// Closes the keyboard; the fields commit their values when they lose focus.
    private func endEditing() {
        if focus != nil {
            focus = nil
        } else {
            finishEditing()
        }
    }

    private func finishEditing() {
        guard isEditing else { return }
        arrowsLockedUntil = Date().addingTimeInterval(0.25)
        withAnimation(SessionMotion.quick) {
            isEditing = false
        }
    }

    private func focusChanged(to newFocus: SessionPanelField?) {
        if newFocus != nil {
            focusArrived = true
            if !isEditing {
                withAnimation(SessionMotion.quick) {
                    isEditing = true
                }
            }
        } else if isEditing, focusArrived {
            // Focus can pass through "nothing" while jumping between the two fields: leave input mode
            // only when it stays empty.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                if focus == nil {
                    finishEditing()
                }
            }
        }
    }

    // MARK: - Sheets

    private func presentAdd() {
        focus = nil
        // An exercise that still has sets to do cannot be added twice; a finished one can be repeated.
        let excluded = Set(session.exercises.filter(\.hasUndoneSets).map(\.exerciseID))
        sheet = .add(excluded: excluded)
    }

    private func presentSwap(_ exercise: SessionExercise) {
        focus = nil
        sheet = .swap(
            sessionExerciseID: exercise.id,
            from: exercise.exerciseID,
            excluded: Set(session.exercises.map(\.exerciseID))
        )
    }

    @ViewBuilder
    private func sheetContent(_ sheet: SessionSheet) -> some View {
        switch sheet {
        case .add(let excluded):
            ExercisePickerView(mode: .add(excluded: excluded)) { ids in
                addExercises(ids)
            }
        case .swap(let sessionExerciseID, let from, let excluded):
            ExercisePickerView(mode: .swap(from: from, excluded: excluded)) { ids in
                guard let id = ids.first else { return }
                withAnimation(SessionMotion.quick) {
                    store.swapSessionExercise(sessionExerciseID, to: id)
                }
                Haptics.light()
            }
        }
    }

    private func addExercises(_ ids: [String]) {
        let before = Set((store.activeSession?.exercises ?? []).map(\.id))
        withAnimation(SessionMotion.quick) {
            store.addSessionExercises(ids)
        }
        // Show the result: the new cards are at the end of the list.
        if let added = store.activeSession?.exercises.first(where: { !before.contains($0.id) }) {
            revealExerciseID = added.id
            Haptics.light()
        }
    }

    // MARK: - Leaving

    /// Opened again long after the last set: most likely the user forgot to tap "Закончить".
    private func askAboutForgottenWorkout() async {
        // An alert requested while the screen is still sliding in gets lost.
        try? await Task.sleep(for: .milliseconds(700))
        // The store, not `session`: a set may have arrived meanwhile, from a quick tap or from the watch.
        guard !Task.isCancelled, isFrontmost(), sheet == nil, !isDiscardAlertPresented, !isFinishDialogPresented,
              let current = store.activeSession, current.isForgotten(at: Date()),
              router.continuedAfter != current.lastCompletionDate else { return }
        isForgottenAlertPresented = true
    }

    /// Collapses the screen. The workout keeps running and can be reopened from the home screen.
    private func minimize() {
        focus = nil
        router.closeSession()
    }

    private func discard() {
        focus = nil
        Haptics.warning()
        store.discardSession()
        router.closeSession()
    }
}
