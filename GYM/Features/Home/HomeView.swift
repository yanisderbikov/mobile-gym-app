import SwiftUI

/// Root of the "Тренировки" tab — the main screen of the sketch: a list of workout cards and the round "+"
/// button at the bottom right. While a workout is running, a card on top brings the user back to it.
struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    @State private var today = Calendar.current.startOfDay(for: Date())
    @State private var isCreating = false
    @State private var editMode: EditMode = .inactive
    @State private var renameTarget: Workout?
    @State private var renameText = ""
    @State private var isRenaming = false
    @State private var deleteTarget: Workout?
    @State private var isConfirmingDelete = false

    private var isReordering: Bool {
        editMode.isEditing && store.workouts.count > 1
    }

    private var presets: [WorkoutPreset] {
        WorkoutPresets.all.filter { !$0.homeExerciseIDs.isEmpty }
    }

    var body: some View {
        List {
            if let session = store.activeSession {
                HomeResumeCard(session: session) {
                    Haptics.light()
                    router.openSession()
                }
                .gymListRow()
            }

            if store.workouts.isEmpty {
                emptyState
            } else {
                workoutRows
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
        // The "+" floats above the tab bar; as a safe-area inset it also reserves room under the last card.
        // On the empty screen the big "Создать тренировку" button does this job, and a floating "+"
        // would only cover the preset cards.
        .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
            if !store.workouts.isEmpty, !isReordering {
                addButton
            }
        }
        // The only keyboard here belongs to the rename alert: the "+" must not jump up behind it.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .screenBackground()
        .hardTopScrollEdge()
        .navigationTitle(theme.heading("Тренировки"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { trailingToolbarItem }
        }
        .sheet(isPresented: $isCreating) {
            HomeNewWorkoutSheet()
        }
        .workoutRenameAlert(isPresented: $isRenaming, text: $renameText) { name in
            if let target = renameTarget {
                store.renameWorkout(target.id, to: name)
            }
        }
        .workoutDeleteDialog(isPresented: $isConfirmingDelete, workoutName: deleteTarget?.name ?? "") {
            if let target = deleteTarget {
                delete(target)
            }
        }
        .onAppear { today = Calendar.current.startOfDay(for: Date()) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = Calendar.current.startOfDay(for: Date()) }
        }
        .onChange(of: router.workoutsPath) { _, path in
            if path.isEmpty { router.draftWorkoutID = nil }
        }
        .onChange(of: store.workouts.count) { _, count in
            if count < 2, editMode.isEditing {
                editMode = .inactive
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: - Navigation bar

    @ViewBuilder
    private var trailingToolbarItem: some View {
        if isReordering {
            Button("Готово") {
                withAnimation { editMode = .inactive }
            }
            .fontWeight(.semibold)
        } else {
            Button {
                push(.profile)
            } label: {
                Image(systemName: "person.crop.circle")
            }
            .accessibilityLabel("Профиль")
        }
    }

    // MARK: - Workouts

    @ViewBuilder
    private var workoutRows: some View {
        // Read here, inside `body`, not in the lazy row closure.
        let runningWorkoutID = store.activeSession?.workoutID

        ForEach(store.workouts) { workout in
            Button {
                push(.workout(workout.id))
            } label: {
                HomeWorkoutCard(workout: workout, isRunning: workout.id == runningWorkoutID, today: today)
            }
            .buttonStyle(CardButtonStyle())
            .disabled(isReordering)
            .accessibilityHint("Открыть тренировку")
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .contextMenu { contextMenu(for: workout) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // Not a `.destructive` role: the row must stay in place until the deletion is confirmed.
                Button {
                    askToDelete(workout)
                } label: {
                    Label("Удалить", systemImage: "trash")
                }
                .tint(theme.destructive)
            }
            .gymListRow()
        }
        .onMove { source, destination in
            store.moveWorkouts(fromOffsets: source, toOffset: destination)
        }

        Text(hintText)
            .font(.footnote)
            .foregroundStyle(theme.textTertiary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .gymListRow()
    }

    private var hintText: String {
        if isReordering {
            return "Перетаскивай тренировки за значок справа"
        }
        if store.workouts.count > 1 {
            return "Удерживай тренировку, чтобы открыть меню или поменять порядок"
        }
        return "Удерживай тренировку, чтобы переименовать или удалить"
    }

    @ViewBuilder
    private func contextMenu(for workout: Workout) -> some View {
        Button {
            renameTarget = workout
            renameText = workout.name
            isRenaming = true
        } label: {
            Label("Переименовать", systemImage: "pencil")
        }
        Button {
            duplicate(workout)
        } label: {
            Label("Дублировать", systemImage: "plus.square.on.square")
        }
        if store.workouts.count > 1 {
            Button {
                withAnimation { editMode = .active }
            } label: {
                Label("Изменить порядок", systemImage: "arrow.up.arrow.down")
            }
        }
        Divider()
        Button(role: .destructive) {
            askToDelete(workout)
        } label: {
            Label("Удалить", systemImage: "trash")
        }
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        EmptyStateView(
            systemImage: "dumbbell.fill",
            title: "Создай первую тренировку",
            message: "Собери свой набор упражнений или возьми готовый шаблон. Веса и подходы приложение запомнит само.",
            actionTitle: "Создать тренировку",
            action: { isCreating = true }
        )
        .padding(.top, 32)
        .padding(.bottom, 16)
        .gymListRow()

        if !presets.isEmpty {
            SectionTitle("Готовые шаблоны")
                .padding(.top, 8)
                .gymListRow()

            ForEach(presets) { preset in
                Button {
                    create(from: preset)
                } label: {
                    HomePresetCard(preset: preset)
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityHint("Создать тренировку по шаблону")
                .gymListRow()
            }
        }
    }

    // MARK: - "+" button

    private var addButton: some View {
        Button {
            Haptics.light()
            isCreating = true
        } label: {
            Image(systemName: "plus")
        }
        .buttonStyle(CircleButtonStyle(diameter: 60))
        .shadow(color: theme.onAccent.opacity(0.25), radius: 8, y: 4)
        .accessibilityLabel("Новая тренировка")
        .padding(.trailing, Metrics.screenPadding)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: - Actions

    /// Home is the root of the tab, so a repeated tap during the transition must not push twice.
    private func push(_ route: Route) {
        guard router.workoutsPath.isEmpty else { return }
        router.workoutsPath.append(route)
    }

    private func create(from preset: WorkoutPreset) {
        let workout = store.createWorkout(name: preset.name, exerciseIDs: preset.homeExerciseIDs)
        Haptics.success()
        router.draftWorkoutID = workout.id
        push(.workout(workout.id))
    }

    private func duplicate(_ workout: Workout) {
        withAnimation {
            _ = store.duplicateWorkout(workout.id)
        }
        Haptics.light()
    }

    private func askToDelete(_ workout: Workout) {
        deleteTarget = workout
        isConfirmingDelete = true
    }

    private func delete(_ workout: Workout) {
        Haptics.warning()
        withAnimation {
            store.deleteWorkout(workout.id)
        }
    }
}
