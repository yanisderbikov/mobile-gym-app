import Foundation

/// What to do instead of an exercise when its place in the gym is taken. A short list on purpose:
/// it is read in the middle of a workout.
struct Replacements: Hashable {
    /// The same movement with other equipment.
    var similar: [ExerciseDef] = []
    /// Another movement for the same muscles.
    var sameMuscles: [ExerciseDef] = []

    var all: [ExerciseDef] { similar + sameMuscles }

    /// Movements that load the same muscles, the closest first. The keys are `ExerciseDef.pattern`.
    /// Empty: only the movement itself does the job, squats do not replace calf raises.
    static let related: [String: [String]] = [
        "horizontal-push": ["incline-push", "chest-fly"],
        "incline-push": ["horizontal-push", "vertical-push", "chest-fly"],
        "chest-fly": ["horizontal-push", "incline-push"],
        "vertical-pull": ["horizontal-pull", "pullover"],
        "horizontal-pull": ["vertical-pull", "rear-delt", "pullover"],
        "pullover": ["vertical-pull", "horizontal-pull"],
        "back-extension": ["hinge", "hip-thrust", "glute-kickback"],
        "shrug": ["upright-row"],
        "vertical-push": ["incline-push", "lateral-raise", "front-raise"],
        "lateral-raise": ["upright-row", "vertical-push"],
        "front-raise": ["vertical-push", "incline-push"],
        "rear-delt": ["horizontal-pull", "upright-row"],
        "upright-row": ["lateral-raise", "vertical-push", "shrug"],
        "biceps-curl": [],
        "triceps-extension": ["triceps-press"],
        "triceps-press": ["triceps-extension", "horizontal-push"],
        "squat": ["lunge", "hip-thrust", "leg-extension"],
        "lunge": ["squat", "hip-thrust", "glute-kickback"],
        "hinge": ["back-extension", "hip-thrust", "leg-curl"],
        "leg-extension": ["squat", "lunge"],
        "leg-curl": ["hinge", "back-extension"],
        "calf-raise": [],
        "hip-adduction": ["squat", "lunge"],
        "hip-thrust": ["glute-kickback", "hinge", "lunge", "back-extension"],
        "glute-abduction": ["glute-kickback", "hip-thrust", "lunge"],
        "glute-kickback": ["glute-abduction", "hip-thrust", "back-extension"],
        "core-flexion": ["leg-raise", "core-rotation", "core-stability"],
        "leg-raise": ["core-flexion", "core-stability"],
        "core-stability": ["core-flexion", "leg-raise"],
        "core-rotation": ["core-flexion", "core-stability"],
    ]

    /// Done on the same machine or bar: when one is taken, so is the other.
    static let samePlace: [Set<String>] = [
        ["leg-extension", "single-leg-extension"], ["hanging-leg-raise", "hanging-knee-raise"], ["pull-up", "chin-up"],
        ["lat-pulldown", "close-grip-lat-pulldown"], ["triceps-pushdown", "rope-pushdown"],
        ["bench-press", "close-grip-bench-press"], ["smith-squat", "smith-hip-thrust"], ["leg-press", "leg-press-calf-raise"],
    ]

    private static let maxSimilar = 8
    private static let maxSameMuscles = 6
    /// From one related movement, so the list does not fill up with variants of a single one.
    private static let maxPerPattern = 2

    /// - Parameters:
    ///   - excluded: exercises that are already in the workout.
    ///   - performed: exercises the user has done before: their weights are known.
    static func find(
        for source: ExerciseDef, among exercises: [ExerciseDef], excluded: Set<String>, performed: Set<String>
    ) -> Replacements {
        let taken = samePlace.filter { $0.contains(source.id) }.reduce(into: excluded.union([source.id])) { $0.formUnion($1) }
        let candidates = exercises.filter { !taken.contains($0.id) }

        /// The best first. Other equipment is likely to be free when the place for this one is taken,
        /// and every machine is a place of its own.
        func ranked(_ list: [ExerciseDef]) -> [ExerciseDef] {
            func score(_ exercise: ExerciseDef) -> Int {
                (exercise.muscle == source.muscle ? 4 : 0)
                    + (exercise.equipment != source.equipment || source.equipment == .machine ? 2 : 0)
                    + (performed.contains(exercise.id) ? 1 : 0)
            }
            return list.enumerated()
                .sorted { a, b in
                    let (first, second) = (score(a.element), score(b.element))
                    return first != second ? first > second : a.offset < b.offset
                }
                .map(\.element)
        }

        var result = Replacements()
        // "complex" is a way of recording, not a movement.
        if !source.pattern.isEmpty, source.pattern != "complex" {
            result.similar = Array(ranked(candidates.filter { $0.pattern == source.pattern }).prefix(maxSimilar))
        }
        var picked = Set(result.similar.map(\.id))
        func add(_ exercises: [ExerciseDef], limit: Int) {
            for exercise in exercises.prefix(limit) where result.sameMuscles.count < maxSameMuscles {
                if picked.insert(exercise.id).inserted { result.sameMuscles.append(exercise) }
            }
        }
        for (index, pattern) in (related[source.pattern] ?? []).enumerated() {
            // One more from the closest movement.
            add(ranked(candidates.filter { $0.pattern == pattern }), limit: index == 0 ? maxPerPattern + 1 : maxPerPattern)
        }
        // An own exercise or a complex: only the muscle group is known.
        if related[source.pattern] == nil, source.muscle != .other {
            let rest = candidates.filter { $0.muscle == source.muscle && !picked.contains($0.id) }
            add(ranked(rest), limit: maxSameMuscles)
        }
        // The user's own exercises have no movement either: last, but always there.
        let own = ranked(candidates.filter { $0.isCustom && $0.muscle == source.muscle && !picked.contains($0.id) })
        if source.muscle != .other { result.sameMuscles += own.prefix(maxPerPattern) }
        return result
    }
}
