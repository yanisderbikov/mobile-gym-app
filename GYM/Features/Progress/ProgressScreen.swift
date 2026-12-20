import SwiftUI

/// Root of the "Прогресс" tab: totals, the history of finished workouts and statistics per exercise.
struct ProgressScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    @State private var segment: ProgressSegment = .history
    /// Start of the current day: "Сегодня / Вчера" and the 30-day counter are relative to it.
    @State private var today = Calendar.current.startOfDay(for: Date())
    @State private var deleteCandidate: ProgressOverview.SessionRow?

    var body: some View {
        // Totals and history rows are derived once per body evaluation, not per row.
        let overview = ProgressOverview(store: store, today: today)

        List {
            tiles(overview)
                .gymListRow()

            ProgressSegmentControl(selection: $segment)
                .padding(.top, 6)
                .gymListRow()

            switch segment {
            case .history:
                historyRows(overview)
            case .exercises:
                exerciseRows
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .contentMargins(.bottom, Metrics.screenPadding, for: .scrollContent)
        .screenBackground()
        .hardTopScrollEdge()
        .navigationTitle(theme.heading("Прогресс"))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .confirmationDialog(
            "Удалить запись о тренировке?",
            isPresented: isConfirmingDelete,
            titleVisibility: .visible,
            presenting: deleteCandidate
        ) { row in
            Button("Удалить", role: .destructive) {
                Haptics.medium()
                withAnimation {
                    store.deleteHistorySession(row.id)
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: { _ in
            Text("Статистика упражнений изменится.")
        }
        .onAppear(perform: refreshToday)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshToday() }
        }
    }

    // MARK: Totals

    private func tiles(_ overview: ProgressOverview) -> some View {
        HStack(spacing: 10) {
            ProgressStatTile(
                value: "\(overview.workoutsCount)",
                caption: Fmt.plural(overview.workoutsCount, "Тренировка", "Тренировки", "Тренировок"),
                spokenText: Fmt.workouts(overview.workoutsCount)
            )
            ProgressStatTile(value: "\(overview.recentCount)", caption: "За 30 дней")
            ProgressStatTile(value: Fmt.volume(overview.totalVolumeKg), caption: "Поднято")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: History

    @ViewBuilder
    private func historyRows(_ overview: ProgressOverview) -> some View {
        if overview.months.isEmpty {
            EmptyStateView(
                systemImage: "clock.arrow.circlepath",
                title: "Истории пока нет",
                message: "Закончи тренировку — запись о ней появится здесь: время, подходы и поднятый вес.",
                actionTitle: "К тренировкам",
                action: showWorkouts
            )
            .padding(.vertical, 40)
            .gymListRow()
        } else {
            ForEach(overview.months) { month in
                if overview.showsMonthTitles {
                    SectionTitle(month.title)
                        .padding(.horizontal, 4)
                        .padding(.top, 14)
                        .gymListRow()
                }
                ForEach(month.rows) { row in
                    Button {
                        open(.historySession(row.id))
                    } label: {
                        ProgressHistoryCard(row: row, today: today)
                    }
                    .buttonStyle(CardButtonStyle())
                    .accessibilityHint("Открыть тренировку")
                    .gymListRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        // No destructive role: the row must stay in place until the deletion is confirmed.
                        Button {
                            Haptics.warning()
                            deleteCandidate = row
                        } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                        .tint(theme.destructive)
                    }
                }
            }
        }
    }

    // MARK: Exercises

    @ViewBuilder
    private var exerciseRows: some View {
        let exerciseIDs = store.performedExerciseIDs()
        if exerciseIDs.isEmpty {
            EmptyStateView(
                systemImage: "chart.bar.xaxis",
                title: "Статистики пока нет",
                message: "После первой тренировки здесь появятся твои упражнения: прошлые веса, подходы и рекорды.",
                actionTitle: "К тренировкам",
                action: showWorkouts
            )
            .padding(.vertical, 40)
            .gymListRow()
        } else {
            ForEach(exerciseIDs, id: \.self) { exerciseID in
                Button {
                    open(.exerciseStats(exerciseID))
                } label: {
                    ProgressExerciseCard(exerciseID: exerciseID, today: today)
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityHint("Открыть статистику упражнения")
                .gymListRow()
            }
        }
    }

    // MARK: Actions

    private var isConfirmingDelete: Binding<Bool> {
        Binding(
            get: { deleteCandidate != nil },
            set: { isPresented in
                if !isPresented { deleteCandidate = nil }
            }
        )
    }

    private func open(_ route: Route) {
        // A quick double tap must not push the same screen twice.
        guard router.progressPath.last != route else { return }
        router.progressPath.append(route)
    }

    private func showWorkouts() {
        Haptics.light()
        router.selectedTab = .workouts
    }

    private func refreshToday() {
        let start = Calendar.current.startOfDay(for: Date())
        if start != today { today = start }
    }
}
