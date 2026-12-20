import SwiftUI

// Building blocks shared by the profile screen and the onboarding (both edit the same profile fields).

// MARK: - Gender card

/// Big selectable card "Мужчина" / "Женщина". The selected one gets the bold border and a check mark.
struct ProfileGenderCard: View {
    @Environment(\.theme) private var theme
    let gender: Gender
    let isSelected: Bool
    /// Onboarding uses the large variant, the profile screen the compact one.
    var isLarge = false
    let action: () -> Void

    private var symbolName: String {
        gender == .female ? "figure.stand.dress" : "figure.stand"
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: isLarge ? 14 : 8) {
                Image(systemName: symbolName)
                    .font(.system(size: isLarge ? 52 : 32, weight: .semibold))
                    .foregroundStyle(isSelected ? theme.textPrimary : theme.textSecondary)
                    // The figure symbols are taller than their point size (68 pt at 52, 42 pt at 32).
                    .frame(height: isLarge ? 68 : 42)
                Text(gender.title)
                    .font(.headline)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isSelected ? theme.tint : theme.textTertiary)
            }
            // maxHeight lets two cards in a row share the height of the taller one.
            .frame(maxWidth: .infinity, minHeight: isLarge ? 150 : 108, maxHeight: .infinity)
            .gymCard(highlighted: isSelected)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(gender.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Weight and height

enum ProfileBodyField: Hashable {
    case weight
    case height
}

enum ProfileBodyLimits {
    static let maxWeightKg: Double = 400
    static let maxHeightCm: Double = 260
}

/// Card with the two optional body metrics. A zero value means "not set" and is shown as a dash.
struct ProfileBodyFieldsCard: View {
    @Environment(\.theme) private var theme
    /// 0 = not set.
    let weightKg: Double
    /// 0 = not set.
    let heightCm: Double
    var focus: FocusState<ProfileBodyField?>.Binding
    let onWeight: (Double) -> Void
    let onHeight: (Double) -> Void

    var body: some View {
        VStack(spacing: 12) {
            ProfileBodyFieldRow(
                title: "Вес",
                unit: "кг",
                systemImage: "scalemass",
                accessibilityName: "Вес в килограммах",
                value: weightKg,
                maxValue: ProfileBodyLimits.maxWeightKg,
                field: .weight,
                focus: focus,
                onCommit: onWeight
            )
            Rectangle()
                .fill(theme.stroke)
                .frame(height: 1)
                .accessibilityHidden(true)
            ProfileBodyFieldRow(
                title: "Рост",
                unit: "см",
                systemImage: "ruler",
                accessibilityName: "Рост в сантиметрах",
                value: heightCm,
                maxValue: ProfileBodyLimits.maxHeightCm,
                field: .height,
                focus: focus,
                onCommit: onHeight
            )
        }
        .gymCard()
    }
}

private struct ProfileBodyFieldRow: View {
    @Environment(\.theme) private var theme
    /// Wide enough for "400,5" in the bold input font; grows with Dynamic Type.
    @ScaledMetric(relativeTo: .title3) private var inputWidth: CGFloat = 76

    let title: String
    let unit: String
    let systemImage: String
    let accessibilityName: String
    let value: Double
    let maxValue: Double
    let field: ProfileBodyField
    var focus: FocusState<ProfileBodyField?>.Binding
    let onCommit: (Double) -> Void

    private var isFocused: Bool { focus.wrappedValue == field }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.textSecondary)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                NumericField(
                    kind: .decimal(max: maxValue),
                    value: value,
                    focus: focus,
                    field: field,
                    emptyPlaceholder: "—",
                    showsPlaceholderForZero: true,
                    onCommit: onCommit
                )
                .frame(width: inputWidth)
                .accessibilityLabel(accessibilityName)
                Text(unit)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize()
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
                    .strokeBorder(isFocused ? theme.strokeStrong : theme.stroke, lineWidth: isFocused ? 2 : 1)
            )
            .layoutPriority(1)
        }
        // The whole row is the tap target, not just the digits.
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = field }
    }
}

/// Leading actions of the keyboard bar for the body fields: the number pad has no Return key,
/// so this is how you jump between weight and height.
enum ProfileBodyKeyboard {
    static func actions(focus: FocusState<ProfileBodyField?>.Binding) -> [KeyboardBar.Action] {
        let current = focus.wrappedValue
        return [
            KeyboardBar.Action(
                id: "weight",
                systemImage: "chevron.up",
                accessibilityLabel: "К весу",
                isEnabled: current == .height
            ) { focus.wrappedValue = .weight },
            KeyboardBar.Action(
                id: "height",
                systemImage: "chevron.down",
                accessibilityLabel: "К росту",
                isEnabled: current == .weight
            ) { focus.wrappedValue = .height },
        ]
    }
}

// MARK: - Toggle

/// Switch drawn with theme colours. The system switch keeps a white knob, which disappears on the
/// white "on" track of the black-and-white theme.
struct ProfileToggleStyle: ToggleStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                Capsule()
                    .fill(configuration.isOn ? theme.accent : theme.surfaceRaised)
                    .overlay(
                        Capsule().strokeBorder(configuration.isOn ? theme.accent : theme.stroke, lineWidth: 1)
                    )
                    .frame(width: 52, height: 32)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? theme.onAccent : theme.textTertiary)
                            .frame(width: 24, height: 24)
                            .padding(4)
                    }
                    .animation(.easeInOut(duration: 0.18), value: configuration.isOn)
            }
            .frame(minHeight: Metrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityRepresentation {
            // The explicit system style keeps this style from being applied to its own representation.
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
            .toggleStyle(.switch)
        }
    }
}

// MARK: - Status line

/// One-line result of an Apple Health operation shown right under the control that started it.
struct ProfileStatusLine: View {
    enum Kind {
        case loading
        case success
        case info
        case failure
    }

    @Environment(\.theme) private var theme
    let kind: Kind
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            switch kind {
            case .loading:
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.textSecondary)
            case .success:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(theme.positive)
            case .info:
                Image(systemName: "info.circle")
                    .foregroundStyle(theme.textSecondary)
            case .failure:
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(theme.destructive)
            }
            Text(text)
                .foregroundStyle(kind == .failure ? theme.destructive : theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Small explanatory text under a card.
struct ProfileCaption: View {
    @Environment(\.theme) private var theme
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

// MARK: - Apple Health results

/// Human-readable outcome of pulling weight and height from Apple Health.
enum ProfileHealthResult: Equatable {
    case received(weight: Bool, height: Bool)
    case denied

    init(snapshot: HealthService.BodySnapshot) {
        self = .received(weight: snapshot.weightKg != nil, height: snapshot.heightCm != nil)
    }

    var kind: ProfileStatusLine.Kind {
        switch self {
        case .received(let weight, let height):
            return (weight || height) ? .success : .info
        case .denied:
            return .failure
        }
    }

    var message: String {
        switch self {
        case .received(true, true):
            return "Вес и рост получены из Apple\u{00A0}Health"
        case .received(true, false):
            return "Вес получен из Apple\u{00A0}Health, рост введи вручную"
        case .received(false, true):
            return "Рост получен из Apple\u{00A0}Health, вес введи вручную"
        case .received(false, false):
            return "В\u{00A0}Apple\u{00A0}Health нет веса и роста — введи вручную"
        case .denied:
            return "Не удалось получить доступ к\u{00A0}Apple\u{00A0}Health"
        }
    }
}
