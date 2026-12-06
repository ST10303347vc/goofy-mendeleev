import SwiftUI
import WidgetKit
import GoofyCore

struct GoofyBodyWaterWidget: Widget {
    var body: some WidgetConfiguration {
        configuration.contentMarginsDisabled()
    }
    private var configuration: some WidgetConfiguration {
        StaticConfiguration(kind: "GoofyBodyWater", provider: GoofySnapshotProvider()) { entry in
            GoofyBodyWaterWidgetView(entry: entry).widgetURL(GoofyWidgetLink.body).goofyWidgetBackground()
        }.configurationDisplayName("Body & water")
            .description("Saved training estimates and water logged on this iPhone.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
struct GoofyBodyWaterWidgetView: View {
    let entry: GoofyWidgetEntry
    var previewFamily: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var family
    private var large: Bool { (previewFamily ?? family) == .systemLarge }
    private var water: Int { entry.isCurrentDay ? entry.snapshot.waterML : 0 }
    var body: some View {
        Group {
            if entry.hasData {
                VStack(alignment: .leading, spacing: large ? 12 : 5) {
                    HStack {
                        Link("Body", destination: GoofyWidgetLink.body).font(large ? .headline : .subheadline.weight(.semibold))
                        Spacer()
                        Text(entry.label("EEEMMMd")).font(.caption2).foregroundStyle(WidgetPalette.muted)
                    }
                    HStack(spacing: large ? 8 : 12) {
                        Link(destination: GoofyWidgetLink.body) {
                            HStack(spacing: large ? 2 : 4) {
                                WidgetBodyFigure(muscles: entry.snapshot.muscles, side: .front)
                                WidgetBodyFigure(muscles: entry.snapshot.muscles, side: .back)
                            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }.accessibilityLabel("Body, saved recovery estimates from training logs")
                        HStack(spacing: large ? 8 : 5) {
                            waterMeter.frame(width: 44)
                            VStack(alignment: .leading, spacing: large ? 10 : 5) {
                                Link(destination: GoofyWidgetLink.water) {
                                    VStack(alignment: .leading, spacing: large ? 10 : 5) {
                                        Text("Water ↗").font(large ? .subheadline : .caption)
                                        Text(String(format: "%.2f L", Double(water) / 1_000)).font(large ? .title3.monospaced() : .subheadline.monospaced()).lineLimit(1).minimumScaleFactor(0.7)
                                        if large { Text("Bottle \(min(3, water / 1_500 + 1)) of 3").font(.caption2).foregroundStyle(WidgetPalette.muted) }
                                    }
                                }.accessibilityLabel("Water details, \(water) milliliters logged today")
                                if !large { Spacer(minLength: 0); waterActions }
                            }.frame(maxHeight: .infinity)

                        }.frame(width: large ? 115 : 112)
                    }.frame(maxHeight: .infinity)
                    HStack(alignment: .bottom, spacing: 6) {
                        VStack(alignment: .leading, spacing: 6) {
                            if large {
                                HStack(spacing: 12) {
                                    legend("Early", color: .red.opacity(0.65))
                                    legend("Recovering", color: .orange.opacity(0.7))
                                    legend("Elapsed", color: WidgetPalette.fitness)
                                }
                            }
                            Text("Estimated from your training logs").font(large ? .caption2 : .system(size: 9)).foregroundStyle(WidgetPalette.muted)
                            if entry.snapshot.isStale(at: entry.date) {
                                Text("Open Goofy to refresh today").font(.caption2).foregroundStyle(WidgetPalette.muted)
                            }
                        }
                        Spacer(minLength: 0)
                        if large { waterActions }
                    }

                }
            } else { WidgetEmptyState(title: "Body & water", symbol: "figure.stand") }
        }.padding(large ? 16 : 12).foregroundStyle(WidgetPalette.ink).privacySensitive()
    }
    private var meterGraphic: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Rectangle().fill(WidgetPalette.water.opacity(0.09))
                Rectangle().fill(WidgetPalette.water.opacity(0.65)).frame(height: geometry.size.height * min(1, Double(water) / 4_500))
                ForEach(1...2, id: \.self) { line in
                    Rectangle().fill(WidgetPalette.line).frame(height: 1).offset(y: -geometry.size.height * Double(line) / 3)
                }
            }.overlay(Rectangle().stroke(WidgetPalette.water.opacity(0.45)))
        }.frame(width: large ? 24 : 18).frame(maxWidth: .infinity, minHeight: 44)
    }
    @ViewBuilder private var waterMeter: some View {
        if #available(iOS 17.0, *) {
            Button(intent: WaterActionIntent(action: .add)) {
                VStack(spacing: 3) {
                    meterGraphic
                    Text("+150 mL").font(.system(size: 9)).foregroundStyle(WidgetPalette.muted)
                }.frame(width: 44).contentShape(Rectangle())
            }
                .buttonStyle(.plain).disabled(water >= 4_500)
                .accessibilityLabel("Add 150 milliliters of water, \(water) milliliters logged today")
        } else {
            Link(destination: GoofyWidgetLink.water) {
                VStack(spacing: 3) {
                    meterGraphic
                    Text("Details ↗").font(.system(size: 9)).foregroundStyle(WidgetPalette.muted)
                }.frame(width: 44).contentShape(Rectangle())
            }
                .accessibilityLabel("Open water details to log water")
        }
    }
    @ViewBuilder private var waterActions: some View {
        if #available(iOS 17.0, *) {
            Button(intent: WaterActionIntent(action: .undo)) {
                Label("Undo", systemImage: "arrow.uturn.backward").font(.caption).frame(minWidth: 60, minHeight: 44).overlay(Rectangle().stroke(WidgetPalette.line))
            }.buttonStyle(.plain).disabled(water == 0).accessibilityLabel("Undo 150 milliliters of water")
        } else {
            Text("Tap water to log").font(.caption2).foregroundStyle(WidgetPalette.muted)
        }
    }
    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: 4) { Rectangle().fill(color).frame(width: 6, height: 6); Text(title).font(.system(size: 9)) }
    }
}
private struct WidgetBodyFigure: View {
    let muscles: [WidgetMuscleSnapshot]
    let side: AnatomyViewSide
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 160, size.height / 324)
            let affine = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: (size.width - 160 * scale) / 2, ty: (size.height - 324 * scale) / 2)
            func draw(_ segments: [AnatomySegment], fill: Color, mirrored: Bool = true) {
                let path = anatomyPath(segments).applying(affine)
                context.fill(path, with: .color(fill)); context.stroke(path, with: .color(WidgetPalette.muted.opacity(0.65)), lineWidth: max(0.3, 0.6 * scale))
                if mirrored {
                    let other = anatomyPath(BodyAnatomy.mirrored(segments)).applying(affine)
                    context.fill(other, with: .color(fill)); context.stroke(other, with: .color(WidgetPalette.muted.opacity(0.65)), lineWidth: max(0.3, 0.6 * scale))
                }
            }
            draw(BodyAnatomy.halfOutlineClosedSegments, fill: WidgetPalette.surface)
            draw(BodyAnatomy.headSegments(for: side), fill: WidgetPalette.surface, mirrored: false)
            for (muscle, segments) in BodyAnatomy.muscleSegments(for: side) {
                let saved = muscles.first { $0.id == muscle.rawValue }
                let color: Color
                switch saved?.state {
                case "early": color = Color(red: 0.85, green: 0.54, blue: 0.48)
                case "recovering": color = Color(red: 0.86, green: 0.73, blue: 0.45)
                case "elapsed": color = Color(red: 0.56, green: 0.73, blue: 0.61)
                default: color = Color(red: 0.83, green: 0.85, blue: 0.85)
                }
                draw(segments, fill: color)
            }
        }.accessibilityHidden(true)
    }
    private func anatomyPath(_ segments: [AnatomySegment]) -> Path {
        var path = Path()
        for segment in segments {
            switch segment {
            case let .move(x, y): path.move(to: CGPoint(x: x, y: y))
            case let .line(x, y): path.addLine(to: CGPoint(x: x, y: y))
            case let .quad(cx, cy, x, y): path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
            case let .cubic(c1x, c1y, c2x, c2y, x, y): path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}
