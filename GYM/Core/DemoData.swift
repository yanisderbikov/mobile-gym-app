import Foundation

#if DEBUG
/// Sample data for development builds and screenshots (see `DebugLaunch`).
enum DemoData {
    static func load(into store: AppStore, gender: Gender, startSession: Bool, now: Date = Date()) {
        store.completeOnboarding(UserProfile(gender: gender, weightKg: gender == .male ? 82 : 58, heightCm: gender == .male ? 181 : 166))

        let legs = store.createWorkout(name: "Тренировка ног", exerciseIDs: ["squat-barbell", "leg-press", "romanian-deadlift"])
        let back = store.createWorkout(name: "Спина", exerciseIDs: ["pull-up", "lat-pulldown"])
        store.createWorkout(name: "Грудь", exerciseIDs: ["bench-press"])

        setPlan(store, "squat-barbell", weight: 80, reps: 8, sets: 4)
        setPlan(store, "leg-press", weight: 140, reps: 12, sets: 3)
        setPlan(store, "romanian-deadlift", weight: 30, reps: 10, sets: 3)
        setPlan(store, "lat-pulldown", weight: 45, reps: 12, sets: 3)
        setPlan(store, "bench-press", weight: 60, reps: 8, sets: 3)

        // Six weeks of history with slowly growing weights, so statistics and charts have something to show.
        var sessions: [WorkoutSession] = []
        for week in 0..<6 {
            let daysAgo = Double((5 - week) * 7 + 2)
            let start = now.addingTimeInterval(-daysAgo * 86_400)
            let step = Double(week) * 2.5
            sessions.append(finishedSession(
                workout: legs, start: start, minutes: 52 + week,
                exercises: [
                    ("squat-barbell", [SetSpec](repeating: SetSpec(weight: 65 + step, reps: 8), count: 4)),
                    ("leg-press", [SetSpec](repeating: SetSpec(weight: 120 + step * 2, reps: 12), count: 3)),
                    ("romanian-deadlift", [SetSpec](repeating: SetSpec(weight: 20 + step, reps: 10), count: 3)),
                ]
            ))
            sessions.append(finishedSession(
                workout: back, start: start.addingTimeInterval(2 * 86_400), minutes: 38 + week,
                exercises: [
                    ("pull-up", [SetSpec(weight: 0, reps: 6 + week), SetSpec(weight: 0, reps: 5 + week), SetSpec(weight: 0, reps: 4 + week)]),
                    ("lat-pulldown", [SetSpec](repeating: SetSpec(weight: 35 + step, reps: 12), count: 3)),
                ]
            ))
        }
        store.debugInsertHistory(sessions)

        if startSession, store.startSession(workoutID: legs.id) {
            for _ in 0..<5 {
                store.completeCurrentSet()
            }
        }
    }

    private static func setPlan(_ store: AppStore, _ exerciseID: String, weight: Double, reps: Int, sets: Int) {
        while store.plan(for: exerciseID).count < sets {
            store.addPlanSet(exerciseID: exerciseID)
        }
        if let first = store.plan(for: exerciseID).first {
            store.updatePlanSet(exerciseID: exerciseID, setID: first.id, weight: weight, reps: reps)
        }
    }

    private static func finishedSession(
        workout: Workout,
        start: Date,
        minutes: Int,
        exercises: [(String, [SetSpec])]
    ) -> WorkoutSession {
        var order = 0
        let total = exercises.reduce(0) { $0 + $1.1.count }
        let secondsPerSet = Double(minutes * 60) / Double(max(total, 1))
        let sessionExercises = exercises.map { exerciseID, specs in
            SessionExercise(exerciseID: exerciseID, sets: specs.map { spec in
                defer { order += 1 }
                return SessionSet(
                    weight: spec.weight,
                    reps: spec.reps,
                    completedAt: start.addingTimeInterval(Double(order + 1) * secondsPerSet),
                    doneOrder: order
                )
            })
        }
        var session = WorkoutSession(workoutID: workout.id, title: workout.name, startedAt: start, exercises: sessionExercises)
        session.finishedAt = start.addingTimeInterval(Double(minutes * 60))
        session.cursorExerciseID = nil
        session.completionCounter = order
        return session
    }
}
#endif
