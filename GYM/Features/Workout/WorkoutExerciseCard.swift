import SwiftUI

/// One exercise "плашка" of the workout screen: position, name, the remembered plan
/// ("30 кг × 10 · 3 подхода") and a drag handle, like on the sketch.
struct WorkoutExerciseCard: View {
    @Environment(\.theme) private var theme

    let position: Int
    let name: String
    let planLine: String
    /// Hidden while the system drag handles of the edit mode are on screen.
    let showsHandle: Bool

    @ScaledMetric(relativeTo: .subheadline) private var badgeSize: CGFloat = 30

    var body: some View {
        HStack(spacing: 12) {
            Text("\(position)")
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 3)
                .frame(width: badgeSize, height: badgeSize)
                .background(theme.surfaceRaised, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
                Text(planLine)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if showsHandle {
                Image(systemName: "line.3.horizontal")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.textTertiary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: Metrics.minTap)
        .gymCard()
    }
}

/// Text of the plan line under an exercise name.
enum WorkoutPlanLine {
    /// "30 кг × 10 · 3 подхода"; while no weight was entered yet for a weighted exercise —
    /// a gentle "Укажи вес · 3 подхода по 10".
    static func text(specs: [SetSpec], style: ExerciseStyle) -> String {
        if style.options.isComplex { return "Без весов и подходов" }
        let needsWeight = !style.bodyweight && !specs.isEmpty && specs.allSatisfy { $0.weight <= 0 }
        guard needsWeight else { return Fmt.planSummary(specs, style) }
        let sets = Fmt.sets(specs.count)
        guard let first = specs.first, specs.allSatisfy({ $0 == first }) else { return "Укажи вес · \(sets)" }
        let side = style.options.perSide ? " \(style.side)" : ""
        return "Укажи вес · \(sets) \(first.toFailure ? "до отказа" : "по \(first.reps)")\(side)"
    }
}
