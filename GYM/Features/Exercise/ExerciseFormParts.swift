import SwiftUI

/// Lays its children out in rows and wraps to the next row when the width runs out (chips, badges).
struct ExerciseFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = fittedSize(of: subview, maxWidth: maxWidth)
            if x > 0, x + size.width > maxWidth + 0.5 {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            widest = max(widest, x + size.width)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: widest, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = fittedSize(of: subview, maxWidth: bounds.width)
            if x > 0, x + size.width > bounds.width + 0.5 {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: bounds.minX + x, y: bounds.minY + y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }

    /// Ideal size of a child, squeezed to the row width when it is wider than a whole row.
    private func fittedSize(of subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard maxWidth.isFinite, ideal.width > maxWidth else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }
}

/// The shared `Chip` with a comfortable 44 pt tall tap area (the capsule itself keeps its size).
struct ExerciseChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Chip(title: title, isSelected: isSelected, action: action)
            .frame(minHeight: Metrics.minTap)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
    }
}

/// "Pick one" control that shows every option at once as wrapping chips: one tap, nothing hidden in a menu.
struct ExerciseOptionPicker<Option: Identifiable & Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title)
            ExerciseFlowLayout(spacing: 8, lineSpacing: 0) {
                ForEach(options) { option in
                    ExerciseChip(title: label(option), isSelected: option == selection) {
                        selection = option
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ExerciseInputBoxModifier: ViewModifier {
    @Environment(\.theme) private var theme
    var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .background(theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
                    .strokeBorder(isFocused ? theme.tint : theme.stroke, lineWidth: isFocused ? 2 : 1)
            )
    }
}

extension View {
    /// Boxed look of text inputs in the exercise forms.
    func exerciseInputBox(isFocused: Bool) -> some View {
        modifier(ExerciseInputBoxModifier(isFocused: isFocused))
    }
}

/// Pinned bottom bar with the main action of a sheet or a form. Use inside `.safeAreaInset(edge: .bottom)`.
struct ExerciseBottomBar<Content: View>: View {
    @Environment(\.theme) private var theme
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(theme.stroke)
                .frame(height: 1)
            content
                .padding(.horizontal, Metrics.screenPadding)
                .padding(.vertical, 10)
        }
        .background(theme.background.ignoresSafeArea(edges: .bottom))
    }
}
