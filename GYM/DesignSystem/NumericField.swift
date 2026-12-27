import SwiftUI

/// Numeric text field used for weight (decimal) and reps (integer).
///
/// Behaviour tuned for the gym:
/// - when it gets focus the field empties and shows the old value as a placeholder, so typing replaces the value
///   without deleting digits first; leaving it empty keeps the old value;
/// - the value is committed when editing ends (focus lost, "Готово", the view disappears) or the app leaves
///   the foreground — never per keystroke.
///
/// Focus is owned by the parent so it can move between fields and dismiss the keyboard:
///
///     enum Field: Hashable { case weight, reps }
///     @FocusState private var focus: Field?
///     NumericField(kind: .weight, value: weight, focus: $focus, field: .weight) { newValue in ... }
struct NumericField<Field: Hashable>: View {
    enum Kind {
        /// Kilograms, decimal pad, 0...`Limits.maxWeight`.
        case weight
        /// Repetitions, number pad, 1...`Limits.maxReps`.
        case reps
        /// Any non-negative decimal up to `max` (body weight, height).
        case decimal(max: Double)
    }

    let kind: Kind
    /// Current value (reps are passed as `Double(reps)`).
    let value: Double
    var focus: FocusState<Field?>.Binding
    let field: Field
    var font: Font = .title3.weight(.bold)
    var alignment: TextAlignment = .center
    /// Shown instead of the value when `value` is `nil`-like (see `showsPlaceholderForZero`).
    var emptyPlaceholder: String = "0"
    /// When `true` a zero value is rendered as the placeholder (used for optional body metrics).
    var showsPlaceholderForZero = false
    /// Called once per edit with the new, already clamped value.
    let onCommit: (Double) -> Void

    @Environment(\.theme) private var theme
    @State private var text = ""
    @State private var isEditing = false
    /// The value before editing, kept when half a number had to be saved on the way to the background.
    @State private var valueBeforeEarlyCommit: Double?

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(theme.textTertiary))
            .keyboardType(keyboardType)
            .multilineTextAlignment(alignment)
            .font(font)
            .monospacedDigit()
            .foregroundStyle(theme.textPrimary)
            .tint(theme.tint)
            .focused(focus, equals: field)
            .onAppear { syncFromValue() }
            .onChange(of: value) { _, _ in
                if !isEditing { syncFromValue() }
            }
            .onChange(of: focus.wrappedValue) { _, newFocus in
                if newFocus == field {
                    beginEditing()
                } else if isEditing {
                    endEditing()
                }
            }
            .onChange(of: text) { _, newText in
                guard isEditing else { return }
                let filtered = sanitize(newText)
                if filtered != newText { text = filtered }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                // iOS may kill the app in the background: what was typed must be saved by then.
                guard isEditing else { return }
                let before = value
                if commit() != nil, valueBeforeEarlyCommit == nil { valueBeforeEarlyCommit = before }
            }
            .onDisappear {
                if isEditing { endEditing() }
            }
    }

    private var keyboardType: UIKeyboardType {
        switch kind {
        case .reps: return .numberPad
        case .weight, .decimal: return .decimalPad
        }
    }

    private var isZeroPlaceholder: Bool { showsPlaceholderForZero && value == 0 }

    private var placeholder: String {
        isZeroPlaceholder ? emptyPlaceholder : formatted(value)
    }

    private func formatted(_ value: Double) -> String {
        switch kind {
        case .reps: return String(Int(value.rounded()))
        case .weight, .decimal: return Fmt.weight(value)
        }
    }

    private func syncFromValue() {
        text = isZeroPlaceholder ? "" : formatted(value)
    }

    private func beginEditing() {
        isEditing = true
        valueBeforeEarlyCommit = nil
        text = ""
    }

    private func endEditing() {
        isEditing = false
        if let clamped = commit() {
            text = (showsPlaceholderForZero && clamped == 0) ? "" : formatted(clamped)
        } else if let before = valueBeforeEarlyCommit, before != value {
            // The digits saved in the background were deleted afterwards: an empty field keeps the old value.
            onCommit(before)
            text = (showsPlaceholderForZero && before == 0) ? "" : formatted(before)
        } else {
            syncFromValue()
        }
    }

    /// Hands the typed value over. `nil` when nothing valid was typed.
    @discardableResult
    private func commit() -> Double? {
        guard let parsed = parse(text) else { return nil }
        let clamped = clamp(parsed)
        if clamped != value { onCommit(clamped) }
        return clamped
    }

    private func parse(_ text: String) -> Double? {
        switch kind {
        case .reps: return Fmt.parseInt(text).map(Double.init)
        case .weight, .decimal: return Fmt.parseDecimal(text)
        }
    }

    private func clamp(_ value: Double) -> Double {
        switch kind {
        case .reps: return Double(Limits.clampReps(Int(value.rounded())))
        case .weight: return Limits.clampWeight(value)
        case .decimal(let max): return min(Swift.max((value * 10).rounded() / 10, 0), max)
        }
    }

    /// Keeps digits and at most one decimal separator; limits the length.
    private func sanitize(_ input: String) -> String {
        var result = ""
        var hasSeparator = false
        var fractionDigits = 0
        let allowsFraction: Bool
        let maxIntegerDigits: Int
        switch kind {
        case .reps:
            allowsFraction = false
            maxIntegerDigits = 3
        case .weight, .decimal:
            allowsFraction = true
            maxIntegerDigits = 3
        }
        var integerDigits = 0
        for character in input {
            if character.isASCII, character.isNumber {
                if hasSeparator {
                    guard fractionDigits < 2 else { continue }
                    fractionDigits += 1
                } else {
                    guard integerDigits < maxIntegerDigits else { continue }
                    integerDigits += 1
                }
                result.append(character)
            } else if allowsFraction, !hasSeparator, character == "," || character == "." {
                hasSeparator = true
                result.append(result.isEmpty ? "0," : ",")
            }
        }
        return result
    }
}
