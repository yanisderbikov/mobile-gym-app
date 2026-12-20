import ActivityKit
import Foundation

struct WorkoutActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var name: String
        var weight: Double?
        var reps: Int?
        var done: Int
        var total: Int
        var restEnd: Date?
    }
    let sessionID: UUID
    let started: Date
}
