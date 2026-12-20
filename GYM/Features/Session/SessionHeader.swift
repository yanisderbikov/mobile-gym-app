import SwiftUI

/// Top of the active workout, like on the sketch: the workout name with the running clock under it,
/// plus the overall progress. Stays fixed above the exercise list.
struct SessionHeader: View {
    let session: WorkoutSession
    let onMinimize: () -> Void

    @Environment(\.theme) private var theme

    private var fraction: Double {
        guard session.totalSets > 0 else { return 0 }
        return min(1, Double(session.doneSets) / Double(session.totalSets))
    }

    var body: some View {
        VStack(spacing: 4) {
            titleRow
            clock
            progress
        }
        .padding(.horizontal, Metrics.screenPadding)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: onMinimize) {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(CircleButtonStyle(diameter: Metrics.minTap, prominent: false))
            .accessibilityLabel("Свернуть")
            .accessibilityHint("Тренировка продолжится")

            Text(theme.heading(session.title))
                .font(.headline)
                .foregroundStyle(theme.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)

            // Mirrors the collapse button so the title stays centred.
            Color.clear
                .frame(width: Metrics.minTap, height: Metrics.minTap)
                .accessibilityHidden(true)
        }
    }

    private var clock: some View {
        TimelineView(.periodic(from: session.startedAt, by: 1)) { context in
            Text(Fmt.duration(session.duration(now: context.date)))
                .font(.system(size: 44, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(theme.textPrimary)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Время тренировки")
                .accessibilityValue(Fmt.duration(session.duration(now: context.date)))
        }
    }

    @ViewBuilder
    private var progress: some View {
        if session.totalSets > 0 {
            progressContent
        }
    }

    private var progressContent: some View {
        VStack(spacing: 8) {
            Text(SessionText.setsOutOf(session.doneSets, session.totalSets))
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(theme.textSecondary)
                .accessibilityLabel("Выполнено \(SessionText.setsOutOf(session.doneSets, session.totalSets))")
            SessionProgressBar(fraction: fraction)
        }
    }
}

/// Thin bar under the clock: share of completed sets.
private struct SessionProgressBar: View {
    let fraction: Double

    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(theme.stroke)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(theme.positive)
                        .frame(width: max(0, proxy.size.width * fraction))
                }
        }
        .frame(height: 4)
        .animation(SessionMotion.quick, value: fraction)
        .accessibilityHidden(true)
    }
}
