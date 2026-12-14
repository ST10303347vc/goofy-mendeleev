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
    @State private var pageWidth: CGFloat = 1
    @State private var retainedPage: DashboardRoute?
    @GestureState(resetTransaction: Transaction(animation: .easeOut(duration: 0.22))) private var pageTranslation: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var addingTask = false
    @State private var selectedPriority: UUID?
    @State private var suppressTaskTapUntil = Date.distantPast
    @State private var actionsOpen = false
    @State private var bodyBack = false
    @State private var guidedWorkoutTarget: GuidedWorkoutTarget?
    @State private var discardWorkout = false
    @State private var workoutReview: WorkoutReviewTarget?
    @State private var popup: DashboardPopup?
    @AccessibilityFocusState private var popupTitleFocused: Bool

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
    private var homeTasks: [TrackerTask] {
        priorities + model.state.tasks.filter { !$0.completed && !$0.priority && $0.parentID == nil }
    }
    private var priorityIDs: [UUID] { homeTasks.map(\.id) }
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
                }.allowsHitTesting(popup == nil && route == nil).accessibilityHidden(popup != nil || route != nil)
                    .offset(x: -CGFloat(pageIndex) * geometry.size.width + pageTranslation)
                if let destination = displayedPage {
                    homeDestinationPage(destination)
                        .offset(x: CGFloat((destination == .tasks ? -1 : 1) - pageIndex) * geometry.size.width + pageTranslation)
                }
                if let popup { centeredPopup(popup, size: geometry.size) }
                if let route, !usesFullScreen(route), !usesSheet(route) { centeredDestination(route, size: geometry.size) }
            }.clipped()
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: pageIndex)
                .transaction { if reduceMotion { $0.animation = nil } }
                .onAppear { pageWidth = geometry.size.width }
                .onChange(of: geometry.size.width) { pageWidth = $0 }
        }
        .background { HydrationBackground(fraction: min(1, Double(waterAmount) / 4_500)).ignoresSafeArea() }
        .onAppear { if selectedPriority == nil { selectedPriority = priorityIDs.first }; resolveWidgetDestination() }
        .onChange(of: model.widgetRouteRevision) { _ in resolveWidgetDestination() }
        .onChange(of: priorityIDs) { ids in
            if selectedPriority.map({ !ids.contains($0) }) ?? true { selectedPriority = ids.first }
            if let firstPriority = priorities.first, !priorities.contains(where: { $0.id == selectedPriority }) {
                selectedPriority = firstPriority.id
            }
        }
        .onChange(of: workoutOccurrence) { _ in if popup == .workout { popup = nil } }
        .onChange(of: popup) { value in
            popupTitleFocused = value != nil
            if value != nil { retainedPage = nil } else { resolveWidgetDestination() }
        }
        .onChange(of: route) { value in
            if let value { retainedPage = usesFullScreen(value) ? value : nil }
            if value == nil { resolveWidgetDestination() }
        }
        .onChange(of: addingTask) { if $0 { retainedPage = nil } }
        .task(id: pageRetentionKey) {
            guard route == nil, pageTranslation == 0 else { return }
            if !reduceMotion { try? await Task.sleep(nanoseconds: 240_000_000) }
            guard !Task.isCancelled, route == nil, pageTranslation == 0 else { return }
            retainedPage = nil
        }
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
        guard route == nil, !addingTask, guidedWorkoutTarget == nil, workoutReview == nil else { return }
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
        destination == .insights
    }

    private func usesFullScreen(_ destination: DashboardRoute) -> Bool {
        destination == .tasks || destination == .health
    }

    private var pageIndex: Int { route == .tasks ? -1 : route == .health ? 1 : 0 }
    private var pageRetentionKey: String { "\(route?.rawValue ?? "home")-\(pageTranslation == 0)-\(retainedPage?.rawValue ?? "none")" }
    private var displayedPage: DashboardRoute? {
        if let route { return usesFullScreen(route) ? route : nil }
        guard popup == nil, !addingTask else { return nil }
        if pageTranslation != 0 { return pageTranslation > 0 ? .tasks : .health }
        return retainedPage
    }
    private var canActivateHomeControls: Bool { route == nil && pageTranslation == 0 && retainedPage == nil }
    private var canPanPages: Bool { popup == nil && route == nil && !actionsOpen }

    private func homeDestinationPage(_ destination: DashboardRoute) -> some View {
        toolSheet(destination)
            .id(destination.rawValue)
            .background(GoofyTheme.paper)
            .allowsHitTesting(route == destination)
            .accessibilityHidden(route != destination)
            .accessibilityAction(.escape) { route = nil }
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

    private func content(side: CGFloat, panelHeight: CGFloat?, detailHeight: CGFloat) -> some View {
        VStack(spacing: 12) {
            DayProgressPanel(model: model, height: panelHeight, onOpenTools: { guard canActivateHomeControls else { return }; actionsOpen = false; popup = .settings }, onOpenProgress: { guard canActivateHomeControls else { return }; actionsOpen = false; popup = .progress }, showFitness: model.state.fitnessVisible)
                .simultaneousGesture(homePageSwipe).accessibilityElement(children: .contain)
            nextWorkoutLine.simultaneousGesture(homePageSwipe)
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 0) {
                    priorityPager.fixedSize(horizontal: false, vertical: true)
                        .simultaneousGesture(homePageSwipe)
                    Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle()).gesture(homePageSwipe).accessibilityHidden(true)
                }.frame(width: side, height: typeSize.isAccessibilitySize ? max(900, side + 12 + detailHeight) : side + 12 + detailHeight)
                VStack(spacing: 12) {
                    homeBody.frame(height: side)
                    homeWaterMeter.opacity(actionsOpen ? 0 : 1).allowsHitTesting(!actionsOpen).accessibilityHidden(actionsOpen)
                        .frame(height: typeSize.isAccessibilitySize ? max(200, detailHeight - 76) : max(68, detailHeight - 76))
                    Color.clear.frame(height: 64).accessibilityHidden(true)
                }.contentShape(Rectangle()).simultaneousGesture(homePageSwipe)
                    .accessibilityElement(children: .contain)
            }
        }
    }

    private var homePageSwipe: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global)
            .updating($pageTranslation) { value, translation, transaction in
                let distance = value.translation
                guard abs(distance.width) > abs(distance.height) * 1.5,
                      canPanPages else { return }
                transaction.animation = nil
                translation = min(pageWidth, max(-pageWidth, distance.width))
            }
            .onChanged { value in
                let distance = value.translation
                guard canPanPages, abs(distance.width) > abs(distance.height) * 1.5 else { return }
                retainedPage = distance.width > 0 ? .tasks : .health
            }
            .onEnded { value in
                let distance = value.translation
                guard abs(distance.width) > abs(distance.height) * 1.5,
                      canPanPages else { return }
                let predicted = value.predictedEndTranslation.width
                guard abs(distance.width) > pageWidth * 0.28 || abs(predicted) > pageWidth * 0.5 else { return }
                let target = min(1, max(-1, pageIndex + (distance.width < 0 ? 1 : -1)))
                actionsOpen = false
                route = target == -1 ? .tasks : target == 1 ? .health : nil
            }
    }

    private func openHomePage(_ destination: DashboardRoute) {
        guard canActivateHomeControls else { return }
        actionsOpen = false
        retainedPage = destination
        route = destination
    }

    private var homeBody: some View {
        Button { rotateHomeBody() } label: {
            BodyFigureView(side: bodyBack ? .back : .front, recoveries: model.allRecoveries, selectedMuscle: .constant(nil), isInteractive: false, showsSideLabel: false)
                .allowsHitTesting(false).accessibilityHidden(true)
                .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(GoofyTheme.paper)
                .overlay(HomeBodyPanelBorder().stroke(GoofyTheme.line))
                .overlay { HomeBodySignalPod(label: bodyBack ? "BACK" : "FRONT").allowsHitTesting(false).accessibilityHidden(true) }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(GoofyTheme.ink)
            .highPriorityGesture(LongPressGesture(minimumDuration: 0.55).exclusively(before: TapGesture()).onEnded { value in
                switch value {
                case .first(let recognized): if recognized { openHomePage(.health) }
                case .second: rotateHomeBody()
                }
            })
            .accessibilityLabel("Body, \(bodyBack ? "back" : "front") view")
            .accessibilityHint("Tap to rotate. Hold for full body details. Swipe left for Body or right for Tasks.")
            .accessibilityAction(named: Text("Rotate body")) { rotateHomeBody() }
            .accessibilityAction(named: Text("Body details")) { openHomePage(.health) }
            .accessibilityIdentifier("dashboard-health")
    }

    private func rotateHomeBody() {
        guard canActivateHomeControls else { return }
        bodyBack.toggle()
    }

    private func logHomeWater() {
        guard canActivateHomeControls else { return }
        guard waterAmount < 4_500 else { return }
        if model.perform({ try $0.logWater() }) { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    private func openWaterDetails() { guard canActivateHomeControls else { return }; actionsOpen = false; popup = .water }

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
                Button { guard canActivateHomeControls else { return }; actionsOpen = false; popup = .workout } label: { workoutLine(showChevron: true) }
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
                }.buttonStyle(.plain).accessibilityLabel("Mission actions").accessibilityValue(actionsOpen ? "Expanded" : "Collapsed").accessibilityIdentifier("dashboardFAB")
            }
        }.foregroundStyle(GoofyTheme.ink)
    }

    private var priorityPager: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let task = homeTasks.first(where: { $0.id == selectedPriority }) ?? homeTasks.first {
                let index = homeTasks.firstIndex(where: { $0.id == task.id }) ?? 0
                let currentStep = model.state.tasks.first { $0.parentID == task.id && !$0.completed }
                HStack {
                    Text(task.priority ? "PRIORITY" : "TASK").font(.caption.monospaced()).foregroundStyle(GoofyTheme.muted)
                    Spacer(minLength: 0)
                    Text("\(index + 1)").font(.caption.monospacedDigit())
                        .accessibilityLabel("Task \(index + 1) of \(homeTasks.count)")
                        .accessibilityIdentifier("priorityCurrentNumber")
                }
                Group {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            taskPreviewText(task, currentStep: currentStep)
                            taskPreviewProgress(task)
                        }
                    } else {
                        HStack(alignment: .top, spacing: 12) {
                            taskPreviewText(task, currentStep: currentStep)
                            Spacer(minLength: 0)
                            taskPreviewProgress(task)
                        }
                    }
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .contain).accessibilityIdentifier("priorityTaskSummary")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("A clear page.").font(.headline)
                    Text("Add a task below, or open all tasks.").font(.subheadline).foregroundStyle(GoofyTheme.muted)
                }.frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            }
        }.foregroundStyle(GoofyTheme.ink).padding(14)
            .background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.line))
            .contentShape(Rectangle()).onTapGesture { if Date() >= suppressTaskTapUntil { openHomePage(.tasks) } }
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isButton)
            .accessibilityIdentifier((homeTasks.first(where: { $0.id == selectedPriority }) ?? homeTasks.first)?.priority == true ? "priorityTaskCard" : "allTasksCard")
            .accessibilityLabel(currentTaskAccessibilityLabel)
            .accessibilityHint("Swipe up for the next task or down for the previous task. Tap to open Tasks. Swipe horizontally to change page.")
            .accessibilityAction { openHomePage(.tasks) }
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: browseTask(1)
                case .decrement: browseTask(-1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: Text("Next task")) { browseTask(1) }
            .accessibilityAction(named: Text("Previous task")) { browseTask(-1) }
            .highPriorityGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global).onEnded { drag in
                let distance = drag.translation
                guard canActivateHomeControls, abs(distance.height) > 32,
                      abs(distance.height) > abs(distance.width) * 1.5 else { return }
                suppressTaskTapUntil = Date().addingTimeInterval(0.3)
                browseTask(distance.height < 0 ? 1 : -1)
            })

    }

    private func taskPreviewText(_ task: TrackerTask, currentStep: TrackerTask?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .accessibilityIdentifier("priorityTaskTitle")
            if let currentStep {
                Text(currentStep.title).font(.caption).foregroundStyle(GoofyTheme.muted)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .accessibilityLabel("Next step: \(currentStep.title)")
                    .accessibilityIdentifier("priorityCurrentSubtask")
            }
        }
    }

    private func taskPreviewProgress(_ task: TrackerTask) -> some View {
        Text("\(model.progress(task))%").font(.subheadline.monospacedDigit())
            .accessibilityIdentifier("priorityTaskProgress")
    }

    private var currentTaskAccessibilityLabel: String {
        guard let task = homeTasks.first(where: { $0.id == selectedPriority }) ?? homeTasks.first else { return "All tasks. A clear page." }
        let index = homeTasks.firstIndex { $0.id == task.id } ?? 0
        return priorityAccessibilityLabel(task, index: index)
    }

    private func browseTask(_ offset: Int) {
        guard !homeTasks.isEmpty else { return }
        let index = homeTasks.firstIndex { $0.id == selectedPriority } ?? 0
        selectedPriority = homeTasks[min(homeTasks.count - 1, max(0, index + offset))].id
    }

    private func priorityAccessibilityLabel(_ task: TrackerTask, index: Int) -> String {
        let steps = model.state.tasks.filter { $0.parentID == task.id }.prefix(3)
            .map { "\($0.completed ? "Complete" : "Open"): \($0.title)" }.joined(separator: ". ")
        return "\(task.priority ? "Priority" : "Task") \(index + 1) of \(homeTasks.count): \(task.title). \(model.progress(task)) percent. \(String(task.notes.prefix(240))). \(steps). Open all tasks."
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

/// The signal passes through a real gap in the panel's trailing border.
private enum HomeBodyPort {
    static let bottomInset: CGFloat = 14
    static let halfHeight: CGFloat = 5
    static let trailingGutter: CGFloat = 12
}

private struct HomeBodyPanelBorder: Shape {
    func path(in rect: CGRect) -> Path {
        let portY = rect.maxY - HomeBodyPort.bottomInset
        let top = portY - HomeBodyPort.halfHeight
        let bottom = portY + HomeBodyPort.halfHeight
        let edge = rect.maxX + HomeBodyPort.trailingGutter
        return Path { path in
            path.move(to: CGPoint(x: edge, y: top))
            path.addLine(to: CGPoint(x: rect.maxX, y: top))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
            path.addLine(to: CGPoint(x: edge, y: bottom))
        }
    }
}

private struct HomeBodySignalPod: View {
    let label: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let podWidth = max(58, width - 16)
            let y = geometry.size.height - HomeBodyPort.bottomInset
            let edge = width + HomeBodyPort.trailingGutter
            let inlet = (width + podWidth) / 2
            let travel = edge - inlet + 8
            ZStack(alignment: .topLeading) {
                Rectangle().fill(GoofyTheme.atlasEdge)
                    .frame(width: edge - inlet, height: 4)
                    .position(x: (inlet + edge) / 2, y: y)
                Text(label).font(.caption2.weight(.bold)).tracking(0.8)
                    .dynamicTypeSize(...DynamicTypeSize.large).lineLimit(1)
                    .foregroundStyle(GoofyTheme.ink)
                    .padding(.vertical, 3)
                    .frame(width: podWidth)
                    .background(GoofyTheme.atlasSkin)
                    .overlay(Rectangle().strokeBorder(GoofyTheme.atlasEdge))
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(GoofyTheme.soft).frame(width: 10)
                    }
                    .position(x: width / 2, y: y)
                TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion)) { context in
                    let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                    let x = reduceMotion ? inlet - 5 : edge - CGFloat(phase) * travel
                    Rectangle().fill(GoofyTheme.paper)
                        .frame(width: 5, height: 2)
                        .position(x: x, y: y)
                }
            }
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
    @Environment(\.dismissDashboard) private var dismissDashboard
    @State private var showingBody = false
    var body: some View {
        List {
            Section("Plan") {
                NavigationLink { TasksScreen(model: model) } label: { Label("All tasks", systemImage: "checklist") }
                NavigationLink { GoofyInsightsView(model: model) } label: { Label("On-device AI", systemImage: "sparkles") }
            }
            Section("Daily tools") {
                Button { showingBody = true } label: { Label("Body and recovery", systemImage: "figure.stand") }
                NavigationLink { JournalScreen(model: model) } label: { Label("Habits and reflection", systemImage: "book.closed") }
                NavigationLink { ArchiveScreen(model: model) } label: { Label("Archive", systemImage: "clock.arrow.circlepath") }
            }
            Section { NavigationLink { AboutScreen(model: model) } label: { Label("About, data and export", systemImage: "square.and.arrow.up") } }
        }.listStyle(.plain).scrollContentBackground(.hidden).background(GoofyTheme.paper).navigationTitle("Tools")
            .fullScreenCover(isPresented: $showingBody) {
                NavigationStack { HealthScreen(model: model) }.environment(\.dismissDashboard, { showingBody = false; dismissDashboard?() })
            }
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
