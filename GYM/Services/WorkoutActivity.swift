import ActivityKit
import Foundation

struct WorkoutActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var name: String
        /// Current set as text: "60 кг × 10", "Свой вес × 12". `nil` when every set is done.
        var values: String?
        var done: Int
        var total: Int
        var restEnd: Date?
    }
    let sessionID: UUID
    let started: Date
}

/// The running workout for the home screen widget. The widget runs in its own process and does not see
/// the Live Activities of the app, so the app leaves the state in the shared container.
enum SharedWorkout {
    private static let defaults = UserDefaults(suiteName: "group.com.yanisderbikov.GYM")

    static var state: WorkoutActivity.ContentState? {
        get { defaults?.data(forKey: "workout").flatMap { try? JSONDecoder().decode(WorkoutActivity.ContentState.self, from: $0) } }
        set { defaults?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "workout") }
    }
}
