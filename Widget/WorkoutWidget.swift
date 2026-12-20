import SwiftUI
import WidgetKit
import ActivityKit

struct WorkoutWidget: Widget {
    let url = URL(string: "gym-workout://session")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivity.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("GYM", systemImage: "dumbbell.fill").foregroundStyle(.cyan)
                    Spacer()
                    Text(context.attributes.started, style: .timer).multilineTextAlignment(.trailing)
                    Text("·  \(context.state.done)/\(context.state.total)")
                }
                .font(.subheadline.bold().monospacedDigit())
                Text(context.state.name).font(.headline).lineLimit(2)
                HStack {
                    values(context.state)
                    if let end = context.state.restEnd, end > Date() {
                        Spacer()
                        Image(systemName: "timer")
                        Text(timerInterval: Date()...end, countsDown: true).monospacedDigit().frame(width: 60)
                    }
                }
                ProgressView(value: Double(context.state.done), total: Double(max(1, context.state.total))).tint(.green)
            }
            .padding().foregroundStyle(.white).activityBackgroundTint(.black).widgetURL(url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text("GYM").foregroundStyle(.cyan) }
                DynamicIslandExpandedRegion(.trailing) { Text("\(context.state.done)/\(context.state.total)") }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.name).lineLimit(1)
                    values(context.state)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(.cyan)
            } compactTrailing: {
                Text("\(context.state.done)/\(context.state.total)")
            } minimal: {
                Image(systemName: "dumbbell.fill")
            }.widgetURL(url)
        }
    }

    @ViewBuilder func values(_ state: WorkoutActivity.ContentState) -> some View {
        if let weight = state.weight, let reps = state.reps {
            Text("\(weight.formatted()) кг × \(reps)").font(.title2.bold().monospacedDigit())
        }
    }
}
