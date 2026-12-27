import SwiftUI

/// Destinations pushed inside the tab navigation stacks.
/// Push with `NavigationLink(value: Route.workout(id))` — the stacks in `MainTabView` resolve them.
enum Route: Hashable {
    /// A workout template: its exercises and the start button.
    case workout(UUID)
    /// Exercise screen outside of a running workout: technique hint, remembered sets, history.
    case exercise(String)
    /// The same screen opened from the progress tab: the statistics come first.
    case exerciseStats(String)
    /// A finished workout from the history.
    case historySession(UUID)
    case profile
}

enum AppTab: Hashable {
    case workouts
    case progress
}

/// UI-only navigation state (not persisted).
@Observable
final class AppRouter {
    var selectedTab: AppTab = .workouts
    var workoutsPath: [Route] = []
    var progressPath: [Route] = []
    /// Presents the active workout screen full screen. The session itself lives in `AppStore.activeSession`,
    /// so the screen can be collapsed and reopened without losing anything.
    var isSessionPresented = false
    /// Time of the last set of a forgotten workout the user chose to go on with: do not ask about it again.
    var continuedAfter: Date?

    /// The workout that is being put together right now: its screen ends with "Готово".
    var draftWorkoutID: UUID?

    func openSession() {
        isSessionPresented = true
    }

    func closeSession() {
        isSessionPresented = false
    }
}
