import SwiftUI

/// One input box of the sets editor: a set plus the value edited in it. Shared `FocusState` value of the screen.
struct ExerciseSetField: Hashable {
    enum Kind: Hashable {
        case weight
        case reps
    }

    let setID: UUID
    let kind: Kind
}

/// A set as the editor shows it, wherever it lives (remembered plan or the running workout).
struct ExerciseSetRowModel: Identifiable, Hashable {
    enum Status: Hashable {
        /// A set of the remembered plan.
        case planned
        /// Completed in the running workout.
        case done
        /// The set the running workout is on right now.
        case current
        /// Not done yet.
        case upcoming
    }

    let id: UUID
    let spec: SetSpec
    let status: Status
}

/// Card with every set of an exercise: number, weight box, "×", reps box and a remove button,
/// plus "Добавить подход" under the rows.
struct ExerciseSetsEditor: View {
    let rows: [ExerciseSetRowModel]
    let style: ExerciseStyle
    var focus: FocusState<ExerciseSetField?>.Binding
    let onWeight: (UUID, Double) -> Void
    let onReps: (UUID, Int) -> Void
    let onAdd: () -> Void
    let onRemove: (ExerciseSetRowModel) -> Void

    @Environment(\.theme) private var theme

    private let markerSize: CGFloat = 30
    /// Fits "999" in the field font up to the largest supported text size.
    private let repsWidth: CGFloat = 72
    private let spacing: CGFloat = 8
    private let boxHeight: CGFloat = 48

    private var canRemove: Bool { rows.count > 1 }
    private var canAdd: Bool { rows.count < Limits.maxSetsPerExercise }

    var body: some View {
        VStack(spacing: 10) {
            columnHeaders
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                setRow(number: index + 1, row: row)
                    .id(row.id)
                    .transition(.opacity)
            }
            Button(action: onAdd) {
                Label("Добавить подход", systemImage: "plus")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(!canAdd)
            .padding(.top, 4)
            if !canAdd {
                Text("Максимум — \(Fmt.sets(Limits.maxSetsPerExercise))")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .gymCard(padding: 12)
    }

    // MARK: Column headers

    /// Mirrors the geometry of a set row so the captions sit exactly above their columns.
    private var columnHeaders: some View {
        HStack(spacing: spacing) {
            Spacer(minLength: 0)
                .frame(width: markerSize)
            Text(style.bodyweight ? "Доп. вес, кг" : "Вес")
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
            timesSign
                .hidden()
            Text(style.timed ? "Секунды" : "Повторы")
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: repsWidth)
            Spacer(minLength: 0)
                .frame(width: Metrics.minTap)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(theme.textSecondary)
        .accessibilityHidden(true)
    }

    private var timesSign: some View {
        Text("×")
            .font(.headline)
            .foregroundStyle(theme.textSecondary)
            .accessibilityHidden(true)
    }

    // MARK: Row

    private func setRow(number: Int, row: ExerciseSetRowModel) -> some View {
        let weightField = ExerciseSetField(setID: row.id, kind: .weight)
        let repsField = ExerciseSetField(setID: row.id, kind: .reps)
        let isRowFocused = focus.wrappedValue?.setID == row.id
        // Completed sets step back a little but stay editable.
        let boxOpacity: Double = (row.status == .done && !isRowFocused) ? 0.6 : 1
        let isCurrent = row.status == .current

        return HStack(spacing: spacing) {
            marker(number: number, status: row.status)

            inputBox(field: weightField, highlighted: isCurrent) {
                HStack(spacing: 4) {
                    NumericField(
                        kind: .weight,
                        value: row.spec.weight,
                        focus: focus,
                        field: weightField,
                        alignment: .trailing
                    ) { newValue in
                        onWeight(row.id, newValue)
                    }
                    .accessibilityLabel(style.bodyweight ? "Дополнительный вес, подход \(number)" : "Вес, подход \(number)")
                    Text("кг")
                        .font(.subheadline)
                        .foregroundStyle(theme.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            .opacity(boxOpacity)

            timesSign

            inputBox(field: repsField, highlighted: isCurrent) {
                // "отказ" takes the place of the number until one is typed.
                let isOpen = row.spec.toFailure && row.spec.reps == 0
                let showsWord = isOpen && focus.wrappedValue != repsField
                ZStack {
                    VStack(spacing: -2) {
                        NumericField(
                            kind: .reps,
                            value: Double(row.spec.reps),
                            focus: focus,
                            field: repsField,
                            emptyPlaceholder: "–",
                            showsPlaceholderForZero: true
                        ) { newValue in
                            onReps(row.id, Int(newValue.rounded()))
                        }
                        if row.spec.toFailure && !isOpen {
                            Text("отказ")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .opacity(showsWord ? 0 : 1)
                    if showsWord {
                        Text("отказ")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(theme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .allowsHitTesting(false)
                            // The hidden field is not reachable for VoiceOver: the word stands for it.
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { focus.wrappedValue = repsField }
                    }
                }
                .accessibilityLabel("\(style.timed ? "Секунды" : "Повторы"), подход \(number)\(row.spec.toFailure ? ", до отказа" : "")")
            }
            .frame(width: repsWidth)
            .opacity(boxOpacity)

            removeButton(row: row, number: number)
        }
    }

    private func marker(number: Int, status: ExerciseSetRowModel.Status) -> some View {
        ZStack {
            switch status {
            case .done:
                Circle().fill(theme.accentSoft)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.positive)
            case .current:
                Circle().fill(theme.accent)
                markerNumber(number, color: theme.onAccent)
            case .planned, .upcoming:
                Circle().fill(theme.surfaceRaised)
                markerNumber(number, color: theme.textSecondary)
            }
        }
        .frame(width: markerSize, height: markerSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(markerLabel(number: number, status: status))
    }

    private func markerNumber(_ number: Int, color: Color) -> some View {
        Text("\(number)")
            .font(.footnote.weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(color)
            .padding(.horizontal, 3)
    }

    private func markerLabel(number: Int, status: ExerciseSetRowModel.Status) -> String {
        switch status {
        case .done: return "Подход \(number), выполнен"
        case .current: return "Подход \(number), текущий"
        case .planned, .upcoming: return "Подход \(number)"
        }
    }

    /// Boxed input. The whole box is the tap target, not just the digits.
    private func inputBox<Content: View>(
        field: ExerciseSetField,
        highlighted: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isFocused = focus.wrappedValue == field
        return content()
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: boxHeight)
            .background(theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.controlRadius, style: .continuous)
                    .strokeBorder(
                        isFocused ? theme.tint : (highlighted ? theme.strokeStrong : theme.stroke),
                        // Only the focused box is bold, so it is clear where the digits go.
                        lineWidth: isFocused ? 2 : 1
                    )
            )
            .contentShape(Rectangle())
            .onTapGesture {
                focus.wrappedValue = field
            }
    }

    private func removeButton(row: ExerciseSetRowModel, number: Int) -> some View {
        Button {
            onRemove(row)
        } label: {
            Image(systemName: "minus.circle")
                .font(.system(size: 21, weight: .regular))
                .foregroundStyle(theme.textSecondary)
                .frame(width: Metrics.minTap, height: Metrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canRemove)
        // The slot stays in place so the columns never jump; the last set simply cannot be removed.
        .opacity(canRemove ? 1 : 0)
        .accessibilityHidden(!canRemove)
        .accessibilityLabel("Удалить подход")
        .accessibilityHint("Подход \(number)")
    }
}
