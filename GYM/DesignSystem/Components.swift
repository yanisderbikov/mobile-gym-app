import SwiftUI
import UIKit

// MARK: - Card

private struct GymCardModifier: ViewModifier {
    @Environment(\.theme) private var theme
    var highlighted: Bool
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                    .strokeBorder(highlighted ? theme.strokeStrong : theme.stroke, lineWidth: highlighted ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }
}

private struct ScreenBackgroundModifier: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content.background(theme.background.ignoresSafeArea())
    }
}

private struct GymListRowModifier: ViewModifier {
    var vertical: CGFloat

    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: vertical, leading: Metrics.screenPadding, bottom: vertical, trailing: Metrics.screenPadding))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

extension View {
    /// The "плашка" from the sketch: rounded card with a hairline border. `highlighted` draws the bold border
    /// used for the exercise in progress.
    func gymCard(highlighted: Bool = false, padding: CGFloat = Metrics.cardPadding) -> some View {
        modifier(GymCardModifier(highlighted: highlighted, padding: padding))
    }

    /// Fills the screen with the theme background.
    func screenBackground() -> some View {
        modifier(ScreenBackgroundModifier())
    }

    /// Standard look of a row inside a `List`: no separators, transparent background, screen padding.
    /// Use together with `.listStyle(.plain)` and `.scrollContentBackground(.hidden)` on the list.
    func gymListRow(vertical: CGFloat = Metrics.rowSpacing / 2) -> some View {
        modifier(GymListRowModifier(vertical: vertical))
    }
}

// MARK: - Buttons

/// Full-width filled button for the main action of a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(theme.onAccent)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: Metrics.primaryButtonHeight)
            .background(theme.accent, in: RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Full-width outlined button for secondary actions.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var destructive = false
    var minHeight: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(destructive ? theme.destructive : theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background(theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
                    .strokeBorder(theme.stroke, lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Round icon button: the play button, "+", and the "<" / ">" arrows of the active workout.
struct CircleButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var diameter: CGFloat = 56
    /// Prominent = filled with the accent colour; otherwise an outlined circle.
    var prominent = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: diameter * 0.4, weight: .bold))
            .foregroundStyle(prominent ? theme.onAccent : theme.textPrimary)
            .frame(width: diameter, height: diameter)
            .background(prominent ? theme.accent : theme.surfaceRaised, in: Circle())
            .overlay(Circle().strokeBorder(prominent ? Color.clear : theme.stroke, lineWidth: 1))
            .contentShape(Circle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.3)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Button style for tappable cards: dims slightly while pressed, keeps the label untouched.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Small building blocks

/// Selectable capsule (filters, muscle groups).
struct Chip: View {
    @Environment(\.theme) private var theme
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(isSelected ? theme.onAccent : theme.textPrimary)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(isSelected ? theme.accent : theme.surfaceRaised, in: Capsule())
                .overlay(Capsule().strokeBorder(isSelected ? Color.clear : theme.stroke, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Small caption above a group of cards.
struct SectionTitle: View {
    @Environment(\.theme) private var theme
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(theme.heading(text))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Centered placeholder for empty lists.
struct EmptyStateView: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(theme.textTertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(theme.textPrimary)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 8)
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity)
    }
}

/// Small rounded label, e.g. the muscle group of an exercise.
struct Badge: View {
    @Environment(\.theme) private var theme
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(theme.surfaceRaised, in: Capsule())
    }
}

// MARK: - Haptics

enum Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

// MARK: - Navigation title

private struct GymInlineTitleModifier: ViewModifier {
    @Environment(\.theme) private var theme
    let title: String

    func body(content: Content) -> some View {
        content
            .navigationTitle(theme.heading(title))
            .navigationBarTitleDisplayMode(.inline)
            .solidNavigationBar()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(theme.heading(title))
                        .font(.headline)
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}

extension View {
    /// Inline navigation title in the theme's text colour and heading style
    /// (the system inline title ignores the theme and stays black in the pink theme).
    func gymInlineTitle(_ title: String) -> some View {
        modifier(GymInlineTitleModifier(title: title))
    }
}

private struct SolidNavigationBarModifier: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .toolbarBackground(theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

extension View {
    /// For inline titles. The iOS 26 bar is transparent: without this the cards scroll right behind the title.
    func solidNavigationBar() -> some View {
        modifier(SolidNavigationBarModifier())
    }

    /// The same for large titles, where a solid bar would hide the title itself.
    @ViewBuilder
    func hardTopScrollEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            self
        }
    }
}
