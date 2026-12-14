import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.2, *)
struct GoofyWorkoutActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutActivityLockView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(.white).activitySystemActionForegroundColor(WidgetPalette.ink)
                .widgetURL(GoofyWidgetLink.workoutResume)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(WorkoutActivityPresentation.title(context.state, stale: context.isStale), systemImage: context.state.phase == "rest" ? "timer" : "figure.strengthtraining.traditional")
                        .font(.headline).foregroundStyle(WorkoutActivityPresentation.color(context.state, stale: context.isStale))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutActivityTimer(state: context.state, stale: context.isStale).font(.title2.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WorkoutIslandExpandedView(state: context.state, isStale: context.isStale)
                }
            } compactLeading: {
                Image(systemName: WorkoutActivityPresentation.paused(context.state, stale: context.isStale) ? "pause.fill" : context.state.phase == "rest" ? "timer" : "figure.strengthtraining.traditional")
                    .foregroundStyle(WorkoutActivityPresentation.color(context.state, stale: context.isStale))
            } compactTrailing: {
                WorkoutActivityTimer(state: context.state, stale: context.isStale).font(.caption.monospacedDigit()).frame(maxWidth: 50)
            } minimal: {
                Image(systemName: WorkoutActivityPresentation.paused(context.state, stale: context.isStale) ? "pause.fill" : "timer")
                    .foregroundStyle(WorkoutActivityPresentation.color(context.state, stale: context.isStale))
            }.widgetURL(GoofyWidgetLink.workoutResume).keylineTint(WorkoutActivityPresentation.color(context.state, stale: context.isStale))
        }
    }
}
@available(iOS 16.2, *)
enum WorkoutActivityPresentation {
    static func ready(_ state: WorkoutActivityAttributes.ContentState, stale: Bool) -> Bool { state.phase == "ready" || (state.phase == "rest" && stale && !state.isPaused && state.continuesInBackground) }
    static func paused(_ state: WorkoutActivityAttributes.ContentState, stale: Bool) -> Bool { state.isPaused || stale || ready(state, stale: stale) }
    static func title(_ state: WorkoutActivityAttributes.ContentState, stale: Bool) -> String {
        if ready(state, stale: stale) { return "Ready" }
        if paused(state, stale: stale) { return "Paused" }
        return state.phase == "rest" ? "Rest" : "Work"
    }
    static func color(_ state: WorkoutActivityAttributes.ContentState, stale: Bool) -> Color {
        if ready(state, stale: stale) { return Color(red: 0.80, green: 0.51, blue: 0.32) }
        return state.phase == "rest" ? Color(red: 0.35, green: 0.66, blue: 0.90) : Color(red: 0.34, green: 0.70, blue: 0.51)
    }
}
@available(iOS 16.2, *)
struct WorkoutActivityTimer: View {
    let state: WorkoutActivityAttributes.ContentState
    let stale: Bool
    var body: some View {
        if WorkoutActivityPresentation.ready(state, stale: stale) { Text("00:00").monospacedDigit() }
        else if WorkoutActivityPresentation.paused(state, stale: stale) {
            Text(String(format: "%02d:%02d", state.remainingSeconds / 60, state.remainingSeconds % 60)).monospacedDigit()
        } else {
            Text(timerInterval: state.updatedAt...max(state.updatedAt, state.intervalEnd), countsDown: true, showsHours: false).monospacedDigit()
        }
    }
}
@available(iOS 16.2, *)
struct WorkoutActivityLockView: View {
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Goofy · workout").font(.caption).foregroundStyle(WidgetPalette.muted)
                    Text(WorkoutActivityPresentation.title(state, stale: isStale)).font(.title2.weight(.semibold))
                }
                Spacer()
                WorkoutActivityTimer(state: state, stale: isStale).font(.system(size: 34, weight: .regular, design: .monospaced)).frame(maxWidth: 130, alignment: .trailing)
            }
            if WorkoutActivityPresentation.paused(state, stale: isStale) {
                ProgressView(value: WorkoutActivityPresentation.ready(state, stale: isStale) ? 1 : max(0, 1 - Double(state.remainingSeconds) / Double(max(1, state.durationSeconds))))
                    .tint(WorkoutActivityPresentation.color(state, stale: isStale))
            } else {
                ProgressView(timerInterval: state.intervalEnd.addingTimeInterval(-Double(state.durationSeconds))...max(state.updatedAt, state.intervalEnd), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(WorkoutActivityPresentation.color(state, stale: isStale))
            }
            HStack {
                Text(state.phase == "rest" ? "Rest interval" : "Set \(state.currentSet) of \(state.targetSets)")
                Spacer(minLength: 4)
                Text(WorkoutActivityPresentation.paused(state, stale: isStale) ? "Open Goofy to resume ↗" : state.phase == "rest" ? "Open Goofy at zero" : "Pauses when locked")
            }.font(.caption).foregroundStyle(WidgetPalette.muted)
        }.padding(16).foregroundStyle(WidgetPalette.ink).privacySensitive()
    }
}
@available(iOS 16.2, *)
struct WorkoutIslandExpandedView: View {
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        HStack {
            Text(state.phase == "rest" ? "Rest interval" : "Set \(state.currentSet) of \(state.targetSets)")
            Spacer(minLength: 4)
            Label(WorkoutActivityPresentation.paused(state, stale: isStale) ? "Open Goofy" : "Workout", systemImage: "arrow.up.right")
        }.font(.caption).foregroundStyle(.white.opacity(0.8)).padding(.top, 5).padding(.horizontal, 12).privacySensitive()
    }
}
