import SwiftUI

/// Solid accessory bar that sits right above the keyboard while a field is being edited.
///
/// Number pads have no Return key, so this is how the keyboard is closed ("Готово") and how focus moves
/// between fields. It is a plain view pinned with `safeAreaInset`, not a system keyboard toolbar: on iOS 26
/// the system toolbar floats as a glass capsule *over* the content and covers buttons pinned to the bottom.
/// This bar reserves its own space, so nothing is ever overlapped.
struct KeyboardBar: View {
    struct Action: Identifiable {
        let id: String
        var title: String?
        var systemImage: String?
        var accessibilityLabel: String
        var isEnabled = true
        let handler: () -> Void
    }

    @Environment(\.theme) private var theme
    var leading: [Action] = []
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(leading) { action in
                Button(action: action.handler) {
                    Group {
                        if let systemImage = action.systemImage {
                            Image(systemName: systemImage)
                                .font(.system(size: 17, weight: .semibold))
                        } else {
                            Text(action.title ?? "")
                                .font(.body.weight(.medium))
                        }
                    }
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 10)
                    .frame(minWidth: Metrics.minTap, minHeight: Metrics.minTap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(action.isEnabled ? 1 : 0.3)
                .disabled(!action.isEnabled)
                .accessibilityLabel(action.accessibilityLabel)
            }

            Spacer(minLength: 8)

            Button(action: onDone) {
                Text("Готово")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 36)
                    .background(theme.accent, in: Capsule())
                    .frame(minHeight: Metrics.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 6)
        .padding(.trailing, Metrics.screenPadding)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 52)
        .background(theme.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(theme.stroke)
                .frame(height: 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

extension View {
    /// Shows a `KeyboardBar` pinned above the keyboard while `isActive` (i.e. while one of the screen's
    /// fields has focus). Scrolling content ends above the bar.
    func keyboardBar(
        isActive: Bool,
        leading: [KeyboardBar.Action] = [],
        onDone: @escaping () -> Void
    ) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if isActive {
                KeyboardBar(leading: leading, onDone: onDone)
            }
        }
    }
}
