import SwiftUI
import WidgetKit
import GoofyCore

struct GoofyProgressWidget: Widget {
    var body: some WidgetConfiguration {
        configuration.contentMarginsDisabled()
    }
    private var configuration: some WidgetConfiguration {
        StaticConfiguration(kind: "GoofyProgress", provider: GoofySnapshotProvider()) { entry in
            GoofyProgressWidgetView(entry: entry).widgetURL(GoofyWidgetLink.progress).goofyWidgetBackground()
        }.configurationDisplayName("Your progress")
            .description("Time, year and personal progress from Goofy on this iPhone.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
struct GoofyProgressWidgetView: View {
    let entry: GoofyWidgetEntry
    var previewFamily: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var family
    private var large: Bool { (previewFamily ?? family) == .systemLarge }
    var body: some View {
        Group {
            if entry.hasData {
                VStack(alignment: .leading, spacing: large ? 16 : 9) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.label("EEE")).font(large ? .headline : .caption.weight(.medium))
                            Text(entry.label("MMMd")).font(large ? .subheadline : .caption2).foregroundStyle(WidgetPalette.muted)
                        }
                        Spacer(minLength: 0)
                        Text(entry.label("Hm")).font(.system(size: large ? 68 : 42, weight: .regular, design: .monospaced))
                            .tracking(large ? -4 : -2).lineLimit(1).minimumScaleFactor(0.65)
                    }.padding(large ? 8 : 2)
                        .background(alignment: .leading) {
                            GeometryReader { geometry in
                                Rectangle().fill(WidgetPalette.line.opacity(0.24)).frame(width: geometry.size.width * GoofyStore.dayProgress(now: entry.date, calendar: entry.calendar) / 100)
                            }
                        }
                    if large { Rectangle().fill(WidgetPalette.line).frame(height: 1) }
                    VStack(spacing: large ? 19 : 7) {
                        progressRow("Year progress", value: entry.yearProgress, color: WidgetPalette.year)
                        progressRow("Your progress", value: entry.snapshot.personalProgress, color: WidgetPalette.personal)
                        if let fitness = entry.snapshot.fitnessProgress, entry.snapshot.day.prefix(4) == entry.label("y").prefix(4) {
                            progressRow("Fitness", value: fitness, color: WidgetPalette.fitness)
                        }
                    }
                    if large {
                        Spacer(minLength: 0)
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(entry.snapshot.points.formatted()) points").font(.subheadline.monospaced())
                                Text("Goal · 1,000 points").font(.caption).foregroundStyle(WidgetPalette.muted)
                            }
                            Spacer()
                            if let count = entry.snapshot.completedWorkouts, entry.snapshot.fitnessProgress != nil, entry.snapshot.day.prefix(4) == entry.label("y").prefix(4) {
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text("\(count) workouts").font(.subheadline.monospaced())
                                    Text("Year goal · 189").font(.caption).foregroundStyle(WidgetPalette.muted)
                                }
                            }
                        }
                        Text(entry.snapshot.isStale(at: entry.date) ? "Open Goofy to refresh saved values" : "On this iPhone · updated \(entry.label("Hm", date: entry.snapshot.recordedAt))")
                            .font(.caption2).foregroundStyle(WidgetPalette.muted)
                    }
                }
            } else { WidgetEmptyState(title: "Your progress", symbol: "chart.bar.xaxis") }
        }.padding(large ? 18 : 13).foregroundStyle(WidgetPalette.ink).privacySensitive()
    }
    private func progressRow(_ title: String, value: Double, color: Color) -> some View {
        VStack(spacing: large ? 7 : 3) {
            HStack {
                Text(title).font(large ? .subheadline : .caption2)
                Spacer(minLength: 4)
                Text("\(Int(min(100, max(0, value))))%").font(large ? .subheadline.monospaced() : .caption2.monospaced())
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(color.opacity(0.14))
                    Rectangle().fill(color).frame(width: geometry.size.width * min(1, max(0, value / 100)))
                }
            }.frame(height: large ? 7 : 4)
        }.accessibilityElement(children: .combine)
    }
}
