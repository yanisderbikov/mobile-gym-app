import SwiftUI

/// The workout template screen from the sketch: the name on top, exercise cards that can be dragged
/// to change their order and the big round play button that starts the workout.
struct WorkoutDetailView: View {
    let workoutID: UUID

    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    /// Last known state of the workout. Keeps the screen intact while it slides away after a delete.
    @State private var snapshot: Workout?
    @State private var editMode: EditMode = .inactive
    @State private var isPickerPresented = false
    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var isConfirmingDelete = false
    @State private var isBlockedAlertPresented = false
    @State private var blockingTitle = ""

    private var liveWorkout: Workout? { store.workout(workoutID) }
    private var shownWorkout: Workout? { liveWorkout ?? snapshot }

    private var isReordering: Bool {
        editMode.isEditing && liveWorkout?.entries.isEmpty == false
    }

    var body: some View {
        Group {
            if let workout = shownWorkout {
                content(workout)
            } else {
                missingState
            }
        }
        // The only keyboard here belongs to the rename alert: the start button must not jump up behind it.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .screenBackground()
        .navigationTitle(theme.heading(shownWorkout?.name ?? "Тренировка"))
        .navigationBarTitleDisplayMode(.inline)
        .solidNavigationBar()
        .toolbar {
            ToolbarItem(placement: .principal) { titleView }
            ToolbarItem(placement: .topBarTrailing) { trailingToolbarItem }
        }
        .sheet(isPresented: $isPickerPresented) {
            ExercisePickerView(mode: .add(excluded: Set(liveWorkout?.exerciseIDs ?? []))) { ids in
                withAnimation {
                    store.addExercises(ids, toWorkout: workoutID)
                    router.draftWorkoutID = workoutID
                }
                Haptics.light()
            }
        }
        .workoutRenameAlert(isPresented: $isRenaming, text: $renameText) { name in
            store.renameWorkout(workoutID, to: name)
        }
        .workoutDeleteDialog(isPresented: $isConfirmingDelete, workoutName: shownWorkout?.name ?? "") {
            Haptics.warning()
            // The screen pops itself as soon as the workout is gone (see `task` below).
            store.deleteWorkout(workoutID)
        }
        .alert("Сначала заверши тренировку «\(blockingTitle)»", isPresented: $isBlockedAlertPresented) {
            Button("Открыть её") { router.openSession() }
            Button("Отмена", role: .cancel) {}
        }
        .onChange(of: liveWorkout, initial: true) { _, workout in
            guard let workout else { return }
            snapshot = workout
            if workout.entries.isEmpty, editMode.isEditing {
                editMode = .inactive
            }
        }
        .task(id: liveWorkout == nil) {
            // Deleted here or elsewhere: nothing to show, go back.
            if liveWorkout == nil { close() }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: - Navigation bar

    /// The bar only has room for one line. A longer name is repeated in full on top of the content.
    private var titleView: some View {
        Text(theme.heading(shownWorkout?.name ?? "Тренировка"))
            .font(.headline)
            .foregroundStyle(theme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            // The bar does not grow with Dynamic Type (system titles do not either).
            .dynamicTypeSize(...DynamicTypeSize.large)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var trailingToolbarItem: some View {
        if isReordering {
            Button("Готово") { setReordering(false) }
                .fontWeight(.semibold)
        } else if let workout = liveWorkout {
            Menu {
                Picker(selection: Binding(
                    get: { workout.restDuration },
                    set: { store.setRest($0, for: workout.id) }
                )) {
                    Text("Без отдыха").tag(0)
                    ForEach(Array(stride(from: 15, through: 600, by: 15)), id: \.self) { seconds in
                        Text(Fmt.duration(Double(seconds))).tag(seconds)
                    }
                } label: {
                    Label(
                        workout.restDuration == 0 ? "Без отдыха" : "Отдых · \(Fmt.duration(Double(workout.restDuration)))",
                        systemImage: "timer"
                    )
                }.pickerStyle(.menu)
                Button {
                    renameText = workout.name
                    isRenaming = true
                } label: {
                    Label("Переименовать", systemImage: "pencil")
                }
                Button(action: duplicate) {
                    Label("Дублировать", systemImage: "plus.square.on.square")
                }
                if !workout.entries.isEmpty {
                    Button {
                        setReordering(true)
                    } label: {
                        Label("Изменить список", systemImage: "list.bullet")
                    }
                }
                Divider()
                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    Label("Удалить", systemImage: "trash")
                }
            } label: {
                Image(systemName: menuSymbolName)
            }
            .accessibilityLabel("Действия")
        }
    }

    /// iOS 26 draws toolbar buttons inside their own glass circle, a second circle would be noise.
    private var menuSymbolName: String {
        if #available(iOS 26.0, *) {
            return "ellipsis"
        }
        return "ellipsis.circle"
    }

    // MARK: - Content

    private func content(_ workout: Workout) -> some View {
        // Everything the screen shows is read from the store right here, inside `body`, and not in the lazy
        // row closures: a changed plan or a started session always refreshes the screen.
        let rows = makeRows(for: workout)
        let state = startState(for: workout)
        return Group {
            if rows.isEmpty {
                VStack(spacing: 0) {
                    fullName.padding(.horizontal, Metrics.screenPadding).padding(.top, 8)
                    emptyState
                }
            } else {
                exerciseList(rows)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            startBar(state)
        }
        // Only the stale snapshot is on screen while the deleted workout is being popped.
        .allowsHitTesting(liveWorkout != nil)
    }

    /// What one exercise card shows.
    private struct Row: Identifiable, Equatable {
        /// Id of the `WorkoutEntry`.
        let id: UUID
        let exerciseID: String
        let position: Int
        let name: String
        let planLine: String
    }

    private func makeRows(for workout: Workout) -> [Row] {
        workout.entries.enumerated().map { index, entry in
            Row(
                id: entry.id,
                exerciseID: entry.exerciseID,
                position: index + 1,
                name: store.exercise(entry.exerciseID).name,
                planLine: WorkoutPlanLine.text(
                    specs: store.planSpecs(for: entry.exerciseID),
                    style: store.style(for: entry.exerciseID)
                )
            )
        }
    }

    @ViewBuilder
    private var fullName: some View {
        if let name = shownWorkout?.name, name.count > 22 {
            Text(name)
                .font(.title3.weight(.bold))
                .foregroundStyle(theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    private func exerciseList(_ rows: [Row]) -> some View {
        List {
            fullName.gymListRow()
            ForEach(rows) { row in
                exerciseRow(row, count: rows.count)
            }
            .onMove { source, destination in
                store.moveEntries(inWorkout: workoutID, fromOffsets: source, toOffset: destination)
            }
            // Gives the edit mode its "−" buttons; the swipe has its own action below.
            .onDelete { store.removeEntries(atOffsets: $0, fromWorkout: workoutID) }

            Button {
                isPickerPresented = true
            } label: {
                // A plain stack instead of `Label`: inside a list a label gets its own icon column.
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .accessibilityHidden(true)
                    Text("Добавить упражнение")
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .padding(.top, 4)
            .gymListRow()

            // While the workout is being put together: a clear end, without wondering whether "back" loses anything.
            if router.draftWorkoutID == workoutID, !isReordering {
                VStack(spacing: 8) {
                    Button("Готово") {
                        Haptics.success()
                        close()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Text("Тренировка сохранена. Нажми на упражнение, чтобы настроить вес и подходы.")
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .gymListRow()
            }

            if rows.count > 1 {
                Text(isReordering
                     ? "Перетаскивай за значок справа, убирай кнопкой слева"
                     : "Удерживай, чтобы перетащить. Смахни влево, чтобы убрать")
                    .font(.footnote)
                    .foregroundStyle(theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                    .gymListRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
        .environment(\.editMode, $editMode)
    }

    private func exerciseRow(_ row: Row, count: Int) -> some View {
        Button {
            push(.exercise(row.exerciseID))
        } label: {
            WorkoutExerciseCard(
                position: row.position,
                name: row.name,
                planLine: row.planLine,
                showsHandle: !isReordering
            )
        }
        .buttonStyle(CardButtonStyle())
        .disabled(isReordering)
        .accessibilityHint("Открыть упражнение")
        .accessibilityActions {
            // The same reordering for VoiceOver, where dragging is not an option.
            if row.position > 1 {
                Button("Переместить выше") { move(from: row.position - 1, to: row.position - 2) }
            }
            if row.position < count {
                Button("Переместить ниже") { move(from: row.position - 1, to: row.position + 1) }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // No confirmation: the plan of the exercise stays remembered, adding it back restores everything.
            Button(role: .destructive) {
                remove(row.id)
            } label: {
                Label("Убрать", systemImage: "trash")
            }
            .tint(theme.destructive)
        }
        .gymListRow()
    }

    private var emptyState: some View {
        let placeholder = EmptyStateView(
            systemImage: "dumbbell",
            title: "Добавь упражнения",
            message: "Собери тренировку из упражнений. Вес и подходы каждого запомнятся и подставятся в следующий раз.",
            actionTitle: "Добавить упражнение",
            action: { isPickerPresented = true }
        )
        // Centred when it fits, scrollable on small screens with large text.
        return ViewThatFits(in: .vertical) {
            placeholder
                .padding(.vertical, 24)
                .frame(maxHeight: .infinity)
            ScrollView {
                placeholder
                    .padding(.vertical, 24)
            }
        }
    }

    private var missingState: some View {
        EmptyStateView(
            systemImage: "tray",
            title: "Тренировки больше нет",
            message: "Похоже, её удалили. Вернись к списку и выбери другую."
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Start button

    private enum StartState: Equatable {
        case start
        case resume
        case blocked(sessionTitle: String)
        case empty

        var caption: String {
            switch self {
            case .start: return "Начать тренировку"
            case .resume: return "Продолжить тренировку"
            case .blocked: return "Идёт другая тренировка"
            case .empty: return "Добавь упражнения, чтобы начать"
            }
        }
    }

    private func startState(for workout: Workout) -> StartState {
        if let session = store.activeSession {
            if session.workoutID == workoutID { return .resume }
            return workout.entries.isEmpty ? .empty : .blocked(sessionTitle: session.title)
        }
        return workout.entries.isEmpty ? .empty : .start
    }

    /// The big round play button from the sketch, pinned under the list.
    private func startBar(_ state: StartState) -> some View {
        VStack(spacing: 6) {
            Button {
                startTapped(state)
            } label: {
                Image(systemName: "play.fill")
                    .offset(x: 2) // optical centre of the triangle
            }
            .buttonStyle(CircleButtonStyle(diameter: 76))
            .disabled(state == .empty)
            .accessibilityLabel(state.caption)

            Text(state.caption)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Metrics.screenPadding)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background {
            theme.background.ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(theme.stroke)
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Actions

    private func startTapped(_ state: StartState) {
        switch state {
        case .start:
            if store.startSession(workoutID: workoutID) {
                router.draftWorkoutID = nil
                Haptics.medium()
                editMode = .inactive
                router.openSession()
            }
        case .resume:
            Haptics.light()
            router.openSession()
        case .blocked(let sessionTitle):
            blockingTitle = sessionTitle
            Haptics.warning()
            isBlockedAlertPresented = true
        case .empty:
            break
        }
    }

    private func setReordering(_ isOn: Bool) {
        withAnimation {
            editMode = isOn ? .active : .inactive
        }
    }

    private func move(from index: Int, to destination: Int) {
        withAnimation {
            store.moveEntries(inWorkout: workoutID, fromOffsets: IndexSet(integer: index), toOffset: destination)
        }
    }

    private func remove(_ entryID: UUID) {
        withAnimation {
            store.removeEntry(entryID, fromWorkout: workoutID)
        }
    }

    /// Opens the copy right away, so it is obvious that it was created and it can be edited at once.
    private func duplicate() {
        guard let copy = store.duplicateWorkout(workoutID) else { return }
        Haptics.success()
        push(.workout(copy.id))
    }

    /// Pushes onto the stack of the visible tab — the screen can live in either of them.
    private func push(_ route: Route) {
        switch router.selectedTab {
        case .workouts:
            guard router.workoutsPath.last != route else { return }
            router.workoutsPath.append(route)
        case .progress:
            guard router.progressPath.last != route else { return }
            router.progressPath.append(route)
        }
    }

    /// Removes this screen (and anything pushed on top of it) from the navigation stack.
    private func close() {
        let route = Route.workout(workoutID)
        var removed = false
        if let index = router.workoutsPath.lastIndex(of: route) {
            router.workoutsPath.removeSubrange(index...)
            removed = true
        }
        if let index = router.progressPath.lastIndex(of: route) {
            router.progressPath.removeSubrange(index...)
            removed = true
        }
        if !removed {
            dismiss()
        }
    }
}
