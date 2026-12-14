import SwiftUI
import Combine
import GoofyCore
import UniformTypeIdentifiers
import UIKit

@main struct GoofyNativeApp: App {
    @StateObject private var model = GoofyModel.shared
    @Environment(\.scenePhase) private var scenePhase
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    init() {
        let lineColor = UIColor(red: 222/255, green: 222/255, blue: 222/255, alpha: 1) // #DEDEDE
        let inkColor = UIColor(red: 17/255, green: 17/255, blue: 17/255, alpha: 1)   // #111111
        let unselectedColor = UIColor(red: 118/255, green: 118/255, blue: 118/255, alpha: 1) // #767676

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = .white
        tabAppearance.shadowColor = lineColor

        let stacked = tabAppearance.stackedLayoutAppearance
        stacked.selected.iconColor = inkColor
        stacked.selected.titleTextAttributes = [.foregroundColor: inkColor]
        stacked.normal.iconColor = unselectedColor
        stacked.normal.titleTextAttributes = [.foregroundColor: unselectedColor]

        let inline = tabAppearance.inlineLayoutAppearance
        inline.selected.iconColor = inkColor
        inline.selected.titleTextAttributes = [.foregroundColor: inkColor]
        inline.normal.iconColor = unselectedColor
        inline.normal.titleTextAttributes = [.foregroundColor: unselectedColor]

        let compact = tabAppearance.compactInlineLayoutAppearance
        compact.selected.iconColor = inkColor
        compact.selected.titleTextAttributes = [.foregroundColor: inkColor]
        compact.normal.iconColor = unselectedColor
        compact.normal.titleTextAttributes = [.foregroundColor: unselectedColor]

        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = .white
        navAppearance.shadowColor = lineColor
        navAppearance.titleTextAttributes = [.foregroundColor: inkColor]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: inkColor]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let loadError = model.loadError {
                    DataRecoveryView(model: model, error: loadError)
                } else {
                    TodayScreen(model: model)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if model.store?.isClockBehind(now: model.now) == true {
                    Text("Device date is before your saved tracker day. Records remain readable. Changes are paused until the date is corrected.")
                        .font(.footnote).padding(10).frame(maxWidth: .infinity).background(GoofyTheme.daySurface).accessibilityIdentifier("clockRollbackBanner")
                }
            }
            .preferredColorScheme(.light)
            .tint(GoofyTheme.accent)
            .alert("Could not save", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "Please try again.") }
            .onChange(of: scenePhase) { phase in model.handleSceneActivity(phase == .active) }
            .onOpenURL { model.openWidgetURL($0) }
            .onReceive(timer) { _ in if scenePhase == .active { model.refresh() } }
        }
    }
}

@MainActor final class GoofyModel: ObservableObject {
    static let shared = GoofyModel()
    private let widgetPublisher = WidgetSnapshotPublisher()
    @Published var widgetDestination: GoofyWidgetDestination?
    @Published private(set) var widgetRouteRevision = 0
    var isUITesting: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-goofy-ui-testing")
        #else
        return false
        #endif
    }
    @Published private(set) var state = TrackerState()
    @Published private(set) var now = Date()
    @Published var error: String?
    @Published var loadError: String?
    private(set) var store: GoofyStore?
    private(set) var fileURL: URL?
    init() { load() }
    func load() {
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            var file = support.appendingPathComponent("Goofy iPhone", isDirectory: true).appendingPathComponent("tracker-v1.json")
            #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-goofy-ui-testing") {
                guard arguments.indices.contains(index + 1), let token = UUID(uuidString: arguments[index + 1]) else { throw TrackerError.invalidData }
                let caches = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                file = caches.appendingPathComponent("Goofy UI Tests").appendingPathComponent(token.uuidString).appendingPathComponent("tracker.json")
            }
            #endif
            fileURL = file
            let store = try GoofyStore(fileURL: file)
            #if DEBUG
            if isUITesting, arguments.contains("-goofy-weight-fixture"), store.state.weightEntries.isEmpty {
                for (offset, kg) in [(-20, 80.0), (-12, 80.6), (-6, 80.2), (-3, 81.0), (0, 80.7)] {
                    let date = Calendar.current.date(byAdding: .day, value: offset, to: Date())!
                    try store.saveWeight(day: store.dayKey(date), value: kg, unit: .kg)
                }
                try store.setWeightTarget(82, unit: .kg)
                try store.setFitnessVisible(false)
            }
            #endif
            self.store = store; state = store.state; now = Date(); loadError = nil
            reconcileGuidedAfterLaunch()
            synchronizeSurfaces(forceSnapshot: true)
        } catch { loadError = error.localizedDescription; store = nil; synchronizeSurfaces(forceSnapshot: true) }
    }
    @discardableResult func perform(_ action: (GoofyStore) throws -> Void) -> Bool {
        guard let store else { return false }
        do { try action(store); state = store.state; now = Date(); synchronizeSurfaces(); return true }
        catch { self.error = error.localizedDescription; return false }
    }
    func refresh() {
        now = Date()
        if let store, error == nil, !store.isClockBehind(now: now) { perform { try $0.refresh(now: now) } }
        else { synchronizeSurfaces() }
    }
    private func reconcileGuidedAfterLaunch() {
        guard let store, var guided = store.state.guidedWorkout, !store.isClockBehind() else { return }
        let date = Date()
        if state.liveActivityEnabled, guided.restDeadline != nil { guided.reconcileBackgroundRest(now: date) }
        else { guided.isPaused = true; guided.restDeadline = nil }
        if guided != store.state.guidedWorkout {
            do { try store.saveGuidedWorkout(guided, now: date); state = store.state }
            catch { self.error = error.localizedDescription }
        }
    }
    func handleSceneActivity(_ active: Bool) {
        let date = Date(); now = date
        if let store, var guided = store.state.guidedWorkout, !store.isClockBehind(now: date) {
            if active {
                guided.reconcileBackgroundRest(now: date)
                if guided.restDeadline == nil { guided.isPaused = true }
            } else {
                guided.prepareForBackground(allowRest: state.liveActivityEnabled && WorkoutActivityCoordinator.isAvailable, now: date)
            }
            if guided != store.state.guidedWorkout {
                do { try store.saveGuidedWorkout(guided, now: date); state = store.state }
                catch { self.error = error.localizedDescription }
            }
        }
        if active { refresh() }
        synchronizeSurfaces(appIsActive: active)
    }
    func synchronizeSurfaces(appIsActive: Bool? = nil, forceSnapshot: Bool = false) {
        guard !isUITesting else { return }
        widgetPublisher.publish(model: self, force: forceSnapshot)
        WorkoutActivityCoordinator.shared.synchronize(guided: store == nil ? nil : state.guidedWorkout,
            appIsActive: appIsActive ?? (UIApplication.shared.applicationState == .active),
            enabled: state.liveActivityEnabled && store != nil, restAlertsEnabled: state.restAlertsEnabled, now: now)
    }
    func openWidgetURL(_ url: URL) {
        guard let destination = GoofyWidgetLink.destination(for: url) else { return }
        widgetDestination = destination; widgetRouteRevision += 1
    }
    @available(iOS 17.0, *) func performWidgetWaterAction(_ action: WidgetWaterAction) throws {
        guard !isUITesting, UIApplication.shared.isProtectedDataAvailable else { throw WidgetWaterIntentError.openApp }
        if store == nil { load() }
        guard let store, loadError == nil else { throw WidgetWaterIntentError.unavailable }
        let date = Date()
        if action == .add { try store.logWater(now: date) } else { try store.undoWater(now: date) }
        state = store.state; now = date
        synchronizeSurfaces(forceSnapshot: true)
    }
    var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: state.calendarTimeZoneIdentifier ?? TimeZone.current.identifier) ?? .current
        return value
    }
    var retentionWarning: String {
        store?.hasRecoveryCopies == true ? " Internal recovery copies may retain earlier text. Use Erase recovery copies or Erase all data to remove them. External exports are not changed." : " External exports are not changed."
    }
    func restoreBackup(_ data: Data) {
        do {
            if let store { try store.restoreData(data) }
            else if let fileURL { try GoofyStore.recoverData(data, at: fileURL) }
            else { throw TrackerError.invalidData }
            load()
        } catch { self.error = error.localizedDescription }
    }
    func eraseAll() {
        do {
            if let store { try store.eraseAllData() }
            else if let fileURL { try GoofyStore.eraseUnreadableData(at: fileURL) }
            else { throw TrackerError.invalidData }
            error = nil; load()
        } catch { self.error = error.localizedDescription }
    }
    var today: String { store?.dayKey(now) ?? GoofyStore.dayKey(now) }
    func children(_ id: UUID? = nil) -> [TrackerTask] { state.tasks.filter { $0.parentID == id } }
    func progress(_ task: TrackerTask) -> Int { store?.progress(for: task) ?? 0 }
    func streak(_ habit: BuildHabit) -> Int { store?.habitStreak(habit, now: now) ?? 0 }

    var yearProgress: Double { GoofyStore.yearProgress(now: now, calendar: calendar) }
    var dayProgress: Double { GoofyStore.dayProgress(now: now, calendar: calendar) }
    var personalProgress: Double { GoofyStore.personalProgress(points: state.points) }

    func recovery(for muscle: MuscleGroup) -> MuscleRecovery {
        store?.muscleRecovery(for: muscle, now: now) ?? MuscleRecovery(
            muscle: muscle, state: .ready, stateLabel: "No training log", percent: 0,
            hoursSince: nil, hoursRemaining: 0, targetHours: muscle.baseRecoveryHours,
            etaLabel: "No estimate yet", trainedToday: false
        )
    }

    var allRecoveries: [MuscleGroup: MuscleRecovery] {
        store?.allMuscleRecoveries(now: now) ?? Dictionary(uniqueKeysWithValues: MuscleGroup.allCases.map { ($0, recovery(for: $0)) })
    }
}

/// Classic White ("light original") tokens matching apps/web-legacy/race.css, styles.css, and body-map.css.
enum GoofyTheme {
    static let paper = Color(red: 1.0, green: 1.0, blue: 1.0)                             // #FFFFFF
    static let ink = Color(red: 17/255, green: 17/255, blue: 17/255)                      // #111111
    static let soft = Color(red: 50/255, green: 50/255, blue: 50/255)                     // #323232
    static let muted = Color(red: 88/255, green: 88/255, blue: 88/255)                    // #585858
    static let accent = Color(red: 38/255, green: 38/255, blue: 38/255)                   // #262626
    static let indigo = accent
    static let line = Color(red: 222/255, green: 222/255, blue: 222/255)                  // #DEDEDE
    static let lineHover = Color(red: 170/255, green: 170/255, blue: 170/255)             // #AAAAAA
    static let daySurface = Color(red: 233/255, green: 233/255, blue: 233/255)            // #E9E9E9
    static let dayEdge = Color(red: 191/255, green: 191/255, blue: 191/255)               // #BFBFBF
    static let timeFill = Color(red: 81/255, green: 81/255, blue: 81/255)                 // #515151
    static let trackBg = ink.opacity(0.12)
    static let water = Color(red: 37/255, green: 111/255, blue: 178/255)                  // #256FB2
    static let gold = Color(red: 229/255, green: 181/255, blue: 0/255)                    // #E5B500
    static let danger = Color(red: 156/255, green: 62/255, blue: 55/255)                  // #9C3E37
    static let success = Color(red: 22/255, green: 111/255, blue: 73/255)                 // #166F49

    static let atlasSurface = Color(red: 250/255, green: 250/255, blue: 250/255)          // #FAFAFA
    static let atlasSkin = Color(red: 238/255, green: 239/255, blue: 240/255)             // #EEEFF0
    static let atlasMuscle = Color(red: 220/255, green: 222/255, blue: 224/255)           // #DCDEE0
    static let atlasEdge = Color(red: 162/255, green: 166/255, blue: 169/255)             // #A2A6A9
    static let atlasDetail = Color(red: 176/255, green: 180/255, blue: 183/255)           // #B0B4B7
    static let atlasSelection = Color(red: 20/255, green: 39/255, blue: 62/255)           // #14273E
    static let atlasGrid = ink.opacity(0.07)

    static let recRed = Color(red: 217/255, green: 93/255, blue: 82/255)                  // #D95D52
    static let recRedEdge = Color(red: 166/255, green: 55/255, blue: 46/255)              // #A6372E
    static let recOrange = Color(red: 223/255, green: 144/255, blue: 59/255)              // #DF903B
    static let recOrangeEdge = Color(red: 173/255, green: 101/255, blue: 27/255)          // #AD651B
    static let recGreen = Color(red: 70/255, green: 156/255, blue: 109/255)               // #469C6D
    static let recGreenEdge = Color(red: 40/255, green: 110/255, blue: 72/255)            // #286E48
}

struct PaperCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GoofyTheme.paper)
            .overlay(Rectangle().stroke(GoofyTheme.line, lineWidth: 1))
    }
}

extension View { func paperCard() -> some View { modifier(PaperCard()) } }

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
