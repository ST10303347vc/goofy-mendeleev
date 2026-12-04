import SwiftUI
import UniformTypeIdentifiers
import LimitBreakCore

enum ShellPage: Int, CaseIterable, Sendable {
    case hub = 0
    case tabs = 1
    case profile = 2
}

struct LimitBreakBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor
final class LimitBreakAppModel: ObservableObject {
    @Published private(set) var state = LimitBreakState()
    @Published private(set) var loadError: String?
    @Published var actionError: String?
    @Published var levelUpQueue: [Int] = []
    @Published var unlockedBannerTitles: [String] = []
    @Published var activeShellPage: ShellPage = .tabs
    @Published var showingPathPicker = false
    @Published var showingModePicker = false

    private var store: LimitBreakStore?

    init() {
        load()
    }

    var profile: UserProfile? {
        state.profile
    }

    var hapticsEnabled: Bool {
        state.profile?.hapticsEnabled ?? true
    }

    func load() {
        do {
            let supportDir = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).appendingPathComponent("LimitBreak", isDirectory: true)
            let storeURL = supportDir.appendingPathComponent("limitbreak-state-v2.json")
            let loaded = try LimitBreakStore(fileURL: storeURL)
            self.store = loaded
            self.state = loaded.state
            self.loadError = nil
        } catch {
            self.store = nil
            self.loadError = error.localizedDescription
        }
    }

    // MARK: - Onboarding & Profile

    func completeOnboarding(
        displayName: String,
        senseiID: String,
        experienceMode: ExperienceMode,
        appMode: AppMode,
        enabledPillars: [Pillar]
    ) {
        perform { store in
            try store.createProfile(
                displayName: displayName,
                senseiID: senseiID,
                experienceMode: experienceMode,
                appMode: appMode,
                enabledPillars: enabledPillars
            )
            LBHaptics.notify(.success, enabled: true)
            activeShellPage = .hub
            return nil
        }
    }

    func updateProfile(
        displayName: String? = nil,
        senseiID: String? = nil,
        experienceMode: ExperienceMode? = nil,
        appMode: AppMode? = nil,
        enabledPillars: [Pillar]? = nil,
        hapticsEnabled: Bool? = nil,
        soundEnabled: Bool? = nil
    ) {
        perform { store in
            try store.updateProfile(
                displayName: displayName,
                senseiID: senseiID,
                experienceMode: experienceMode,
                appMode: appMode,
                enabledPillars: enabledPillars,
                hapticsEnabled: hapticsEnabled,
                soundEnabled: soundEnabled
            )
            LBHaptics.selection(enabled: self.hapticsEnabled)
            return nil
        }
    }

    // MARK: - Tasks & Chapters

    func addTask(title: String, scope: TaskScope, difficulty: Int, chapters: [TaskChapter] = [], timerDurationSeconds: Int? = nil) -> Bool {
        perform { store in
            try store.addTask(
                title: title,
                scope: scope,
                difficulty: difficulty,
                chapters: chapters,
                timerDurationSeconds: timerDurationSeconds
            )
            LBHaptics.impact(.light, enabled: hapticsEnabled)
            return nil
        }
    }

    func updateTask(id: String, title: String, scope: TaskScope, difficulty: Int) -> Bool {
        perform { store in
            try store.updateTask(id: id, title: title, scope: scope, difficulty: difficulty)
            LBHaptics.selection(enabled: hapticsEnabled)
            return nil
        }
    }

    func completeTask(id: String, notes: String? = nil) {
        perform { store in
            let outcome = try store.completeTask(id: id, notes: notes)
            LBHaptics.notify(.success, enabled: hapticsEnabled)
            return outcome
        }
    }

    func reopenTask(id: String) {
        perform { store in
            try store.reopenTask(id: id)
            LBHaptics.selection(enabled: hapticsEnabled)
            return nil
        }
    }

    func completeChapter(taskID: String, chapterID: String, notes: String? = nil) {
        perform { store in
            let outcome = try store.completeChapter(taskID: taskID, chapterID: chapterID, notes: notes)
            LBHaptics.notify(.success, enabled: hapticsEnabled)
            return outcome
        }
    }

    func deleteTask(id: String) {
        perform { store in
            try store.deleteTask(id: id)
            LBHaptics.impact(.light, enabled: hapticsEnabled)
            return nil
        }
    }

    func startAtomicHabitsBook() {
        perform { store in
            try store.startAtomicHabitsBook()
            LBHaptics.impact(.medium, enabled: hapticsEnabled)
            return nil
        }
    }

    // MARK: - Habits

    @discardableResult
    func addHabit(title: String, scope: TaskScope, kind: HabitKind, difficulty: Int) -> Bool {
        perform { store in
            try store.addHabit(title: title, scope: scope, kind: kind, difficulty: difficulty)
            LBHaptics.impact(.light, enabled: hapticsEnabled)
            return nil
        }
    }

    func updateHabit(id: String, title: String, difficulty: Int) -> Bool {
        perform { store in
            try store.updateHabit(id: id, title: title, difficulty: difficulty)
            LBHaptics.selection(enabled: hapticsEnabled)
            return nil
        }
    }

    func completeHabit(id: String) {
        perform { store in
            let outcome = try store.completeHabit(id: id)
            LBHaptics.notify(.success, enabled: hapticsEnabled)
            return outcome
        }
    }

    func failHabit(id: String) {
        perform { store in
            try store.failHabit(id: id)
            LBHaptics.notify(.warning, enabled: hapticsEnabled)
            return nil
        }
    }

    func deleteHabit(id: String) {
        perform { store in
            try store.deleteHabit(id: id)
            LBHaptics.impact(.light, enabled: hapticsEnabled)
            return nil
        }
    }

    // MARK: - Challenge & Main Tasks

    func isCoreQuestCompletedToday(questID: String, now: Date = Date()) -> Bool {
        store?.isCoreQuestCompletedToday(questID: questID, now: now) ?? false
    }

    func completeCoreQuest(questID: String) {
        perform { store in
            let outcome = try store.completeCoreQuest(questID: questID)
            LBHaptics.notify(.success, enabled: hapticsEnabled)
            return outcome
        }
    }

    func completeMainTask(pillar: Pillar) {
        perform { store in
            let outcome = try store.completeMainTask(pillar: pillar)
            LBHaptics.notify(.success, enabled: hapticsEnabled)
            return outcome
        }
    }

    // MARK: - Workouts

    @discardableResult
    func saveCustomWorkout(id: String? = nil, name: String, exercises: [RoutineExercise]) -> Bool {
        perform { store in
            try store.saveCustomWorkout(id: id, name: name, exercises: exercises)
            LBHaptics.notify(.success, enabled: hapticsEnabled)
            return nil
        }
    }

    func deleteCustomWorkout(id: String) {
        perform { store in
            try store.deleteCustomWorkout(id: id)
            LBHaptics.impact(.light, enabled: hapticsEnabled)
            return nil
        }
    }

    func logWorkoutSession(workoutName: String, xpEarned: Int) {
        perform { store in
            let outcome = try store.logWorkoutSession(workoutName: workoutName, xpEarned: xpEarned)
            LBHaptics.notify(.success, enabled: hapticsEnabled)
            return outcome
        }
    }

    // MARK: - Level-Up & Banners

    func dismissCurrentLevelUp() {
        if !levelUpQueue.isEmpty {
            levelUpQueue.removeFirst()
        }
    }

    func dismissAchievementBanner() {
        unlockedBannerTitles.removeAll()
    }

    // MARK: - Backup & Import

    func makeBackupDocument() -> LimitBreakBackupDocument? {
        guard let store else { return nil }
        do {
            let data = try store.exportBackupJSON()
            return LimitBreakBackupDocument(data: data)
        } catch {
            actionError = error.localizedDescription
            return nil
        }
    }

    func importFile(at url: URL) {
        guard let store else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            if url.pathExtension.lowercased() == "json" {
                let data = try Data(contentsOf: url)
                try store.importBackupJSON(data)
            } else {
                let imported = try LegacySQLiteImporter.importDatabase(from: url)
                try store.replaceWithImportedState(imported)
            }
            self.state = store.state
            LBHaptics.notify(.success, enabled: hapticsEnabled)
        } catch {
            actionError = error.localizedDescription
        }
    }

    func resetAllData() {
        perform { store in
            try store.resetAllData()
            self.levelUpQueue.removeAll()
            self.unlockedBannerTitles.removeAll()
            self.activeShellPage = .hub
            return nil
        }
    }

    @discardableResult
    private func perform(_ work: (LimitBreakStore) throws -> ActionOutcome?) -> Bool {
        guard let store else { return false }
        do {
            let outcome = try work(store)
            self.state = store.state
            if let outcome {
                for level in outcome.newlyUnlockedAvatarLevels where !levelUpQueue.contains(level) {
                    levelUpQueue.append(level)
                }
                if !outcome.newlyUnlockedAchievementIDs.isEmpty {
                    let titles = outcome.newlyUnlockedAchievementIDs.compactMap { id in
                        LimitBreakCatalog.achievements.first(where: { $0.id == id })?.title
                    }
                    unlockedBannerTitles.append(contentsOf: titles)
                }
            }
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }
}
