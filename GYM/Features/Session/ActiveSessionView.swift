import SwiftUI
import UIKit

/// Destinations pushed inside the active workout's own navigation stack.
private enum SessionRoute: Hashable {
    /// The exercise screen of a session exercise: technique hint and all its sets.
    case exercise(UUID)
}

/// The active workout screen ("Экран активн. трен." on the sketch). Presented full screen by `MainTabView`
/// when `AppRouter.isSessionPresented`.
///
/// Shows the running workout; after "Закончить и сохранить" the same cover shows the summary.
struct ActiveSessionView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router

    /// Set once the workout is finished and recorded (`store.activeSession` is `nil` from then on).
    @State private var summary: SessionSummary?
    @State private var path = NavigationPath()
    /// The latest state of the workout. Stays on screen, frozen, while the cover slides away after
    /// "Отменить тренировку" — instead of flashing an empty screen.
    @State private var lastSession: WorkoutSession?

    /// Nothing left to show: the workout was cancelled, or the screen was opened without one.
    private var isClosing: Bool {
        summary == nil && store.activeSession == nil
    }

    var body: some View {
        Group {
            if let summary {
                SessionSummaryView(summary: summary) {
                    router.closeSession()
                }
                .transition(.opacity)
            } else if let session = store.activeSession ?? lastSession {
                NavigationStack(path: $path) {
                    SessionWorkoutView(
                        session: session,
                        isFrontmost: { path.isEmpty },
                        onOpenExercise: openExercise,
                        onFinish: finish
                    )
                    .navigationDestination(for: SessionRoute.self) { route in
                        switch route {
                        case .exercise(let id):
                            ExerciseScreen(context: .session(sessionExerciseID: id))
                        }
                    }
                    // Links to the regular app routes keep working inside the cover as well.
                    .navigationDestination(for: Route.self) { route in
                        RouteDestination(route: route)
                    }
                }
                .allowsHitTesting(store.activeSession != nil)
                .transition(.opacity)
            } else {
                // The cover is on its way out.
                SessionClosedFallback {
                    router.closeSession()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
        .onAppear {
            lastSession = store.activeSession
            closeIfNothingToShow()
        }
        .task(id: summary == nil ? store.activeSession : nil) {
            // The phone must not fall asleep between sets, but a forgotten workout (or the summary)
            // must not drain the battery either. Every change of the workout starts the countdown again.
            let isRunning = summary == nil && store.activeSession != nil
            UIApplication.shared.isIdleTimerDisabled = isRunning
            guard isRunning else { return }
            try? await Task.sleep(for: .seconds(15 * 60))
            if !Task.isCancelled { UIApplication.shared.isIdleTimerDisabled = false }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: store.activeSession) { _, session in
            if let session {
                lastSession = session
            }
            closeIfNothingToShow()
        }
        .task(id: isClosing) {
            // Safety net: if the cover is still here a moment after it was told to close, drop the frozen
            // workout so the fallback can close it again and offer a way out.
            guard isClosing else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            lastSession = nil
        }
    }

    private func closeIfNothingToShow() {
        if isClosing {
            router.closeSession()
        }
    }

    private func openExercise(_ id: UUID) {
        // A quick double tap must not push the screen twice.
        guard path.isEmpty else { return }
        path.append(SessionRoute.exercise(id))
    }

    /// Records the workout and switches the cover to the summary.
    private func finish() {
        guard let result = store.finishSession() else {
            // Nothing was done: the store dropped the session.
            router.closeSession()
            return
        }
        Haptics.success()
        path = NavigationPath()
        withAnimation(.easeInOut(duration: 0.25)) {
            summary = result
        }
    }
}

/// Empty themed screen behind the closing cover. If the cover is somehow still there after a moment,
/// it closes it again and offers a way out, so nobody gets stuck on a blank screen.
private struct SessionClosedFallback: View {
    let onClose: () -> Void

    @State private var showsClose = false

    var body: some View {
        VStack {
            if showsClose {
                EmptyStateView(
                    systemImage: "dumbbell",
                    title: "Тренировка не идёт",
                    message: "Начни тренировку с главного экрана.",
                    actionTitle: "Закрыть",
                    action: onClose
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            onClose()
            showsClose = true
        }
    }
}
