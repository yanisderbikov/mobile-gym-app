import ActivityKit
import SwiftUI
import WidgetKit

@main
struct GymWidgets: WidgetBundle {
    var body: some Widget {
        HomeWidget()
        WorkoutWidget()
    }
}

private struct Entry: TimelineEntry {
    let date = Date()
    let state: WorkoutActivity.ContentState?
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(state: .init(name: "Жим лёжа", weight: 60, reps: 10, done: 3, total: 12))
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [current], policy: .never))
    }

    private var current: Entry {
        Entry(state: Activity<WorkoutActivity>.activities.first?.content.state)
    }
}

private struct HomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymHome", provider: Provider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("GYM", systemImage: "dumbbell.fill").foregroundStyle(.cyan)
                    Spacer()
                    Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                }.font(.caption.bold())
                Spacer()
                if let state = entry.state {
                    Text(state.name).font(.headline).lineLimit(2)
                    if let weight = state.weight, let reps = state.reps {
                        Text("\(weight.formatted()) кг × \(reps)").font(.subheadline.bold()).monospacedDigit()
                    }
                    ProgressView(value: Double(state.done), total: Double(max(1, state.total))).tint(.green)
                } else {
                    Text("Выбрать тренировку").font(.headline)
                }
            }
            .minimumScaleFactor(0.75)
            .widgetURL(URL(string: "gym-workout://session"))
            .containerBackground(for: .widget) { Color.black }
            .foregroundStyle(.white)
        }
        .configurationDisplayName("Тренировка")
        .description("Открой GYM или вернись к подходу.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
