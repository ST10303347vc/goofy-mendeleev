import SwiftUI
import GoofyCore
import UIKit

// MARK: - Today (Non-Scrollable Classic White Home)

struct HealthScreen: View {
    @ObservedObject var model: GoofyModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dismissDashboard) private var dismissDashboard
    @State private var selectedMuscle: MuscleGroup? = nil
    @State private var showingWorkouts = false
    @State private var showingWeight = false
    @AccessibilityFocusState private var weightFocused: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Button { if let dismissDashboard { dismissDashboard() } else { dismiss() } } label: { WeightActionLabel(title: "Home") }
                        .accessibilityIdentifier("dashboardToolDone")
                    Text("Body").font(.headline)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    NavigationLink { AccessibleMuscleList(model: model).toolbar(.visible, for: .navigationBar) } label: { WeightActionLabel(title: "Muscles") }.accessibilityIdentifier("muscleListLink")
                    Button { showingWorkouts = true } label: { WeightActionLabel(title: "Workouts") }.accessibilityIdentifier("bodyWorkoutsButton")
                    Spacer(minLength: 0)
                }
                Button { showingWeight = true } label: { WeightSummaryRow(state: model.state) }
                    .accessibilityIdentifier("bodyWeightRow").accessibilityFocused($weightFocused)
                HStack(spacing: 10) {
                    BodyVectorPanel(model: model, selectedMuscle: $selectedMuscle)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    WaterColumnView(model: model).frame(width: 62).frame(maxHeight: .infinity)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.buttonStyle(.plain).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(showingWeight).allowsHitTesting(!showingWeight)
            if showingWeight { WeightTrendScreen(model: model) { showingWeight = false } }
        }.background(GoofyTheme.paper.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
            .onChange(of: showingWeight) { if !$0 { weightFocused = true } }
            .fullScreenCover(isPresented: $showingWorkouts) {
                NavigationStack {
                    GoofyWorkoutView(model: model)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showingWorkouts = false }.accessibilityIdentifier("bodyWorkoutsDone") } }
                }
            }
    }
}

// MARK: - Top Day & Progress Panel

struct DayProgressPanel: View {
    @ObservedObject var model: GoofyModel
    var height: CGFloat? = nil
    var onOpenTools: (() -> Void)? = nil
    var onOpenProgress: (() -> Void)? = nil
    var showFitness = false
    var surfaceOpacity: Double = 1
    private static let yearColor = Color(red: 0.28, green: 0.38, blue: 0.55)
    private static let personalColor = Color(red: 0.45, green: 0.27, blue: 0.67)

    private static let sealFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, MMM d"
        return f
    }()

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    private func trackerDateText(_ format: String) -> String {
        let formatter = DateFormatter(); formatter.calendar = model.calendar; formatter.timeZone = model.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = format
        return formatter.string(from: model.now)
    }

    var body: some View {
        Group {
            if let onOpenProgress {
                Button(action: onOpenProgress) { panel.contentShape(Rectangle()) }.buttonStyle(.plain)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("dashboardProgressButton")
                    .accessibilityHint("Opens personal, year and fitness progress")
            } else { panel }
        }
        .overlay(alignment: .topTrailing) {
            if let onOpenTools {
                Button(action: onOpenTools) { Image(systemName: "gearshape").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(GoofyTheme.ink).accessibilityLabel("Settings").accessibilityIdentifier("dashboardToolsButton").padding(13)
            }
        }
    }

    @ViewBuilder private var panel: some View {
        let dayFill = min(1.0, max(0.0, model.dayProgress))
        let yearPct = model.yearProgress
        let personalPct = model.personalProgress
        let pts = model.state.points

        ZStack(alignment: .leading) {
            GeometryReader { geo in
                let fillWidth = max(0, geo.size.width * dayFill)
                ZStack(alignment: .trailing) {
                    Rectangle().fill(GoofyTheme.daySurface.opacity(surfaceOpacity))
                    Rectangle().fill(GoofyTheme.dayEdge).frame(width: 1)
                }
                .frame(width: fillWidth, height: geo.size.height)
            }
            .clipped()

            VStack(alignment: .leading, spacing: showFitness && height != nil ? 6 : 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text(trackerDateText("EEE, MMM d").uppercased())
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(0.6)
                        .foregroundStyle(GoofyTheme.ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.clear)
                        .overlay(Rectangle().stroke(GoofyTheme.ink, lineWidth: 1))

                    Spacer(minLength: 8)

                    Text(trackerDateText("HH:mm"))
                        .font(.system(size: (height ?? 0) > 260 ? 38 : 28, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .tracking(-1.2)
                        .foregroundStyle(GoofyTheme.ink)
                        .accessibilityIdentifier("dashboardClock")
                    if onOpenTools != nil { Color.clear.frame(width: 44, height: showFitness ? 28 : 44).accessibilityHidden(true) }
                }

                if onOpenProgress != nil {
                    HomeProgressBar(label: "Year progress", fraction: yearPct / 100, color: Self.yearColor)
                    HomeProgressBar(label: "Your progress", fraction: personalPct / 100, color: Self.personalColor)
                        .accessibilityElement(children: .ignore).accessibilityLabel("\(pts) \(pts == 1 ? "point" : "points")")
                        .accessibilityValue(String(format: "%.1f%%", personalPct)).accessibilityIdentifier("pointBalance")
                    if showFitness {
                        HomeProgressBar(label: "Fitness progress", fraction: GoofyTrainingPlan.fitnessProgress(state: model.state, now: model.now, calendar: model.calendar) / 100, color: GoofyTheme.recGreen)
                            .accessibilityIdentifier("fitnessProgress")
                    }
                } else {
                    DesktopProgressRow(
                        label: "Year progress",
                        fraction: yearPct / 100.0,
                        fillColor: Self.yearColor
                    ) {
                        Text(String(format: "%.1f%%", yearPct))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(GoofyTheme.ink)
                    }

                    DesktopProgressRow(
                        label: "Your progress",
                        fraction: personalPct / 100.0,
                        fillColor: Self.personalColor
                    ) {
                        HStack(spacing: 4) {
                            Text("\(pts) pts")
                                .foregroundStyle(GoofyTheme.muted)
                            Text("·")
                                .foregroundStyle(GoofyTheme.muted)
                            Text(String(format: "%.1f%%", personalPct))
                                .foregroundStyle(GoofyTheme.ink)
                        }
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(pts) \(pts == 1 ? "point" : "points")")
                    .accessibilityValue(String(format: "%.1f%%", personalPct))
                    .accessibilityIdentifier("pointBalance")

                    if showFitness {
                        DesktopProgressRow(label: "Fitness progress", fraction: GoofyTrainingPlan.fitnessProgress(state: model.state, now: model.now, calendar: model.calendar) / 100, fillColor: GoofyTheme.recGreen) {
                            Text("\(GoofyTrainingPlan.yearlyCompletedSessions(state: model.state, now: model.now, calendar: model.calendar)) / 189 local · \(String(format: "%.1f%%", GoofyTrainingPlan.fitnessProgress(state: model.state, now: model.now, calendar: model.calendar)))")
                                .font(.system(size: 11, weight: .medium, design: .monospaced)).monospacedDigit().foregroundStyle(GoofyTheme.ink)
                        }
                        .accessibilityElement(children: .combine).accessibilityIdentifier("fitnessProgress")
                    }
                }

            }
            .padding(13)
        }
        .background(GoofyTheme.paper.opacity(surfaceOpacity))
        .overlay(Rectangle().stroke(GoofyTheme.line, lineWidth: 1))
        .frame(height: height)
        .fixedSize(horizontal: false, vertical: height == nil)
    }
}

/// Soft fills preserve dark text contrast at every home progress boundary.
private struct HomeProgressBar: View {
    let label: String
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(GoofyTheme.trackBg)
                Rectangle().fill(color.opacity(0.30)).frame(width: geometry.size.width * min(1, max(0, fraction)))
                HStack {
                    Text(label)
                    Spacer(minLength: 4)
                    Text(String(format: "%.1f%%", fraction * 100)).monospacedDigit()
                }.font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(GoofyTheme.ink).padding(.horizontal, 8)
            }
        }.frame(height: 28).background(GoofyTheme.paper)
            .accessibilityElement(children: .combine)
    }
}

private struct DesktopProgressRow<RightContent: View>: View {
    let label: String
    let fraction: Double
    let fillColor: Color
    @ViewBuilder let rightContent: () -> RightContent

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Rectangle().fill(fillColor).frame(width: 5, height: 12).accessibilityHidden(true)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GoofyTheme.ink)
                Spacer(minLength: 8)
                rightContent()
            }

            GeometryReader { geo in
                let clamped = min(1.0, max(0.0, fraction))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(GoofyTheme.trackBg)
                    Capsule()
                        .fill(fillColor)
                        .frame(width: max(0, geo.size.width * clamped))
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
        }.frame(maxHeight: .infinity)
    }
}

// MARK: - Body Recovery Vector Panel

private struct BodyVectorPanel: View {
    @ObservedObject var model: GoofyModel
    @Binding var selectedMuscle: MuscleGroup?

    var body: some View {
        let recoveries = model.allRecoveries
        let fatiguedCount = recoveries.values.filter { $0.state == .fatigued }.count
        let recoveringCount = recoveries.values.filter { $0.state == .recovering }.count
        let readyCount = recoveries.values.filter { $0.state == .ready }.count

        VStack(spacing: 0) {
            // Header strip
            HStack {
                Text("BODY")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(GoofyTheme.muted)
                Spacer()
                Text(recoveries.values.allSatisfy { $0.hoursSince == nil } ? "NO MANUAL LOGS" : tallyText(fatigued: fatiguedCount, recovering: recoveringCount, ready: readyCount))
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(GoofyTheme.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(GoofyTheme.paper)
            .overlay(alignment: .bottom) {
                Rectangle().fill(GoofyTheme.line).frame(height: 1)
            }

            // Dual Front / Back Atlas Plate
            ZStack {
                GoofyTheme.atlasSurface

                // Dotted grid and center hairline matching body-map.css
                Canvas { context, size in
                    let step: CGFloat = 18
                    let dotColor = GoofyTheme.atlasGrid
                    var x: CGFloat = 9
                    while x < size.width {
                        var y: CGFloat = 9
                        while y < size.height {
                            let rect = CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2)
                            context.fill(Path(ellipseIn: rect), with: .color(dotColor))
                            y += step
                        }
                        x += step
                    }
                    var mid = Path()
                    let midX = size.width * 0.5
                    mid.move(to: CGPoint(x: midX, y: 12))
                    mid.addLine(to: CGPoint(x: midX, y: size.height - 12))
                    context.stroke(mid, with: .color(dotColor), style: StrokeStyle(lineWidth: 1, dash: [1.5, 3.5]))
                }

                HStack(spacing: 0) {
                    BodyFigureView(side: .front, recoveries: recoveries, selectedMuscle: $selectedMuscle)
                    BodyFigureView(side: .back, recoveries: recoveries, selectedMuscle: $selectedMuscle)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Footer inspector strip
            VStack(spacing: 0) {
                Rectangle().fill(GoofyTheme.line).frame(height: 1)
                Group {
                    if let muscle = selectedMuscle {
                        let rec = recoveries[muscle] ?? model.recovery(for: muscle)
                        HStack(spacing: 8) {
                            Rectangle()
                                .fill(rec.hoursSince == nil ? GoofyTheme.muted : color(for: rec.state))
                                .frame(width: 8, height: 8)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(muscle.label)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(GoofyTheme.ink)
                                    .lineLimit(1)
                                Text("\(rec.stateLabel) · \(rec.etaLabel)")
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(GoofyTheme.muted)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }

                            Spacer(minLength: 4)

                            if rec.trainedToday {
                                Button {
                                    model.perform { try $0.undoMuscleTrainedToday(muscle) }
                                } label: {
                                    Text("Undo")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(GoofyTheme.ink)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .overlay(Rectangle().stroke(GoofyTheme.lineHover, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("undoMuscleButton")
                            } else {
                                Button {
                                    model.perform { try $0.logMuscleTrained(muscle) }
                                } label: {
                                    Text("Trained")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(GoofyTheme.paper)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .background(GoofyTheme.accent)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("logMuscleButton")
                            }

                            Button {
                                selectedMuscle = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(GoofyTheme.muted)
                                    .frame(width: 26, height: 26)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear muscle selection")
                        }
                    } else {
                        VStack(spacing: 4) {
                            HStack(spacing: 12) {
                                LegendSwatch(color: GoofyTheme.recRed, label: "Early")
                                LegendSwatch(color: GoofyTheme.recOrange, label: "Recovering")
                                LegendSwatch(color: GoofyTheme.recGreen, label: "Elapsed")
                            }
                            Text("Estimates only · use Muscles for an accessible list")
                                .font(.system(size: 9.5))
                                .foregroundStyle(GoofyTheme.muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 54)
            .background(GoofyTheme.paper)
        }
        .background(GoofyTheme.paper)
        .overlay(Rectangle().stroke(GoofyTheme.line, lineWidth: 1))
    }

    private func tallyText(fatigued: Int, recovering: Int, ready: Int) -> String {
        if fatigued == 0 && recovering == 0 {
            return "\(ready) ESTIMATES"
        }
        var parts: [String] = []
        if fatigued > 0 { parts.append("\(fatigued) EARLY") }
        if recovering > 0 { parts.append("\(recovering) REC") }
        parts.append("\(ready) ELAPSED")
        return parts.joined(separator: " · ")
    }

    private func color(for state: MuscleRecoveryState) -> Color {
        switch state {
        case .fatigued: return GoofyTheme.recRed
        case .recovering: return GoofyTheme.recOrange
        case .ready: return GoofyTheme.recGreen
        }
    }
}

private struct LegendSwatch: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Rectangle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(GoofyTheme.soft)
        }
    }
}

struct BodyFigureView: View {
    let side: AnatomyViewSide
    let recoveries: [MuscleGroup: MuscleRecovery]
    @Binding var selectedMuscle: MuscleGroup?
    var isInteractive = true

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { geo in
                Canvas { context, size in
                    let layout = figureTransform(for: size)
                    guard layout.scale > 0 else { return }
                    let s = layout.scale

                    func scaled(_ path: Path) -> Path {
                        path.applying(layout.affine)
                    }

                    // 1. Bilateral skin + outline
                    let leftSkin = scaled(svgPath(from: BodyAnatomy.halfOutlineClosedSegments))
                    let rightSkin = scaled(svgPath(from: BodyAnatomy.mirrored(BodyAnatomy.halfOutlineClosedSegments)))
                    context.fill(leftSkin, with: .color(GoofyTheme.atlasSkin))
                    context.fill(rightSkin, with: .color(GoofyTheme.atlasSkin))

                    let leftEdge = scaled(svgPath(from: BodyAnatomy.halfOutlineSegments))
                    let rightEdge = scaled(svgPath(from: BodyAnatomy.mirrored(BodyAnatomy.halfOutlineSegments)))
                    let edgeStyle = StrokeStyle(lineWidth: 0.82 * s, lineCap: .round, lineJoin: .round)
                    context.stroke(leftEdge, with: .color(GoofyTheme.atlasEdge), style: edgeStyle)
                    context.stroke(rightEdge, with: .color(GoofyTheme.atlasEdge), style: edgeStyle)

                    // 2. Head
                    let head = scaled(svgPath(from: BodyAnatomy.headSegments(for: side)))
                    context.fill(head, with: .color(GoofyTheme.atlasSkin))
                    context.stroke(head, with: .color(GoofyTheme.atlasEdge), style: edgeStyle)

                    // 3. Muscles colored by recovery state
                    for (muscle, segments) in BodyAnatomy.muscleSegments(for: side) {
                        let state = recoveries[muscle]?.state ?? .ready
                        let isSelected = selectedMuscle == muscle
                        let (fillColor, edgeColor) = recoveries[muscle]?.hoursSince == nil ? (GoofyTheme.atlasMuscle, GoofyTheme.atlasEdge) : musclePalette(state: state)

                        let leftPath = scaled(svgPath(from: segments))
                        let rightPath = scaled(svgPath(from: BodyAnatomy.mirrored(segments)))
                        let strokeWidth = (isSelected ? 1.15 : 0.55) * s
                        let muscleStroke = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)

                        context.fill(leftPath, with: .color(fillColor))
                        context.fill(rightPath, with: .color(fillColor))
                        context.stroke(leftPath, with: .color(isSelected ? GoofyTheme.atlasSelection : edgeColor), style: muscleStroke)
                        context.stroke(rightPath, with: .color(isSelected ? GoofyTheme.atlasSelection : edgeColor), style: muscleStroke)
                    }

                    // 4. Muscle fibers & fine anatomical landmarks
                    let fiberLeft = scaled(svgPath(from: BodyAnatomy.fiberSegments(for: side)))
                    let fiberRight = scaled(svgPath(from: BodyAnatomy.mirrored(BodyAnatomy.fiberSegments(for: side))))
                    let fiberStyle = StrokeStyle(lineWidth: 0.65 * s, lineCap: .round, lineJoin: .round)
                    context.stroke(fiberLeft, with: .color(GoofyTheme.atlasSkin.opacity(0.36)), style: fiberStyle)
                    context.stroke(fiberRight, with: .color(GoofyTheme.atlasSkin.opacity(0.36)), style: fiberStyle)

                    let lineLeft = scaled(svgPath(from: BodyAnatomy.lineSegments(for: side)))
                    let lineRight = scaled(svgPath(from: BodyAnatomy.mirrored(BodyAnatomy.lineSegments(for: side))))
                    let detailStyle = StrokeStyle(lineWidth: 0.56 * s, lineCap: .round, lineJoin: .round)
                    context.stroke(lineLeft, with: .color(GoofyTheme.atlasDetail), style: detailStyle)
                    context.stroke(lineRight, with: .color(GoofyTheme.atlasDetail), style: detailStyle)

                    // 5. Crisp selection outline above details for selected muscle
                    if let selected = selectedMuscle,
                       let pair = BodyAnatomy.muscleSegments(for: side).first(where: { $0.0 == selected }) {
                        let leftSel = scaled(svgPath(from: pair.1))
                        let rightSel = scaled(svgPath(from: BodyAnatomy.mirrored(pair.1)))
                        let selStyle = StrokeStyle(lineWidth: 1.6 * s, lineCap: .round, lineJoin: .round)
                        context.stroke(leftSel, with: .color(GoofyTheme.atlasSelection), style: selStyle)
                        context.stroke(rightSel, with: .color(GoofyTheme.atlasSelection), style: selStyle)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(coordinateSpace: .local)
                        .onEnded { value in
                            handleTap(at: value.location, in: geo.size)
                        }
                )
            }
            .aspectRatio(CGSize(width: BodyAnatomy.viewBoxWidth, height: BodyAnatomy.viewBoxHeight), contentMode: .fit)
            .frame(maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(side == .front ? "Front" : "Back") muscle map")
            .accessibilityIdentifier(isInteractive ? (side == .front ? "bodyFrontMap" : "bodyBackMap") : "")
            .accessibilityHidden(!isInteractive)

            Text(side.label)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .tracking(1.1)
                .foregroundStyle(GoofyTheme.muted)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(GoofyTheme.atlasSurface)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func figureTransform(for size: CGSize) -> (scale: CGFloat, affine: CGAffineTransform) {
        let inset: CGFloat = 4
        let availW = max(1, size.width - inset * 2)
        let availH = max(1, size.height - inset * 2)
        let vw = CGFloat(BodyAnatomy.viewBoxWidth)
        let vh = CGFloat(BodyAnatomy.viewBoxHeight)
        let scale = min(availW / vw, availH / vh)
        let offsetX = (size.width - vw * scale) * 0.5
        let offsetY = (size.height - vh * scale) * 0.5
        let affine = CGAffineTransform(translationX: offsetX, y: offsetY).scaledBy(x: scale, y: scale)
        return (scale, affine)
    }

    private func handleTap(at point: CGPoint, in size: CGSize) {
        let layout = figureTransform(for: size)
        guard layout.scale > 0 else { return }
        let svgPoint = point.applying(layout.affine.inverted())

        let items = BodyAnatomy.muscleSegments(for: side)
        // First pass: exact interior hit (frontmost drawn muscle wins)
        for (muscle, segments) in items.reversed() {
            let leftCG = svgPath(from: segments).cgPath
            let rightCG = svgPath(from: BodyAnatomy.mirrored(segments)).cgPath
            if leftCG.contains(svgPoint) || rightCG.contains(svgPoint) {
                toggleSelection(muscle)
                return
            }
        }
        // Second pass: generous thumb tolerance stroke for slim muscles (traps/forearms/calves/biceps)
        for (muscle, segments) in items.reversed() {
            let leftHit = svgPath(from: segments).cgPath.copy(strokingWithWidth: 10, lineCap: .round, lineJoin: .round, miterLimit: 2)
            let rightHit = svgPath(from: BodyAnatomy.mirrored(segments)).cgPath.copy(strokingWithWidth: 10, lineCap: .round, lineJoin: .round, miterLimit: 2)
            if leftHit.contains(svgPoint) || rightHit.contains(svgPoint) {
                toggleSelection(muscle)
                return
            }
        }
        selectedMuscle = nil
    }

    private func toggleSelection(_ muscle: MuscleGroup) {
        selectedMuscle = (selectedMuscle == muscle) ? nil : muscle
    }

    private func musclePalette(state: MuscleRecoveryState) -> (Color, Color) {
        switch state {
        case .fatigued: return (GoofyTheme.recRed, GoofyTheme.recRedEdge)
        case .recovering: return (GoofyTheme.recOrange, GoofyTheme.recOrangeEdge)
        case .ready: return (GoofyTheme.recGreen, GoofyTheme.recGreenEdge)
        }
    }

    private func svgPath(from segments: [AnatomySegment]) -> Path {
        var path = Path()
        for seg in segments {
            switch seg {
            case let .move(x, y):
                path.move(to: CGPoint(x: x, y: y))
            case let .line(x, y):
                path.addLine(to: CGPoint(x: x, y: y))
            case let .quad(cx, cy, x, y):
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
            case let .cubic(c1x, c1y, c2x, c2y, x, y):
                path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
            case .close:
                path.closeSubpath()
            }
        }
        return path
    }
}

// MARK: - Far Right Water Column (Desktop parity)

struct WaterColumnView: View {
    @ObservedObject var model: GoofyModel

    var body: some View {
        let amount = model.state.waterML[model.today] ?? 0
        let bottles = amount / 1_500
        let limited = amount >= 4_500
        let percent = limited ? 100 : Int(Double(amount % 1_500) / 1_500 * 100)
        let style = capsuleStyle(bottles: bottles)
        VStack(spacing: 6) {
            Button {
                if model.perform({ try $0.logWater() }) { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            } label: {
                VStack(spacing: 8) {
                    Text("WATER").font(.system(size: 9, weight: .semibold, design: .monospaced))
                    Text(GoofyStore.formatWaterLiters(amount)).font(.caption2.monospaced()).minimumScaleFactor(0.75).lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .bottom) {
                            Capsule().fill(style.trackFill)
                            Capsule().fill(style.fill).frame(height: geo.size.height * Double(percent) / 100)
                        }.frame(width: style.width).frame(maxWidth: .infinity).clipped()
                    }
                    Text("\(bottles) BTL").font(.system(size: 9, design: .monospaced))
                    Text(limited ? "LIMIT" : "+150").font(.caption2)
                }.padding(.vertical, 10).padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(GoofyTheme.paper)
                    .overlay(Rectangle().stroke(GoofyTheme.line, lineWidth: 1)).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(limited).accessibilityIdentifier("logWaterButton")
                .accessibilityLabel(limited ? "Water logging limit reached, 4.5 liters recorded" : "Log 150 ml water, \(GoofyStore.formatWaterLiters(amount)) recorded")
            Button { model.perform { try $0.undoWater() } } label: {
                Image(systemName: "arrow.uturn.backward").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(amount == 0).accessibilityLabel("Undo 150 ml water").accessibilityIdentifier("undoWaterButton")
        }
    }

    private func capsuleStyle(bottles: Int) -> (width: CGFloat, trackFill: Color, trackStroke: Color, fill: Color) {
        switch bottles {
        case 0:
            return (6, GoofyTheme.ink.opacity(0.05), GoofyTheme.ink.opacity(0.14), GoofyTheme.water)
        case 1:
            return (12, GoofyTheme.accent.opacity(0.09), GoofyTheme.accent.opacity(0.32), GoofyTheme.accent)
        case 2:
            return (18, GoofyTheme.gold.opacity(0.12), GoofyTheme.gold.opacity(0.45), GoofyTheme.gold)
        default:
            return (22, GoofyTheme.gold.opacity(0.20), GoofyTheme.gold.opacity(0.65), GoofyTheme.gold)
        }
    }
}

// MARK: - Tasks Tab & Helpers (Classic White)

struct TaskRow: View {
    @ObservedObject var model: GoofyModel
    let task: TrackerTask
    var body: some View {
        HStack(spacing: 10) {
            Button { model.perform { try $0.setCompleted(id: task.id, completed: !task.completed) } } label: {
                Image(systemName: task.completed ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(task.completed ? GoofyTheme.muted : GoofyTheme.accent)
            .accessibilityLabel(task.completed ? "Reopen \(task.title) and its steps" : "Complete \(task.title) and its steps")

            NavigationLink { TaskDetail(model: model, id: task.id) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(task.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(task.completed ? GoofyTheme.muted : GoofyTheme.ink)
                            .strikethrough(task.completed)
                        if task.priority {
                            Image(systemName: "flag.fill")
                                .font(.caption)
                                .foregroundStyle(GoofyTheme.accent)
                                .accessibilityLabel("Priority")
                        }
                    }
                    if !model.children(task.id).isEmpty {
                        ProgressView(value: Double(model.progress(task)), total: 100)
                            .tint(GoofyTheme.accent)
                        Text("\(model.children(task.id).filter(\.completed).count)/\(model.children(task.id).count) steps · \(model.progress(task))%")
                            .font(.caption.monospaced())
                            .foregroundStyle(GoofyTheme.muted)
                    } else if task.repeatInterval != .never {
                        Text("Repeats \(task.repeatInterval.rawValue)")
                            .font(.caption)
                            .foregroundStyle(GoofyTheme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(GoofyTheme.lineHover)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 5)
    }
}

struct TasksScreen: View {
    @ObservedObject var model: GoofyModel
    @State private var search = ""
    @State private var filter = 2
    @State private var adding = false
    @State private var deleting: TrackerTask?
    private func matches(_ task: TrackerTask) -> Bool {
        search.isEmpty || task.title.localizedCaseInsensitiveContains(search) || task.notes.localizedCaseInsensitiveContains(search) || model.children(task.id).contains(where: matches)
    }
    private var tasks: [TrackerTask] { model.children().filter { (filter == 2 || $0.completed == (filter == 1)) && matches($0) }.sorted { $0.priority && !$1.priority } }
    var body: some View {
        List {
            Picker("Show tasks", selection: $filter) {
                Text("Open").tag(0); Text("Completed").tag(1); Text("All").tag(2)
            }
            .pickerStyle(.segmented)
            .listRowBackground(GoofyTheme.paper)
            .listRowSeparator(.hidden)

            if tasks.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(search.isEmpty ? "No tasks here yet." : "No matching tasks.")
                        .font(.subheadline)
                        .foregroundStyle(GoofyTheme.muted)
                    if search.isEmpty && filter == 0 {
                        Button { adding = true } label: {
                            Label("Add task", systemImage: "plus")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(GoofyTheme.paper)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(GoofyTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .paperCard()
                .listRowBackground(GoofyTheme.paper)
                .listRowSeparator(.hidden)
            }

            ForEach(tasks) { task in
                TaskRow(model: model, task: task)
                    .listRowBackground(GoofyTheme.paper)
                    .listRowSeparatorTint(GoofyTheme.line)
                    .swipeActions { Button("Delete", role: .destructive) { deleting = task } }
            }

            Section {
                Text("Standalone task: 2 points. Steps: 1 each, plus 1 for their completed parent. Reopening refunds the saved award. Repeats reset by local day or ISO week and retain earned points.")
                    .font(.caption)
                    .foregroundStyle(GoofyTheme.muted)
            }
            .listRowBackground(GoofyTheme.paper)
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(GoofyTheme.paper)
        .navigationTitle("Tasks")
        .searchable(text: $search, prompt: "Search tasks and steps")
        .toolbar {
            Button { adding = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("New task")
        }
        .sheet(isPresented: $adding) { TaskEditor(model: model) }
        .alert("Delete task and its steps?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let task = deleting { model.perform { try $0.deleteTask(id: task.id) } }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { Text("Earned points and activity receipts are retained.") }
    }
}

struct TaskDetail: View {
    @ObservedObject var model: GoofyModel
    let id: UUID
    @State private var editing = false
    @State private var addingStep = false
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dismissDashboard) private var dismissDashboard
    var body: some View {
        Group {
            if let task = model.state.tasks.first(where: { $0.id == id }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(task.title).font(.title2.weight(.medium)).foregroundStyle(GoofyTheme.ink)
                        if !task.notes.isEmpty { Text(task.notes).foregroundStyle(GoofyTheme.soft).textSelection(.enabled) }
                        if task.repeatInterval != .never {
                            Label("Repeats \(task.repeatInterval.rawValue)", systemImage: "repeat")
                                .font(.subheadline)
                                .foregroundStyle(GoofyTheme.muted)
                        }
                        if let date = task.completedAt {
                            Text("Completed \(date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption.monospaced())
                                .foregroundStyle(GoofyTheme.muted)
                        }
                        Button { model.perform { try $0.setCompleted(id: id, completed: !task.completed) } } label: {
                            Label(task.completed ? "Reopen task and steps" : "Complete task and steps", systemImage: task.completed ? "arrow.uturn.backward" : "checkmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(GoofyTheme.paper)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(GoofyTheme.accent)
                        }
                        .buttonStyle(.plain)

                        Text(model.children(id).isEmpty && task.parentID == nil ? "2 points on completion" : "1 point for this task, and 1 for each step on completion")
                            .font(.caption)
                            .foregroundStyle(GoofyTheme.muted)

                        HStack {
                            Text("Steps").font(.headline).foregroundStyle(GoofyTheme.ink)
                            Spacer()
                            Button("Add step") { addingStep = true }.font(.subheadline)
                        }
                        if model.children(id).isEmpty {
                            Text("Break this task into smaller steps.")
                                .font(.subheadline)
                                .foregroundStyle(GoofyTheme.muted)
                        }
                        ForEach(model.children(id)) { step in TaskRow(model: model, task: step).paperCard() }
                        Button("Delete task", role: .destructive) { deleting = true }.frame(minHeight: 44)
                    }.padding(20)
                }
                .sheet(isPresented: $editing) { TaskEditor(model: model, existing: task) }
                .sheet(isPresented: $addingStep) { TaskEditor(model: model, parentID: id) }
            } else {
                Text("This task has been deleted.").foregroundStyle(GoofyTheme.muted)
            }
        }
        .background(GoofyTheme.paper).navigationTitle("Task").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let dismissDashboard {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done", action: dismissDashboard).accessibilityIdentifier("dashboardToolDone")
                }
            }
            if model.state.tasks.contains(where: { $0.id == id }) {
                ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
            }
        }
        .alert("Delete task and its steps?", isPresented: $deleting) {
            Button("Delete", role: .destructive) { if model.perform({ try $0.deleteTask(id: id) }) { dismiss() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Earned points and activity receipts are retained.") }
    }
}

struct TaskEditor: View {
    @ObservedObject var model: GoofyModel
    var parentID: UUID? = nil
    var existing: TrackerTask? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var repeatInterval = TaskRepeat.never
    @State private var priority = false
    var body: some View {
        NavigationStack {
            Form {
                Section(existing == nil ? (parentID == nil ? "Task" : "Step") : "Edit task") {
                    TextField("Title", text: $title, axis: .vertical).accessibilityIdentifier("taskTitleField")
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
                    Toggle("Priority", isOn: $priority)
                    Picker("Repeat", selection: $repeatInterval) {
                        ForEach(TaskRepeat.allCases, id: \.self) { Text($0 == .never ? "Never" : $0.rawValue.capitalized).tag($0) }
                    }
                }
                Section {
                    Text("Completing a parent also completes its steps. Daily and weekly repeats reopen automatically on the next local day or ISO week.")
                        .font(.footnote)
                        .foregroundStyle(GoofyTheme.muted)
                }
            }
            .scrollContentBackground(.hidden)
            .background(GoofyTheme.paper)
            .navigationTitle(existing == nil ? (parentID == nil ? "New task" : "New step") : "Edit task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.perform({ store in
                            if let existing { try store.editTask(id: existing.id, title: title, notes: notes, repeatInterval: repeatInterval, priority: priority) }
                            else { try store.addTask(title: title, notes: notes, parentID: parentID, repeatInterval: repeatInterval, priority: priority) }
                        }) { dismiss() }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("saveTaskButton")
                }
            }
            .onAppear {
                if let existing {
                    title = existing.title; notes = existing.notes; repeatInterval = existing.repeatInterval; priority = existing.priority
                }
            }
        }
        .preferredColorScheme(.light)
        .tint(GoofyTheme.accent)
    }
}

struct AccessibleMuscleList: View {
    @ObservedObject var model: GoofyModel
    var body: some View {
        List {
            Section {
                Text("These are rough elapsed-time estimates from manual logs, not measured recovery or medical advice. Readiness also depends on symptoms, sleep, effort and your own circumstances. No log means no estimate.")
                    .font(.footnote)
            }
            ForEach(MuscleGroup.allCases) { muscle in
                let estimate = model.recovery(for: muscle)
                Section(muscle.label) {
                    Text(estimate.stateLabel)
                    Text(estimate.etaLabel).font(.subheadline)
                    if estimate.trainedToday {
                        Button("Undo today's \(muscle.label) training log") { model.perform { try $0.undoMuscleTrainedToday(muscle) } }
                    } else {
                        Button("Log \(muscle.label) trained today") { model.perform { try $0.logMuscleTrained(muscle) } }
                    }
                }.accessibilityElement(children: .contain)
            }
        }.navigationTitle("Muscle estimates").accessibilityIdentifier("accessibleMuscleList")
    }
}
