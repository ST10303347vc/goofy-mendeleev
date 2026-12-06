import SwiftUI
import GoofyCore
import UIKit

private enum DashboardRoute: String, Identifiable {
    case tasks, health, journal, archive, data, insights, tools
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tasks: "All tasks"
        case .health: "Body and recovery"
        case .journal: "Habits and reflection"
        case .archive: "Archive"
        case .data: "About, data and export"
        case .insights: "On-device AI"
        case .tools: "Tools"
        }
    }
}

private struct WorkoutReviewTarget: Identifiable {
    let id = UUID()
    let session: WorkoutSession
    let day: String
    let completeRemaining: Bool
}

private struct GuidedWorkoutTarget: Identifiable {
    let id = UUID()
    let session: WorkoutSession
    let day: String
}

private enum DashboardPopup { case progress, workout, water, settings }

private struct DashboardDismissKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}
extension EnvironmentValues {
    var dismissDashboard: (() -> Void)? {
        get { self[DashboardDismissKey.self] }
        set { self[DashboardDismissKey.self] = newValue }
    }
}

/// One desktop-like home canvas, with overflow only for accessibility.
struct TodayScreen: View {
    @ObservedObject var model: GoofyModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var route: DashboardRoute?
    @State private var addingTask = false
    @State private var loggingWeight = false
    @State private var selectedPriority: UUID?
    @State private var actionsOpen = false
    @State private var bodyBack = false
    @State private var guidedWorkoutTarget: GuidedWorkoutTarget?
    @State private var discardWorkout = false
    @State private var workoutReview: WorkoutReviewTarget?
    @State private var popup: DashboardPopup?
    @AccessibilityFocusState private var popupTitleFocused: Bool
    @AccessibilityFocusState private var weightReturnFocused: Bool

    private var next: ScheduledWorkout { GoofyTrainingPlan.nextSession(state: model.state, now: model.now, calendar: model.calendar) }
    private var workoutDay: String { model.store?.dayKey(next.date) ?? GoofyStore.dayKey(next.date, calendar: model.calendar) }
    private var workoutOccurrence: String { WorkoutTracking.key(day: workoutDay, sessionID: next.session.id, exerciseID: "occurrence") }
    private var canTrackWorkout: Bool { workoutDay <= model.today && !GoofyTrainingPlan.completed(next.session, day: workoutDay, state: model.state) }
    private var undoExercise: String? { WorkoutTracking.undoableExercise(state: model.state, session: next.session, day: workoutDay) }
    private var hasExercises: Bool { next.session.id != "boxing" && !next.session.exercises.isEmpty }
    private var priorities: [TrackerTask] {
        model.state.tasks.enumerated().filter { $0.element.priority && !$0.element.completed }
            .sorted { let l = model.progress($0.element), r = model.progress($1.element); return l == r ? $0.offset < $1.offset : l > r }.map(\.element)
    }
    private var waterAmount: Int { model.state.waterML[model.today] ?? 0 }
    private var priorityIDs: [UUID] { priorities.map(\.id) }
    private var overflow: Bool { typeSize >= .xLarge || verticalSizeClass == .compact }

    var body: some View {
        GeometryReader { geometry in
            let panelHeight: CGFloat = 166
            let side = min((geometry.size.width - 34) * 0.72, max(170, geometry.size.height - panelHeight - 196))
            let detailHeight = max(144, geometry.size.height - panelHeight - side - 104)
            ZStack {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if overflow {
                            ScrollView { content(side: side, panelHeight: nil, detailHeight: detailHeight).padding(12).padding(.bottom, 12) }
                        } else {
                            content(side: side, panelHeight: panelHeight, detailHeight: detailHeight).padding(12)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    missionActions.padding(16)
                }.allowsHitTesting(popup == nil && route == nil && !loggingWeight).accessibilityHidden(popup != nil || route != nil || loggingWeight)
                if loggingWeight { WeightEditor(model: model) { loggingWeight = false } }
                if let popup { centeredPopup(popup, size: geometry.size) }
                if let route, !usesSheet(route) { centeredDestination(route, size: geometry.size) }
            }
        }
        .background { HydrationBackground(fraction: min(1, Double(waterAmount) / 4_500)).ignoresSafeArea() }
        .onAppear { if selectedPriority == nil { selectedPriority = priorityIDs.first }; resolveWidgetDestination() }
        .onChange(of: model.widgetRouteRevision) { _ in resolveWidgetDestination() }
        .onChange(of: priorityIDs) { ids in if selectedPriority.map({ !ids.contains($0) }) ?? true { selectedPriority = ids.first } }
        .onChange(of: workoutOccurrence) { _ in if popup == .workout { popup = nil } }
        .onChange(of: loggingWeight) { if !$0 { weightReturnFocused = true; resolveWidgetDestination() } }
        .onChange(of: popup) { value in popupTitleFocused = value != nil; if value == nil { resolveWidgetDestination() } }
        .onChange(of: route) { value in if value == nil { resolveWidgetDestination() } }
        .confirmationDialog("Discard this workout’s set progress?", isPresented: $discardWorkout, titleVisibility: .visible) {
            Button("Discard progress", role: .destructive) { model.perform { try $0.discardWorkoutProgress(session: next.session, day: workoutDay) } }
            Button("Keep progress", role: .cancel) {}
        } message: { Text("Clears its set counts and timer. No workout is logged and points and muscles stay unchanged.") }
        .sheet(item: sheetRoute, onDismiss: resolveWidgetDestination) { destination in toolSheet(destination) }
        .sheet(isPresented: $addingTask, onDismiss: resolveWidgetDestination) { TaskEditor(model: model) }
        .fullScreenCover(item: $guidedWorkoutTarget, onDismiss: resolveWidgetDestination) { target in GuidedWorkoutView(model: model, session: target.session, scheduledDay: target.day) }
        .sheet(item: $workoutReview, onDismiss: resolveWidgetDestination) { target in
            NavigationStack { WorkoutLogSheet(model: model, session: target.session, scheduledDay: target.day, completesRemainingExercises: target.completeRemaining) }
        }
    }

    private func resolveWidgetDestination() {
        guard let destination = model.widgetDestination else { return }
        if destination == .workoutResume && guidedWorkoutTarget != nil { model.widgetDestination = nil; return }
        // Navigation requests wait for the person to finish an editor, review or active timer.
        guard route == nil, !loggingWeight, !addingTask, guidedWorkoutTarget == nil, workoutReview == nil else { return }
        model.widgetDestination = nil; actionsOpen = false; popup = nil
        switch destination {
        case .progress: popup = .progress
        case .body: route = .health
        case .water: popup = .water
        case .workoutResume:
            if let guided = model.state.guidedWorkout {
                guidedWorkoutTarget = GuidedWorkoutTarget(session: guided.session, day: guided.scheduledDay)
            } else { popup = .workout }
        }
    }

    private func usesSheet(_ destination: DashboardRoute) -> Bool {
        [.tasks, .health, .insights].contains(destination)
    }

    private var sheetRoute: Binding<DashboardRoute?> {
        Binding(get: { route.flatMap { usesSheet($0) ? $0 : nil } }, set: { route = $0 })
    }

    private func centeredDestination(_ destination: DashboardRoute, size: CGSize) -> some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea().onTapGesture { route = nil }.accessibilityHidden(true)
            toolSheet(destination)
                .frame(width: min(420, size.width - 32), height: min(destination == .archive ? CGFloat(380 + min(3, model.state.history.count) * 95) : 620, size.height - 32))
                .clipShape(Rectangle()).overlay(Rectangle().stroke(GoofyTheme.ink))
                .accessibilityAddTraits(.isModal).accessibilityAction(.escape) { route = nil }
        }
    }

    private func toolSheet(_ destination: DashboardRoute) -> some View {
        NavigationStack {
            destinationView(destination)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { route = nil }.accessibilityIdentifier("dashboardToolDone") } }
        }.environment(\.dismissDashboard, { route = nil }).preferredColorScheme(.light).tint(GoofyTheme.accent)
    }

    @ViewBuilder private func content(side: CGFloat, panelHeight: CGFloat?, detailHeight: CGFloat) -> some View {
        VStack(spacing: 12) {
            DayProgressPanel(model: model, height: panelHeight, onOpenTools: { actionsOpen = false; popup = .settings }, onOpenProgress: { actionsOpen = false; popup = .progress }, showFitness: model.state.fitnessVisible)
            nextWorkoutLine
            HStack(alignment: .top, spacing: 10) {
                priorityPager.frame(width: side, height: typeSize.isAccessibilitySize ? max(900, side + 12 + detailHeight) : side + 12 + detailHeight)
                VStack(spacing: 12) {
                    Button { bodyBack.toggle() } label: {
                        BodyFigureView(side: bodyBack ? .back : .front, recoveries: model.allRecoveries, selectedMuscle: .constant(nil), isInteractive: false)
                            .allowsHitTesting(false).accessibilityHidden(true)
                            .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.line)).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(GoofyTheme.ink)
                        .highPriorityGesture(LongPressGesture(minimumDuration: 0.55).exclusively(before: TapGesture()).onEnded { value in
                            switch value {
                            case .first(let recognized): if recognized { actionsOpen = false; route = .health }
                            case .second: bodyBack.toggle()
                            }
                        })
                        .accessibilityLabel("Body, \(bodyBack ? "back" : "front") view")
                        .accessibilityHint("Tap to rotate. Hold for full body details.")
                        .accessibilityAction(named: Text("Rotate body")) { bodyBack.toggle() }
                        .accessibilityAction(named: Text("Body details")) { route = .health }
                        .accessibilityIdentifier("dashboard-health")
                        .frame(height: side)
                    homeWaterMeter.opacity(actionsOpen ? 0 : 1).allowsHitTesting(!actionsOpen).accessibilityHidden(actionsOpen).frame(height: typeSize.isAccessibilitySize ? max(200, detailHeight - 76) : max(68, detailHeight - 76))
                    Color.clear.frame(height: 64).accessibilityHidden(true)
                }
            }

        }
    }

    private func logHomeWater() {
        guard waterAmount < 4_500 else { return }
        if model.perform({ try $0.logWater() }) { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    private func openWaterDetails() { actionsOpen = false; popup = .water }

    private var homeWaterMeter: some View {
        let bottle = min(3, waterAmount / 1_500 + 1)
        return VStack(spacing: 4) {
            Button(action: logHomeWater) {
                ZStack {
                    Image(systemName: "drop.fill").font(.system(size: 32)).foregroundStyle(GoofyTheme.water)
                    Text("\(bottle)").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(.white).offset(y: 4)
                }.frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .highPriorityGesture(LongPressGesture(minimumDuration: 0.55).exclusively(before: TapGesture()).onEnded { value in
                    switch value {
                    case .first(let recognized): if recognized { openWaterDetails() }
                    case .second: logHomeWater()
                    }
                })
                .accessibilityIdentifier("dashboardWaterMeter")
                .accessibilityLabel("Water, \(waterAmount) millilitres today")
                .accessibilityValue("Bottle \(bottle) of 3")
                .accessibilityHint(waterAmount >= 4_500 ? "Daily limit reached. Hold for details, or use the Water details action." : "Tap to log 150 millilitres. Hold for details, or use the Water details action.")
                .accessibilityAction(named: Text("Water details")) { openWaterDetails() }
            Text(GoofyStore.formatWaterLiters(waterAmount)).font(.caption2.monospaced()).multilineTextAlignment(.center)
            Text("Hold for details").font(.caption2).foregroundStyle(GoofyTheme.ink.opacity(0.85)).multilineTextAlignment(.center)
        }.foregroundStyle(GoofyTheme.ink).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func centeredPopup(_ popup: DashboardPopup, size: CGSize) -> some View {
        let width = min(420, size.width - 32)
        let maximumHeight = max(100, size.height - 32)
        let title = popup == .settings ? "Settings" : popup == .progress ? "Progress" : popup == .water ? "Water" : next.session.title
        return ZStack {
            Color.black.opacity(0.28).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { self.popup = nil }.accessibilityHidden(true)
            if popup != .water {
                ViewThatFits(in: .vertical) {
                    popupPanel(popup, title: title) { popupContent(popup, width: width - 32) }
                        .frame(width: width).fixedSize(horizontal: false, vertical: true)
                    popupPanel(popup, title: title) { ScrollView { popupContent(popup, width: width - 32) } }
                        .frame(width: width, height: maximumHeight)
                }.frame(width: width, height: maximumHeight)
            } else {
                popupPanel(popup, title: title) {
                    popupContent(popup, width: width - 32).frame(maxWidth: .infinity, maxHeight: .infinity)
                }.frame(width: width, height: min(maximumHeight, typeSize.isAccessibilitySize ? width * 1.5 : width))
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func popupPanel<Content: View>(_ popup: DashboardPopup, title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(title).font(.headline).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).accessibilityFocused($popupTitleFocused)
                Spacer(minLength: 0)
                if popup == .workout {
                    Button("Undo") {
                        guard canTrackWorkout else { return }
                        model.perform { try $0.undoWorkoutExercise(session: next.session, day: workoutDay) }
                    }.font(.caption).frame(minWidth: 44, minHeight: 44).disabled(undoExercise == nil || !canTrackWorkout)
                        .accessibilityIdentifier("undoWorkoutExercise")
                        .accessibilityHint(undoExercise.flatMap { id in next.session.exercises.first { $0.id == id }?.title }.map { "Undo the last change to \($0)" } ?? "No exercise changes to undo")
                }
                Button { self.popup = nil } label: { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Close \(title)")
                    .accessibilityIdentifier(popup == .workout ? "workoutPrescriptionDone" : "dashboardPopupClose")
            }.padding(.leading, 16).padding(.trailing, 6)
            Rectangle().fill(GoofyTheme.line).frame(height: 1)
            content()
        }.foregroundStyle(GoofyTheme.ink).background(GoofyTheme.paper)
            .overlay(Rectangle().stroke(GoofyTheme.ink, lineWidth: 1))
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityAction(.escape) { self.popup = nil }
    }

    @ViewBuilder private func popupContent(_ popup: DashboardPopup, width: CGFloat) -> some View {
        switch popup {
        case .settings:
            VStack(spacing: 0) {
                HStack {
                    Text("Fitness visibility").font(.subheadline)
                    Spacer()
                    Button {
                        model.perform { try $0.setFitnessVisible(!model.state.fitnessVisible) }
                    } label: {
                        Label(model.state.fitnessVisible ? "Shown" : "Hidden", systemImage: model.state.fitnessVisible ? "checkmark.square" : "square")
                            .font(.caption.weight(.medium)).frame(minHeight: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Show fitness progress")
                        .accessibilityValue(model.state.fitnessVisible ? "On" : "Off").accessibilityIdentifier("progressFitnessToggle")
                }
                ForEach([DashboardRoute.tasks, .insights, .health, .journal, .archive, .data]) { destination in
                    Button { self.popup = nil; route = destination } label: {
                        HStack { Text(destination.title); Spacer(); Image(systemName: "chevron.right").font(.caption) }
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 16).padding(.vertical, 8)
        case .progress:
            VStack(alignment: .leading, spacing: 14) {
                DayProgressPanel(model: model, showFitness: model.state.fitnessVisible)
                Text("Goal · 1,000 points").font(.caption)
                Button("Points and history") { self.popup = nil; route = .archive }.font(.subheadline).frame(minHeight: 44)
                if model.state.fitnessVisible { Text("Fitness goal · 189 workouts this year. Counts use local logs only.").font(.caption).foregroundStyle(GoofyTheme.muted) }
            }.padding(16)
        case .workout: workoutRows(width: width).padding(16)
        case .water:
            HStack(spacing: 12) {
                WaterHistoryView(model: model)
                WaterColumnView(model: model).frame(width: 62)
            }.padding(16)
        }
    }

    private func updateExercise(_ exercise: WorkoutExercise, action: WorkoutExerciseAction) {
        let now = Date()
        guard canTrackWorkout else { model.refresh(); return }
        model.perform { try $0.updateWorkoutExercise(session: next.session, day: workoutDay, exerciseID: exercise.id, action: action, now: now) }
    }

    private func workoutRows(width: CGFloat) -> some View {
        let allDone = WorkoutTracking.isComplete(state: model.state, session: next.session, day: workoutDay)
        let completed = WorkoutTracking.summaries(state: model.state, session: next.session, day: workoutDay).filter(\.isComplete).count
        let pending = next.session.exercises.filter {
            !WorkoutTracking.progress(state: model.state, session: next.session, day: workoutDay, exercise: $0).status.isComplete
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(workoutDateLabel(next.date, calendar: model.calendar, template: "yMMMd")).font(.caption.monospaced())
                Spacer(minLength: 4)
                if (!allDone || model.state.guidedWorkout != nil) && next.session.exercises.allSatisfy({ $0.plannedSets != nil }) {
                    Button(model.state.guidedWorkout == nil ? "Start" : "Resume") { popup = nil; guidedWorkoutTarget = GuidedWorkoutTarget(session: next.session, day: workoutDay) }
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(GoofyTheme.line.opacity(0.45))
                        .disabled(!canTrackWorkout)
                        .accessibilityLabel(model.state.guidedWorkout == nil ? "Start guided workout" : "Resume guided workout")
                        .accessibilityIdentifier("startGuidedWorkout")
                }
                if canTrackWorkout && (WorkoutTracking.hasProgress(state: model.state, session: next.session, day: workoutDay) || model.state.guidedWorkout != nil) {
                    Menu {
                        Button("Discard workout progress", role: .destructive) { discardWorkout = true }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                    .accessibilityLabel("Workout progress options").accessibilityIdentifier("workoutProgressOptions")
                }
            }.foregroundStyle(GoofyTheme.muted)
            if !canTrackWorkout {
                Text("Preview · Tracking unlocks on \(workoutDateLabel(next.date, calendar: model.calendar, template: "yMMMd")).").font(.caption).foregroundStyle(GoofyTheme.muted)
            }
            if allDone {
                VStack(alignment: .leading, spacing: 6) {
                    Text("All exercises complete").font(.headline)
                    Text("Undo restores an exercise. Review when you’re ready to log.").font(.caption).foregroundStyle(GoofyTheme.muted)
                }.frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            }
            VStack(spacing: 5) {
                ForEach(pending) { exercise in
                    let progress = WorkoutTracking.progress(state: model.state, session: next.session, day: workoutDay, exercise: exercise)
                    HStack(alignment: .center, spacing: 12) {
                        Text(exercise.title).font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        if let remaining = progress.remainingSets {
                            Button { updateExercise(exercise, action: .recordSet) } label: {
                                Text("\(remaining)").font(.headline.monospaced().weight(.regular))
                                    .frame(minWidth: 44, minHeight: 44).background(GoofyTheme.paper)
                                    .overlay(Rectangle().stroke(GoofyTheme.line))
                            }.buttonStyle(.plain).disabled(!canTrackWorkout)
                                .accessibilityIdentifier("workoutSets-\(exercise.id)")
                                .accessibilityLabel("\(exercise.title), \(remaining) \(remaining == 1 ? "set" : "sets") remaining")
                                .accessibilityValue("\(progress.status.completedSets) of \(exercise.plannedSets ?? 0) sets completed")
                                .accessibilityHint("Record one set")
                        } else {
                            Text("—").font(.headline.monospaced().weight(.regular)).frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("\(exercise.title), set target not specified")
                        }
                    }.padding(.horizontal, 12).padding(.vertical, 8)
                        .background(GoofyTheme.atlasSurface)
                        .overlay(Rectangle().stroke(GoofyTheme.line, lineWidth: 1))
                        .contentShape(Rectangle())
                        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                            if drag.translation.width > 60 && drag.translation.width > abs(drag.translation.height) * 1.4 { updateExercise(exercise, action: .complete) }
                        })
                        .accessibilityElement(children: .contain).accessibilityIdentifier("workoutExercise-\(exercise.id)")
                        .accessibilityLabel(exercise.title)
                        .accessibilityAction(named: Text("Complete exercise")) { updateExercise(exercise, action: .complete) }
                }
            }
            HStack(spacing: 8) {
                Text("\(completed)/\(next.session.exercises.count) complete").font(.caption2.monospaced()).foregroundStyle(GoofyTheme.muted)
                Spacer(minLength: 0)
                Button(allDone ? "Review & log" : "Complete all") {
                    workoutReview = WorkoutReviewTarget(session: next.session, day: workoutDay, completeRemaining: !allDone)
                }.font(.footnote.weight(.semibold)).frame(minHeight: 44).disabled(!canTrackWorkout)
                    .accessibilityIdentifier("completeAllWorkout")
                    .accessibilityHint("Opens confirmation. Remaining sets change only when you confirm.")
            }
        }.frame(width: width, alignment: .leading)
    }

    private var nextWorkoutLine: some View {
        Group {
            if hasExercises {
                Button { actionsOpen = false; popup = .workout } label: { workoutLine(showChevron: true) }
                    .buttonStyle(.plain).accessibilityIdentifier("workoutDetailsToggle")
                    .accessibilityHint("Opens exercise prescriptions")
            } else {
                workoutLine(showChevron: false).accessibilityIdentifier("nextWorkoutStatic")
            }
        }.frame(minHeight: 44).background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.line))
    }
    private func workoutLine(showChevron: Bool) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text(next.session.title).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    workoutDate(showChevron: showChevron)
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 8) {
                    Text(next.session.title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
                    Spacer(minLength: 0)
                    workoutDate(showChevron: showChevron)
                }
            }
        }.foregroundStyle(GoofyTheme.ink).padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }
    private func workoutDate(showChevron: Bool) -> some View {
        HStack(spacing: 6) {
            Text(next.isToday ? "Today" : workoutDateLabel(next.date, calendar: model.calendar, template: "EEEd"))
                .font(.caption.monospaced()).foregroundStyle(GoofyTheme.muted)
            if showChevron { Image(systemName: "chevron.right").font(.caption) }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private var missionActions: some View {
        VStack(alignment: .trailing, spacing: 10) {
            if actionsOpen {
                Button { actionsOpen = false; loggingWeight = true } label: { Label("Log weight", systemImage: "scalemass").padding(12).background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.ink)) }.buttonStyle(.plain).accessibilityIdentifier("dashboardLogWeight")
                Button { actionsOpen = false; addingTask = true } label: { Label("Add mission", systemImage: "plus").padding(12).background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.ink)) }
                    .buttonStyle(.plain).accessibilityIdentifier("dashboardAddButton")
            }
            HStack(spacing: 10) {
                if actionsOpen {
                    Button { actionsOpen = false; route = .insights } label: { Label("Use AI", systemImage: "sparkles").padding(12).background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.ink)) }
                        .buttonStyle(.plain).accessibilityIdentifier("dashboardAIButton")
                }
                Button { actionsOpen.toggle() } label: {
                    ZStack {
                        Rectangle().frame(width: 24, height: 1)
                        Rectangle().frame(width: 1, height: 24)
                    }.rotationEffect(.degrees(actionsOpen ? 45 : 0))
                        .foregroundStyle(GoofyTheme.paper).frame(width: 56, height: 56).background(GoofyTheme.ink).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Mission actions").accessibilityValue(actionsOpen ? "Expanded" : "Collapsed").accessibilityIdentifier("dashboardFAB").accessibilityFocused($weightReturnFocused)
            }
        }.foregroundStyle(GoofyTheme.ink)
    }

    private var priorityPager: some View {
        Group {
            if priorities.isEmpty {
                Button { route = .tasks } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("PRIORITY").font(.caption2.monospaced()).tracking(1.2).foregroundStyle(GoofyTheme.muted)
                        Spacer(minLength: 0)
                        Text(model.state.tasks.isEmpty ? "A clear page." : "No open priorities.").font(.title3.weight(.medium)).foregroundStyle(GoofyTheme.ink)
                        Text(model.state.tasks.isEmpty ? "Add your first task below." : "Your other tasks are still here.").font(.caption).foregroundStyle(GoofyTheme.muted)
                        if !model.state.tasks.isEmpty {
                            Text("\(model.state.tasks.filter { !$0.completed }.count) open · \(model.state.tasks.filter(\.completed).count) completed").font(.caption).foregroundStyle(GoofyTheme.muted)
                        }
                        Spacer(minLength: 0)
                        Label("All tasks", systemImage: "arrow.up.right").font(.subheadline.weight(.semibold)).foregroundStyle(GoofyTheme.ink)
                    }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.line)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("allTasksCard")
            } else {
                TabView(selection: $selectedPriority) {
                    ForEach(Array(priorities.enumerated()), id: \.element.id) { index, task in
                        Button { route = .tasks } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("PRIORITY").font(.caption2.monospaced()).tracking(1.1)
                                    Spacer(minLength: 0)
                                    Text("\(index + 1) / \(priorities.count)").font(.caption2.monospaced())
                                }.foregroundStyle(GoofyTheme.muted)
                                Text(task.title).font(.headline).foregroundStyle(GoofyTheme.ink).lineLimit(2)
                                Text("\(model.progress(task))%")
                                    .font(.system(size: 34, weight: .regular, design: .monospaced)).foregroundStyle(GoofyTheme.ink)
                                RectangleProgress(fraction: Double(model.progress(task)) / 100, height: 3)
                                if !task.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text(task.notes).font(.caption).foregroundStyle(GoofyTheme.muted).lineLimit(2)
                                }
                                prioritySteps(task)
                                Spacer(minLength: 0)
                                HStack { Text("All tasks"); Spacer(); Image(systemName: "arrow.up.right") }.font(.caption.weight(.medium)).foregroundStyle(GoofyTheme.ink)
                            }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                .background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.line)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("priorityTaskCard")
                        .accessibilityLabel(priorityAccessibilityLabel(task, index: index))
                        .tag(Optional(task.id))
                    }
                }.tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
    }

    private func priorityAccessibilityLabel(_ task: TrackerTask, index: Int) -> String {
        let steps = model.state.tasks.filter { $0.parentID == task.id }.prefix(3)
            .map { "\($0.completed ? "Complete" : "Open"): \($0.title)" }.joined(separator: ". ")
        return "Priority \(index + 1) of \(priorities.count): \(task.title). \(model.progress(task)) percent. \(String(task.notes.prefix(240))). \(steps). Open all tasks."
    }

    @ViewBuilder private func prioritySteps(_ task: TrackerTask) -> some View {
        let children = model.state.tasks.filter { $0.parentID == task.id }
        if !children.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(children.prefix(3))) { child in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: child.completed ? "checkmark.square.fill" : "square").accessibilityHidden(true)
                        Text(child.title).lineLimit(2)
                    }.font(.caption).foregroundStyle(child.completed ? GoofyTheme.muted : GoofyTheme.ink)
                }
                if children.count > 3 { Text("+\(children.count - 3) more steps").font(.caption2).foregroundStyle(GoofyTheme.muted) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func destinationView(_ destination: DashboardRoute) -> some View {
        switch destination {
        case .tasks: TasksScreen(model: model)
        case .health: HealthScreen(model: model)
        case .journal: JournalScreen(model: model)
        case .archive: ArchiveScreen(model: model)
        case .data: AboutScreen(model: model)
        case .insights: GoofyInsightsView(model: model)
        case .tools: DashboardToolsScreen(model: model)
        }
    }
}

private struct RectangleProgress: View {
    let fraction: Double
    let height: CGFloat
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(GoofyTheme.trackBg)
                Rectangle().fill(GoofyTheme.ink).frame(width: geometry.size.width * min(1, max(0, fraction)))
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}

private struct DashboardToolsScreen: View {
    @ObservedObject var model: GoofyModel
    var body: some View {
        List {
            Section("Plan") {
                NavigationLink { TasksScreen(model: model) } label: { Label("All tasks", systemImage: "checklist") }
                NavigationLink { GoofyInsightsView(model: model) } label: { Label("On-device AI", systemImage: "sparkles") }
            }
            Section("Daily tools") {
                NavigationLink { HealthScreen(model: model) } label: { Label("Body and recovery", systemImage: "figure.stand") }
                NavigationLink { JournalScreen(model: model) } label: { Label("Habits and reflection", systemImage: "book.closed") }
                NavigationLink { ArchiveScreen(model: model) } label: { Label("Archive", systemImage: "clock.arrow.circlepath") }
            }
            Section { NavigationLink { AboutScreen(model: model) } label: { Label("About, data and export", systemImage: "square.and.arrow.up") } }
        }.listStyle(.plain).scrollContentBackground(.hidden).background(GoofyTheme.paper).navigationTitle("Tools")
    }
}

private struct HydrationBackground: View {
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                GoofyTheme.paper
                Rectangle().fill(Color(red: 0.28, green: 0.58, blue: 0.94).opacity(0.4))
                    .frame(height: geometry.size.height * min(1, max(0, fraction)))
                    .overlay(alignment: .top) { Rectangle().fill(GoofyTheme.water.opacity(0.3)).frame(height: fraction > 0 ? 1 : 0) }
            }.animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: fraction)
        }.accessibilityHidden(true)
    }
}

private struct WaterHistoryView: View {
    @ObservedObject var model: GoofyModel
    @State private var range = "Week"
    private var calendar: Calendar { model.calendar }
    private var days: [(Date, Int)] {
        let dates: [Date]
        if range == "Month", let start = calendar.dateInterval(of: .month, for: model.now)?.start,
           let dayRange = calendar.range(of: .day, in: .month, for: model.now) {
            dates = dayRange.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: start) }
        } else {
            dates = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: model.now) }
        }
        return dates.map { ($0, model.state.waterML[GoofyStore.dayKey($0, calendar: calendar)] ?? 0) }
    }
    private var title: String { range == "Month" ? workoutDateLabel(model.now, calendar: calendar, template: "yMMMM") : "Last 7 days" }
    private func tick(_ date: Date) -> String {
        if range == "Week" { return workoutDateLabel(date, calendar: calendar, template: "EEEEE") }
        let day = calendar.component(.day, from: date)
        let last = calendar.range(of: .day, in: .month, for: model.now)?.count ?? 31
        return day == 1 || day == last || (day % 7 == 0 && last - day >= 4) ? "\(day)" : ""
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Water history", selection: $range) {
                Text("Week").tag("Week")
                Text("Month").tag("Month")
            }.pickerStyle(.segmented).accessibilityIdentifier("waterHistoryRange")
            Text(title).font(.caption.monospaced()).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("waterHistoryPeriod")
            Text("\(days.reduce(0) { $0 + $1.1 }) ml logged").font(.caption2.monospaced()).foregroundStyle(GoofyTheme.muted)
            GeometryReader { geometry in
                ZStack {
                    if days.allSatisfy({ $0.1 == 0 }) {
                        Text(range == "Month" ? "No water logged this month" : "No water logged this week").font(.caption).foregroundStyle(GoofyTheme.muted).multilineTextAlignment(.center).padding(.bottom, 20)
                    }
                    HStack(alignment: .bottom, spacing: range == "Month" ? 2 : 8) {
                        ForEach(Array(days.enumerated()), id: \.offset) { _, item in
                            VStack(spacing: 3) {
                                Spacer(minLength: 0)
                                Rectangle().fill(item.1 == 0 ? GoofyTheme.ink.opacity(0.1) : calendar.isDate(item.0, inSameDayAs: model.now) ? GoofyTheme.water : GoofyTheme.ink.opacity(0.24))
                                    .frame(height: item.1 == 0 ? 1 : max(2, (geometry.size.height - 16) * Double(item.1) / Double(max(150, days.map(\.1).max() ?? 150))))
                                Color.clear.frame(height: 11).overlay {
                                    Text(tick(item.0)).font(.system(size: 8, design: .monospaced)).foregroundStyle(GoofyTheme.muted).frame(width: 20)
                                }
                            }.frame(maxWidth: .infinity)
                                .accessibilityElement(children: .ignore)
                                .accessibilityIdentifier("waterHistoryDay-\(GoofyStore.dayKey(item.0, calendar: calendar))")
                                .accessibilityLabel(workoutDateLabel(item.0, calendar: calendar, template: "yMMMMEEEEd"))
                                .accessibilityValue("\(item.1) millilitres")
                        }
                    }
                }
            }
        }.padding(10).overlay(Rectangle().stroke(GoofyTheme.line))
    }
}
