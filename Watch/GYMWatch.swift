import SwiftUI
import WatchKit

@main
struct GYMWatch: App {
    @State private var store = WatchStore()
    @StateObject private var pulse = Pulse()
    @Environment(\.scenePhase) private var phase

    private var rest: Int {
        store.state.active?.restSeconds ?? store.state.plans.first { $0.id == store.state.active?.workoutID }?.restSeconds ?? 120
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let session = store.state.active {
                    WorkoutScreen(store: store, session: session, rest: rest)
                        .environmentObject(pulse)
                        .id(session.id)
                } else {
                    NavigationStack {
                        List {
                            ForEach(store.state.plans) { plan in
                                NavigationLink {
                                    List {
                                        // In the list, not in the bar: there the back button covers a long name.
                                        Text(plan.name).font(.headline).listRowBackground(Color.clear)
                                        ForEach(Array(plan.exercises.enumerated()), id: \.offset) { _, id in
                                            VStack(alignment: .leading) {
                                                Text(store.state.names[id] ?? id).font(.headline)
                                                Text(Fmt.planSummary(store.state.targets[id] ?? [], store.state.style(id)))
                                                    .font(.caption2).foregroundStyle(.secondary)
                                            }
                                        }
                                        Picker("Отдых", selection: Binding(
                                            get: { store.state.plans.first { $0.id == plan.id }?.restSeconds ?? 120 },
                                            set: { store.perform(.restDuration(plan.id, $0)) }
                                        )) {
                                            Text("Выкл.").tag(0)
                                            ForEach(Array(stride(from: 15, through: 600, by: 15)), id: \.self) { seconds in
                                                Text(String(format: "%d:%02d", seconds / 60, seconds % 60)).tag(seconds)
                                            }
                                        }.pickerStyle(.navigationLink)
                                    }
                                    .safeAreaInset(edge: .bottom) {
                                        Button("Старт") { store.perform(.start(store.state.start(plan))) }
                                            .buttonStyle(.borderedProminent).tint(.green).foregroundStyle(.black)
                                            .frame(maxWidth: .infinity).padding(.top, 4)
                                            .background(Color.black.ignoresSafeArea())
                                    }
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(plan.name).bold()
                                        Text("Упражнений: \(plan.exercises.count)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            if store.state.plans.isEmpty { Text("Открой GYM на iPhone и добавь тренировку с упражнениями.") }
                            Button("Обновить") { store.refresh() }
                        }.navigationTitle("Тренировки")
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "ru_RU"))
            .task(id: store.state.active?.id) {
                pulse.stop()
                pulse.onSample = store.sendPulse
                if store.state.active != nil { await pulse.start() }
            }
            .task(id: store.state.active?.restEnd(seconds: rest)) {
                await pulse.schedule(store.state.active?.restEnd(seconds: rest))
            }
            .onChange(of: phase) { _, phase in
                guard phase == .active else { return store.commitDraft() }
                store.refresh()
                if store.state.active != nil, !pulse.isTakenOver { Task { await pulse.start() } }
            }
        }
    }
}

private struct WorkoutScreen: View {
    let store: WatchStore
    let session: WorkoutSession
    let rest: Int
    @EnvironmentObject var pulse: Pulse
    @State private var reviewing: UUID?
    @State private var showFinish = false
    @State private var editingWeight = true
    @FocusState private var focused: Bool

    private var sets: [SessionSet] { session.exercises.flatMap(\.sets) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let pulseText = pulse.reading(at: context.date)
            if let end = session.restEnd(seconds: rest), end > context.date,
               let next = session.currentSet, let exercise = session.currentExercise {
                RestView(end: end, now: context.date, duration: rest, pulse: pulseText, next: Fmt.setLine(next.spec, store.state.style(of: exercise))) {
                    store.perform(.skipRest(session.lastCompletionDate ?? context.date))
                }
            } else if let set = sets.first(where: { $0.id == reviewing }) ?? session.currentSet ?? sets.last,
                      let exercise = session.exercises.first(where: { $0.sets.contains(set) }),
                      let offset = exercise.sets.firstIndex(of: set), let index = sets.firstIndex(of: set) {
                panel(exercise, set, offset, index, pulseText)
            } else {
                Button("Закончить") { showFinish = true }
            }
        }
        .onChange(of: session.currentSet?.id) { _, _ in reviewing = nil }
        .confirmationDialog("Закончить тренировку?", isPresented: $showFinish, titleVisibility: .visible) {
            Button(session.doneSets == 0 ? "Завершить без сохранения" : "Сохранить") { store.perform(.finish(Date())) }
            if session.isAllDone, let last = session.lastCompletedPosition {
                Button("Вернуть последний подход") {
                    store.perform(.mark(session.exercises[last.exerciseIndex].sets[last.setIndex].id, done: false, date: Date()))
                }
            }
            Button("Продолжить", role: .cancel) {}
        }
    }

    private func panel(_ exercise: SessionExercise, _ set: SessionSet, _ offset: Int, _ index: Int, _ bpm: String) -> some View {
        let history = store.state.previous[exercise.exerciseID] ?? []
        let previous = history.indices.contains(offset) ? history[offset] : nil
        let style = store.state.style(of: exercise)
        let isComplex = style.options.isComplex
        var past = style
        past.options = store.state.previousOptions?[exercise.exerciseID] ?? ExerciseOptions()
        let weight = editingWeight
        let value = Binding<Double>(
            get: { weight ? set.weight : Double(set.reps) },
            set: { number in
                store.dial(set.id, weight: weight ? number : nil, reps: weight ? nil : Int(number.rounded()))
            })
        return GeometryReader { box in
            let height = box.size.height
            VStack(spacing: 1) {
                HStack(spacing: 3) {
                    Button { showFinish = true } label: {
                        Image(systemName: "flag.fill")
                        if !isComplex { Text("\(offset + 1)/\(exercise.sets.count)") }
                    }.buttonStyle(.plain).foregroundStyle(.cyan).accessibilityLabel("Завершить тренировку")
                    Spacer()
                    // A tap measures again after another workout app has ended our measurement.
                    Button("♥ \(bpm)") { Task { await pulse.start() } }
                        .buttonStyle(.plain).foregroundStyle(.red).accessibilityLabel("Пульс \(bpm)")
                }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 8)
                Text(store.state.names[exercise.exerciseID] ?? exercise.exerciseID)
                    .font(.system(size: 16, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.65)
                    .multilineTextAlignment(.center).frame(height: height * 0.19)
                HStack(spacing: 4) {
                    if isComplex {
                        Text("Комплекс").font(.system(size: 26, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
                    } else {
                        metric(Fmt.weight(set.weight), style.bodyweight ? "доп. кг" : "кг", true)
                        metric(
                            set.toFailure && set.reps == 0 ? "отказ" : String(set.reps),
                            style.options.perSide ? style.side : set.toFailure && set.reps > 0 ? "до отказа" : style.timed ? "сек" : "повт.",
                            false
                        )
                    }
                }.frame(height: height * 0.31)
                Text(isComplex ? "Без весов и подходов" : previous.map { "Было: " + Fmt.setLine($0, past) } ?? "Нет прошлого результата")
                    .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    arrow(index - 1, "chevron.left")
                    Button {
                        if session.isAllDone, reviewing == nil { showFinish = true; return }
                        reviewing = nil
                        store.perform(.mark(set.id, done: !set.isDone, date: Date()))
                        WKInterfaceDevice.current().play(.click)
                    } label: {
                        Image(systemName: "checkmark").font(.title2.bold()).foregroundStyle(.black)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(set.isDone ? Color.green : Color.cyan, in: Capsule())
                    }.buttonStyle(.plain)
                    .accessibilityLabel(session.isAllDone && reviewing == nil ? "Сохранить тренировку" : set.isDone ? "Отменить отметку" : "Отметить подход")
                    arrow(index + 1, "chevron.right")
                }.frame(height: height * 0.26)
            }
            .frame(width: box.size.width, height: height)
            .focusable().focused($focused)
            .digitalCrownRotation(value, from: weight || set.toFailure || isComplex ? 0 : 1, through: weight ? Limits.maxWeight : Double(Limits.maxReps), by: weight ? 0.5 : 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            .onAppear { focused = true }
        }
    }

    private func arrow(_ index: Int, _ icon: String) -> some View {
        Button {
            guard sets.indices.contains(index) else { return }
            let target = sets[index]
            // Back on the last set of a finished workout: the check mark offers to save again.
            let isEnd = session.isAllDone && index == sets.count - 1
            reviewing = target.isDone && !isEnd ? target.id : nil
            if !target.isDone { store.perform(.select(target.id)) }
        } label: {
            Image(systemName: icon).font(.headline).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.12), in: Circle())
        }.buttonStyle(.plain).disabled(!sets.indices.contains(index))
    }

    private func metric(_ number: String, _ unit: String, _ weight: Bool) -> some View {
        Button {
            editingWeight = weight
            focused = true
        } label: {
            VStack(spacing: -2) {
                Text(number).font(.system(size: 35, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
                Text(unit).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(editingWeight == weight ? Color.cyan.opacity(0.17) : .white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }
}

private struct RestView: View {
    let end: Date
    let now: Date
    let duration: Int
    let pulse: String
    let next: String
    let skip: () -> Void

    var body: some View {
        let seconds = Int(ceil(end.timeIntervalSince(now)))
        GeometryReader { box in
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(.cyan.opacity(0.18), lineWidth: 5)
                        Circle().trim(from: 0, to: min(1, Double(seconds) / Double(duration)))
                            .stroke(.cyan, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text(String(format: "%d:%02d", seconds / 60, seconds % 60)).font(.headline.monospacedDigit())
                    }.padding(4)
                    VStack(spacing: 0) {
                        Image(systemName: "heart.fill").foregroundStyle(.red)
                        Text(pulse).font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("уд/мин").font(.caption2).foregroundStyle(.secondary)
                    }.frame(width: box.size.width * 0.41)
                }.frame(height: box.size.height * 0.55)
                Text("Далее: \(next)").font(.footnote).foregroundStyle(.secondary)
                Button("Пропустить", action: skip).controlSize(.small)
            }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
