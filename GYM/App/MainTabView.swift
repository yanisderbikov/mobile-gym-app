import SwiftUI

/// Two tabs like on the sketch: workouts and progress. The active workout is a full-screen cover on top.
struct MainTabView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(HealthService.self) private var health
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            NavigationStack(path: $router.workoutsPath) {
                HomeView()
                    .navigationDestination(for: Route.self) { RouteDestination(route: $0) }
            }
            .tabItem { Label("Тренировки", systemImage: "dumbbell.fill") }
            .tag(AppTab.workouts)

            NavigationStack(path: $router.progressPath) {
                ProgressScreen()
                    .navigationDestination(for: Route.self) { RouteDestination(route: $0) }
            }
            .tabItem { Label("Прогресс", systemImage: "chart.line.uptrend.xyaxis") }
            .tag(AppTab.progress)
        }
        .fullScreenCover(isPresented: $router.isSessionPresented) {
            ActiveSessionView()
                .saveFailureAlert()
                .environment(store)
                .environment(router)
                .environment(health)
                .environment(\.theme, theme)
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .tint(theme.tint)
                .fontDesign(theme.fontDesign)
                .preferredColorScheme(theme.colorScheme)
        }
    }
}

/// Resolves a `Route` to its screen.
struct RouteDestination: View {
    let route: Route

    var body: some View {
        switch route {
        case .workout(let id):
            WorkoutDetailView(workoutID: id)
        case .exercise(let id):
            ExerciseScreen(context: .plan(exerciseID: id))
        case .exerciseStats(let id):
            ExerciseScreen(context: .plan(exerciseID: id), statsFirst: true)
        case .historySession(let id):
            HistorySessionView(sessionID: id)
        case .profile:
            ProfileView()
        }
    }
}
