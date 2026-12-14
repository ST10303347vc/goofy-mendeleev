import SwiftUI
import WidgetKit
import GoofyCore

struct GoofyProgressWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GoofyProgress", provider: GoofySnapshotProvider()) { entry in
            ProgressWidgetContainer(entry: entry).widgetURL(GoofyWidgetLink.progress)
        }.configurationDisplayName("Your progress")
            .description("Time, year and personal progress from Goofy on this iPhone.")
            .supportedFamilies([.systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
private struct ProgressWidgetContainer: View {
    let entry: GoofyWidgetEntry
    var body: some View {
        if #available(iOS 17.0, *) {
            GoofyProgressWidgetView(entry: entry)
                .containerBackground(for: .widget) { ProgressDayBackground(entry: entry) }
        } else {
            GoofyProgressWidgetView(entry: entry).background { ProgressDayBackground(entry: entry) }
        }
    }
}
/// Calendar-based day duration includes the pinned zone's 23- and 25-hour DST days.
private struct ProgressDayBackground: View {
    let entry: GoofyWidgetEntry
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Color.white
                let fraction = GoofyStore.dayProgress(now: entry.date, calendar: entry.calendar)
                Rectangle().fill(Color(red: 233 / 255, green: 233 / 255, blue: 233 / 255))
                    .frame(width: geometry.size.width * fraction)
                    .overlay(alignment: .trailing) {
                        if fraction > 0 { Rectangle().fill(Color(red: 191 / 255, green: 191 / 255, blue: 191 / 255)).frame(width: 1) }
                    }
            }
        }.accessibilityHidden(true)
    }
}
struct GoofyProgressWidgetView: View {
    let entry: GoofyWidgetEntry
    var previewFamily: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var family
    private var large: Bool { (previewFamily ?? family) == .systemLarge }
    private var currentFitness: Double? {
        entry.snapshot.day.prefix(4) == entry.label("y").prefix(4) ? entry.snapshot.fitnessProgress : nil
    }
    var body: some View {
        Group {
            if entry.hasData {
                if large {
                    VStack(alignment: .leading, spacing: large ? 22 : 0) {
                        HStack(alignment: .top, spacing: large ? 18 : 14) {
                            dateSquare.frame(width: large ? 126 : 120, height: large ? 126 : 120)
                            VStack(spacing: large ? 15 : 11) {
                                progressRow("Year progress", value: entry.yearProgress, color: WidgetPalette.year)
                                progressRow("Your progress", value: entry.snapshot.personalProgress, color: WidgetPalette.personal)
                                if let fitness = currentFitness { progressRow("Fitness", value: fitness, color: WidgetPalette.fitness) }
                            }.frame(maxWidth: .infinity).frame(height: large ? 126 : 120)
                        }
                        if large {
                            Rectangle().fill(WidgetPalette.ink.opacity(0.18)).frame(height: 1)
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("\(entry.snapshot.points.formatted()) points").font(.title3.monospaced())
                                    Text("Goal · 1,000 points").font(.caption).foregroundStyle(WidgetPalette.muted)
                                }
                                Spacer(minLength: 8)
                                if let count = entry.snapshot.completedWorkouts, currentFitness != nil {
                                    VStack(alignment: .trailing, spacing: 6) {
                                        Text("\(count) workouts").font(.title3.monospaced())
                                        Text("Year goal · 189").font(.caption).foregroundStyle(WidgetPalette.muted)
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                            Text(entry.snapshot.isStale(at: entry.date) ? "Open Goofy to refresh saved values" : "On this iPhone · updated \(entry.label("Hm", date: entry.snapshot.recordedAt))")
                                .font(.caption2).foregroundStyle(WidgetPalette.muted)
                        }
                    }
                } else { mediumContent }
            } else { WidgetEmptyState(title: "Your progress", symbol: "chart.bar.xaxis") }
        }.padding(large ? 18 : 13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: large ? .topLeading : .leading)
            .background { if previewFamily != nil { ProgressDayBackground(entry: entry) } }
            .foregroundStyle(WidgetPalette.ink).privacySensitive()
    }
    private var mediumContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(entry.label("EEEE").uppercased(with: .current)) \(squareDate.uppercased(with: .current))")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .overlay(Rectangle().stroke(WidgetPalette.ink.opacity(0.85), lineWidth: 1))
                Spacer(minLength: 0)
            }
            VStack(spacing: 0) {
                progressRow("Year progress", value: entry.yearProgress, color: WidgetPalette.year)
                    .frame(maxHeight: .infinity)
                progressRow("Your progress", value: entry.snapshot.personalProgress, color: WidgetPalette.personal)
                    .frame(maxHeight: .infinity)
                if let fitness = currentFitness {
                    progressRow("Fitness", value: fitness, color: WidgetPalette.fitness)
                        .frame(maxHeight: .infinity)
                }
            }.frame(maxHeight: .infinity)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private var squareDate: String {
        let formatter = DateFormatter()
        formatter.locale = .current; formatter.calendar = entry.calendar; formatter.timeZone = entry.calendar.timeZone
        formatter.dateFormat = "dd MMM"
        return formatter.string(from: entry.date)
    }
    private var dateSquare: some View {
        VStack(alignment: .leading, spacing: large ? 8 : 6) {
            Text(entry.label("EEEE").uppercased(with: .current))
                .font(.system(size: large ? 13 : 11, weight: .semibold, design: .monospaced))
                .lineLimit(1).minimumScaleFactor(0.65)
            Text(squareDate.uppercased(with: .current))
                .font(.system(size: large ? 13 : 11, weight: .regular, design: .monospaced))
                .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Text(entry.label("Hm"))
                .font(.system(size: large ? 30 : 24, weight: .regular, design: .monospaced))
                .tracking(-1).lineLimit(1).minimumScaleFactor(0.75)
        }.padding(large ? 12 : 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(Rectangle().stroke(WidgetPalette.ink.opacity(0.85), lineWidth: 1))
            .accessibilityElement(children: .combine)
    }
    private func progressRow(_ title: String, value: Double, color: Color) -> some View {
        VStack(spacing: large ? 6 : 4) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: large ? 13 : 12)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text("\(Int(min(100, max(0, value))))%").font(.system(size: large ? 13 : 12, design: .monospaced))
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(color.opacity(0.15))
                    Rectangle().fill(color).frame(width: geometry.size.width * min(1, max(0, value / 100)))
                }
            }.frame(height: large ? 6 : 4)
        }.accessibilityElement(children: .combine)
    }
}
