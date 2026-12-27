import SwiftUI

/// "Подходы | Комплекс": how an exercise is recorded. Themed: the system segmented control ignores the pink theme.
struct ExerciseModePicker: View {
    @Environment(\.theme) private var theme
    let isComplex: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: 0) {
            segment("Подходы и вес", value: false)
            segment("Комплекс", value: true)
        }
        .background(theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
                .strokeBorder(theme.stroke, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .animation(.easeOut(duration: 0.18), value: isComplex)
        .accessibilityElement(children: .contain)
    }

    private func segment(_ title: String, value: Bool) -> some View {
        let isSelected = value == isComplex
        return Button {
            guard !isSelected else { return }
            Haptics.light()
            onChange(value)
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(isSelected ? theme.onAccent : theme.textPrimary)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: Metrics.minTap)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: Metrics.controlRadius - 4, style: .continuous)
                            .fill(theme.accent)
                            .padding(4)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Takes the place of the sets while an exercise is recorded as a complex.
struct ExerciseComplexCard: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(theme.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Без весов и подходов")
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                Text("На тренировке просто отметишь, что комплекс сделан, и он запишется в историю. Удобно для пресса по видео или растяжки.")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .gymCard()
        .accessibilityElement(children: .combine)
    }
}
