import SwiftUI
import WidgetKit
import GoofyCore

@main struct GoofyWidgetBundle: WidgetBundle {
    var body: some Widget {
        GoofyProgressWidget()
        GoofyBodyWaterWidget()
        if #available(iOS 16.2, *) { GoofyWorkoutActivityWidget() }
    }
}

struct GoofyWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: GoofyWidgetSnapshot
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: snapshot.timeZoneIdentifier) ?? .current
        return calendar
    }
    var isCurrentDay: Bool { GoofyStore.dayKey(date, calendar: calendar) == snapshot.day }
    var hasData: Bool { !snapshot.isPlaceholder }
    var yearProgress: Double { GoofyStore.yearProgress(now: date, calendar: calendar) }
    func label(_ template: String, date: Date? = nil) -> String {
        let formatter = DateFormatter(); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date ?? self.date)
    }
}
struct GoofySnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> GoofyWidgetEntry { GoofyWidgetEntry(date: Date(), snapshot: .placeholder) }
    func getSnapshot(in context: Context, completion: @escaping (GoofyWidgetEntry) -> Void) {
        completion(GoofyWidgetEntry(date: Date(), snapshot: GoofyWidgetSnapshot.read() ?? .placeholder))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GoofyWidgetEntry>) -> Void) {
        let snapshot = GoofyWidgetSnapshot.read() ?? .placeholder
        let now = Date()
        let minute = Calendar(identifier: .gregorian).dateInterval(of: .minute, for: now)?.start ?? now
        let entries = (0...60).map { index in GoofyWidgetEntry(date: index == 0 ? now : minute.addingTimeInterval(Double(index) * 60), snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(minute.addingTimeInterval(3_600))))
    }
}
enum WidgetPalette {
    static let ink = Color(red: 0.10, green: 0.12, blue: 0.14)
    static let muted = Color(red: 0.41, green: 0.44, blue: 0.46)
    static let line = Color(red: 0.84, green: 0.86, blue: 0.87)
    static let surface = Color(red: 0.96, green: 0.97, blue: 0.97)
    static let year = Color(red: 0.37, green: 0.48, blue: 0.63)
    static let personal = Color(red: 0.51, green: 0.36, blue: 0.65)
    static let fitness = Color(red: 0.28, green: 0.54, blue: 0.40)
    static let water = Color(red: 0.36, green: 0.64, blue: 0.88)
}
extension View {
    @ViewBuilder func goofyWidgetBackground() -> some View {
        if #available(iOS 17.0, *) { containerBackground(.white, for: .widget) }
        else { background(Color.white) }
    }
}
struct WidgetEmptyState: View {
    let title: String
    let symbol: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.title2).foregroundStyle(WidgetPalette.muted)
            Text(title).font(.headline)
            Text("Open Goofy to show your local progress.").font(.caption).foregroundStyle(WidgetPalette.muted)
            Spacer(minLength: 0)
            Label("Open Goofy", systemImage: "arrow.up.right").font(.caption.weight(.semibold))
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
