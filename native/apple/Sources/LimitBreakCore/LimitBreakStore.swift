import Foundation

public struct TaskChapter: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var isCompleted: Bool
    public var xpReward: Int?
    public var pdfFile: String?
    public var notes: String?

    public init(
        id: String = UUID().uuidString,
        title: String,
        isCompleted: Bool = false,
        xpReward: Int? = nil,
        pdfFile: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.xpReward = xpReward
        self.pdfFile = pdfFile
        self.notes = notes
    }
}

public struct QuestTask: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var scope: TaskScope
    public var difficulty: Int
    public var xpReward: Int
    public var isCompleted: Bool
    public var chapters: [TaskChapter]
    public var notes: String?
    public var tags: [String]
    public var timerDurationSeconds: Int?
    public let createdAt: Date
    public var completedAt: Date?

    public init(
        id: String = UUID().uuidString,
        title: String,
        scope: TaskScope,
        difficulty: Int,
        xpReward: Int,
        isCompleted: Bool = false,
        chapters: [TaskChapter] = [],
        notes: String? = nil,
        tags: [String] = [],
        timerDurationSeconds: Int? = nil,
        createdAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.scope = scope
        self.difficulty = difficulty
        self.xpReward = xpReward
        self.isCompleted = isCompleted
        self.chapters = chapters
        self.notes = notes
        self.tags = tags
        self.timerDurationSeconds = timerDurationSeconds
        self.createdAt = createdAt
        self.completedAt = completedAt
    }
}

public enum HabitKind: String, Codable, Equatable, CaseIterable, Sendable {
    case build
    case quit
}

public enum HabitActionStatus: String, Codable, Equatable, Sendable {
    case completed
    case failed
}

public struct HabitActionRecord: Codable, Equatable, Sendable {
    public let dayKey: String
    public let timestamp: Date
    public let status: HabitActionStatus
    public let streakAfter: Int
    public let earnedXP: Int

    public init(dayKey: String, timestamp: Date, status: HabitActionStatus, streakAfter: Int, earnedXP: Int) {
        self.dayKey = dayKey
        self.timestamp = timestamp
        self.status = status
        self.streakAfter = streakAfter
        self.earnedXP = earnedXP
    }
}

public struct TrackedHabit: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var scope: TaskScope
    public var kind: HabitKind
    public var difficulty: Int
    public var baseXP: Int
    public let createdAt: Date
    public var history: [HabitActionRecord]

    public init(
        id: String = UUID().uuidString,
        title: String,
        scope: TaskScope,
        kind: HabitKind,
        difficulty: Int,
        baseXP: Int? = nil,
        createdAt: Date = Date(),
        history: [HabitActionRecord] = []
    ) {
        let clampedDifficulty = min(10, max(1, difficulty))
        self.id = id
        self.title = title
        self.scope = scope
        self.kind = kind
        self.difficulty = clampedDifficulty
        self.baseXP = baseXP ?? TaskXP.reward(difficulty: clampedDifficulty)
        self.createdAt = createdAt
        self.history = history
    }

    public var streak: Int {
        history.last?.streakAfter ?? 0
    }

    public var lastActionDayKey: String? {
        history.last?.dayKey
    }

    public var totalEarnedXP: Int {
        history.reduce(0) { $0 + $1.earnedXP }
    }

    public func lastAction(on dayKey: String) -> HabitActionRecord? {
        history.last { $0.dayKey == dayKey }
    }

    public func nextStreak(on dayKey: String) -> Int {
        guard let last = history.last else { return 1 }
        if last.dayKey == dayKey { return last.streakAfter }
        if last.status == .completed,
           let lastDate = LimitBreakClock.date(fromDayKey: last.dayKey),
           let targetDate = LimitBreakClock.date(fromDayKey: dayKey),
           LimitBreakClock.isNextDay(targetDate, after: lastDate) {
            return last.streakAfter + 1
        }
        return 1
    }

    public func nextReward(on dayKey: String) -> Int {
        HabitRules.reward(difficulty: difficulty, streak: nextStreak(on: dayKey))
    }
}

public struct DailyQuestCompletion: Codable, Equatable, Sendable {
    public let questID: String
    public let dayKey: String
    public let completedAt: Date
    public let earnedXP: Int

    public init(questID: String, dayKey: String, completedAt: Date, earnedXP: Int) {
        self.questID = questID
        self.dayKey = dayKey
        self.completedAt = completedAt
        self.earnedXP = earnedXP
    }
}

public struct UserProfile: Codable, Equatable, Sendable {
    public let id: String
    public var displayName: String
    public var senseiID: String
    public var experienceMode: ExperienceMode
    public var appMode: AppMode
    public var enabledPillars: [Pillar]
    public var pillarXP: PillarXP
    public var globalXP: Int
    public var globalLevel: Int
    public var currentStreak: Int
    public var lastActivityDayKey: String?
    public var mainTaskProgress: [Pillar: Int]
    public var unlockedAchievements: [String]
    public var challengeStartDayKey: String?
    public var hapticsEnabled: Bool
    public var soundEnabled: Bool
    public var hasCompletedOnboarding: Bool

    public init(
        id: String = UUID().uuidString,
        displayName: String,
        senseiID: String = "sensei_2",
        experienceMode: ExperienceMode = .challenge,
        appMode: AppMode = .full,
        enabledPillars: [Pillar] = Pillar.allCases,
        pillarXP: PillarXP = PillarXP(),
        globalXP: Int = 0,
        globalLevel: Int = 1,
        currentStreak: Int = 0,
        lastActivityDayKey: String? = nil,
        mainTaskProgress: [Pillar: Int] = [:],
        unlockedAchievements: [String] = [],
        challengeStartDayKey: String? = nil,
        hapticsEnabled: Bool = true,
        soundEnabled: Bool = true,
        hasCompletedOnboarding: Bool = true
    ) {
        self.id = id
        self.displayName = displayName
        self.senseiID = senseiID
        self.experienceMode = experienceMode
        self.appMode = appMode
        self.enabledPillars = enabledPillars
        self.pillarXP = pillarXP
        self.globalXP = max(0, globalXP)
        self.globalLevel = max(1, globalLevel)
        self.currentStreak = max(0, currentStreak)
        self.lastActivityDayKey = lastActivityDayKey
        self.mainTaskProgress = mainTaskProgress
        self.unlockedAchievements = unlockedAchievements
        self.challengeStartDayKey = challengeStartDayKey
        self.hapticsEnabled = hapticsEnabled
        self.soundEnabled = soundEnabled
        self.hasCompletedOnboarding = hasCompletedOnboarding
    }

    public func progress(for pillar: Pillar) -> Int {
        min(15, max(0, mainTaskProgress[pillar] ?? 0))
    }
}

public struct LimitBreakState: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var profile: UserProfile?
    public var tasks: [QuestTask]
    public var habits: [TrackedHabit]
    public var customWorkouts: [WorkoutRoutine]
    public var battleLog: [BattleLogEntry]
    public var questCompletions: [DailyQuestCompletion]
    public var lastSeenAvatarLevel: Int

    public init(
        schemaVersion: Int = LimitBreakState.currentSchemaVersion,
        profile: UserProfile? = nil,
        tasks: [QuestTask] = [],
        habits: [TrackedHabit] = [],
        customWorkouts: [WorkoutRoutine] = [],
        battleLog: [BattleLogEntry] = [],
        questCompletions: [DailyQuestCompletion] = [],
        lastSeenAvatarLevel: Int = 1
    ) {
        self.schemaVersion = schemaVersion
        self.profile = profile
        self.tasks = tasks
        self.habits = habits
        self.customWorkouts = customWorkouts
        self.battleLog = battleLog
        self.questCompletions = questCompletions
        self.lastSeenAvatarLevel = max(1, lastSeenAvatarLevel)
    }
}

public enum LimitBreakClock {
    private static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        if let utc = TimeZone(secondsFromGMT: 0) {
            cal.timeZone = utc
        }
        return cal
    }

    public static func dayKey(for date: Date) -> String {
        let components = utcCalendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func date(fromDayKey key: String) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var components = DateComponents()
        components.calendar = utcCalendar
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = year
        components.month = month
        components.day = day
        components.hour = 0
        components.minute = 0
        components.second = 0
        return utcCalendar.date(from: components)
    }

    public static func isNextDay(_ date: Date, after previous: Date) -> Bool {
        let startPrev = utcCalendar.startOfDay(for: previous)
        let startTarget = utcCalendar.startOfDay(for: date)
        return utcCalendar.date(byAdding: .day, value: 1, to: startPrev) == startTarget
    }

    public static func challengeDay(startDayKey: String?, now: Date) -> Int {
        guard let startDayKey, let startDate = date(fromDayKey: startDayKey) else {
            return 0
        }
        let todayStart = utcCalendar.startOfDay(for: now)
        let diffDays = Int((todayStart.timeIntervalSince(startDate) / 86_400.0).rounded())
        return max(1, diffDays + 1)
    }
}

public struct ActionOutcome: Equatable, Sendable {
    public let newlyUnlockedAvatarLevels: [Int]
    public let newlyUnlockedAchievementIDs: [String]

    public init(newlyUnlockedAvatarLevels: [Int] = [], newlyUnlockedAchievementIDs: [String] = []) {
        self.newlyUnlockedAvatarLevels = newlyUnlockedAvatarLevels
        self.newlyUnlockedAchievementIDs = newlyUnlockedAchievementIDs
    }
}

public enum LimitBreakStoreError: LocalizedError {
    case emptyTitle
    case emptyDisplayName
    case missingProfile
    case missingTask
    case missingChapter
    case missingHabit
    case missingWorkout
    case missingQuest
    case invalidWorkout
    case quitHabitLimitReached
    case clockMovedBack
    case unsupportedVersion
    case invalidData

    public var errorDescription: String? {
        switch self {
        case .emptyTitle:
            return "Please enter a title."
        case .emptyDisplayName:
            return "Please enter your name to get started."
        case .missingProfile:
            return "Create your profile before saving progress."
        case .missingTask:
            return "This quest could not be found."
        case .missingChapter:
            return "This chapter could not be found."
        case .missingHabit:
            return "This habit could not be found."
        case .missingWorkout:
            return "This workout routine could not be found."
        case .missingQuest:
            return "This daily quest could not be found."
        case .invalidWorkout:
            return "Enter a routine name and 1–50 named exercises with valid sets and reps."
        case .quitHabitLimitReached:
            return "You can track up to 2 quit habits at a time in Challenge mode."
        case .clockMovedBack:
            return "Your device clock is earlier than a previously saved check-in date."
        case .unsupportedVersion:
            return "This saved file requires a newer version of Limit Break. Your existing data has been preserved."
        case .invalidData:
            return "Your saved data file could not be validated. Your existing file has been preserved untouched."
        }
    }
}

@MainActor
public final class LimitBreakStore {
    private struct VersionProbe: Decodable {
        let schemaVersion: Int
    }

    public private(set) var state: LimitBreakState
    private let fileURL: URL

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard let probe = try? decoder.decode(VersionProbe.self, from: data) else {
                throw LimitBreakStoreError.invalidData
            }
            guard probe.schemaVersion == LimitBreakState.currentSchemaVersion else {
                throw LimitBreakStoreError.unsupportedVersion
            }
            guard let decoded = try? decoder.decode(LimitBreakState.self, from: data),
                  Self.isValid(decoded) else {
                throw LimitBreakStoreError.invalidData
            }
            self.state = decoded
        } else {
            self.state = LimitBreakState()
        }
    }

    // MARK: - Onboarding & Profile

    @discardableResult
    public func createProfile(
        displayName: String,
        senseiID: String = "sensei_2",
        experienceMode: ExperienceMode = .challenge,
        appMode: AppMode = .full,
        enabledPillars: [Pillar] = Pillar.allCases,
        now: Date = Date()
    ) throws -> UserProfile {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LimitBreakStoreError.emptyDisplayName }

        let pillars = Self.normalizedPillars(for: appMode, requested: enabledPillars)
        var next = state
        let startDay = LimitBreakClock.dayKey(for: now)
        let profile = UserProfile(
            id: "u_\(UUID().uuidString)",
            displayName: trimmed,
            senseiID: senseiID,
            experienceMode: experienceMode,
            appMode: appMode,
            enabledPillars: pillars,
            challengeStartDayKey: experienceMode == .challenge ? startDay : nil,
            hasCompletedOnboarding: true
        )
        next.profile = profile
        try persist(next)
        return profile
    }

    public func updateProfile(
        displayName: String? = nil,
        senseiID: String? = nil,
        experienceMode: ExperienceMode? = nil,
        appMode: AppMode? = nil,
        enabledPillars: [Pillar]? = nil,
        hapticsEnabled: Bool? = nil,
        soundEnabled: Bool? = nil,
        now: Date = Date()
    ) throws {
        guard var profile = state.profile else { throw LimitBreakStoreError.missingProfile }
        if let displayName {
            let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw LimitBreakStoreError.emptyDisplayName }
            profile.displayName = trimmed
        }
        if let senseiID {
            profile.senseiID = senseiID
        }
        if let experienceMode {
            profile.experienceMode = experienceMode
            if experienceMode == .challenge && profile.challengeStartDayKey == nil {
                profile.challengeStartDayKey = LimitBreakClock.dayKey(for: now)
            }
        }
        if let appMode {
            profile.appMode = appMode
            profile.enabledPillars = Self.normalizedPillars(for: appMode, requested: enabledPillars ?? profile.enabledPillars)
        } else if let enabledPillars {
            profile.enabledPillars = Self.normalizedPillars(for: profile.appMode, requested: enabledPillars)
        }
        if let hapticsEnabled {
            profile.hapticsEnabled = hapticsEnabled
        }
        if let soundEnabled {
            profile.soundEnabled = soundEnabled
        }

        var next = state
        next.profile = profile
        try persist(next)
    }

    public func startOrEnsureChallenge(now: Date = Date()) throws {
        guard var profile = state.profile else { throw LimitBreakStoreError.missingProfile }
        if profile.challengeStartDayKey == nil {
            profile.challengeStartDayKey = LimitBreakClock.dayKey(for: now)
        }
        var next = state
        next.profile = profile
        try persist(next)
    }

    // MARK: - Tasks & Chapters

    @discardableResult
    public func addTask(
        title: String,
        scope: TaskScope,
        difficulty: Int,
        chapters: [TaskChapter] = [],
        tags: [String] = [],
        timerDurationSeconds: Int? = nil,
        now: Date = Date()
    ) throws -> QuestTask {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LimitBreakStoreError.emptyTitle }
        let clampedDifficulty = min(10, max(1, difficulty))

        let hasPerChapterXP = chapters.contains { $0.xpReward != nil }
        let totalXP: Int
        if chapters.isEmpty {
            totalXP = TaskXP.reward(difficulty: clampedDifficulty)
        } else if hasPerChapterXP {
            totalXP = chapters.reduce(0) { $0 + max(0, $1.xpReward ?? 0) }
        } else {
            totalXP = TaskXP.reward(difficulty: clampedDifficulty) + (chapters.count * 5)
        }

        let task = QuestTask(
            title: trimmed,
            scope: scope,
            difficulty: clampedDifficulty,
            xpReward: totalXP,
            isCompleted: false,
            chapters: chapters,
            tags: tags,
            timerDurationSeconds: timerDurationSeconds,
            createdAt: now
        )
        var next = state
        next.tasks.insert(task, at: 0)
        try persist(next)
        return task
    }

    public func updateTask(id: String, title: String, scope: TaskScope, difficulty: Int, notes: String? = nil) throws {
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingTask
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LimitBreakStoreError.emptyTitle }
        let clampedDifficulty = min(10, max(1, difficulty))

        var next = state
        next.tasks[index].title = trimmed
        next.tasks[index].scope = scope
        next.tasks[index].difficulty = clampedDifficulty
        if next.tasks[index].chapters.isEmpty {
            next.tasks[index].xpReward = TaskXP.reward(difficulty: clampedDifficulty)
        }
        if let notes {
            next.tasks[index].notes = notes
        }
        try persist(next)
    }

    @discardableResult
    public func completeTask(id: String, notes: String? = nil, now: Date = Date()) throws -> ActionOutcome {
        guard state.profile != nil else { throw LimitBreakStoreError.missingProfile }
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingTask
        }
        if state.tasks[index].isCompleted {
            return ActionOutcome()
        }

        var next = state
        let task = next.tasks[index]
        var payout = task.xpReward
        if !task.chapters.isEmpty {
            let remaining = task.chapters.filter { !$0.isCompleted }
            if remaining.contains(where: { $0.xpReward != nil }) {
                payout = remaining.reduce(0) { $0 + max(0, $1.xpReward ?? 0) }
            } else {
                let perChapter = Int(ceil(Double(task.xpReward) / Double(max(1, task.chapters.count))))
                payout = perChapter * remaining.count
            }
            next.tasks[index].chapters = task.chapters.map { chapter in
                var updated = chapter
                updated.isCompleted = true
                return updated
            }
        }

        next.tasks[index].isCompleted = true
        next.tasks[index].completedAt = now
        if let notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            next.tasks[index].notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let outcome = applyXP(amount: payout, scope: task.scope, on: &next, now: now)
        try persist(next)
        return outcome
    }

    public func reopenTask(id: String) throws {
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingTask
        }
        guard state.tasks[index].isCompleted, state.tasks[index].chapters.isEmpty else {
            return
        }
        var next = state
        let task = next.tasks[index]
        next.tasks[index].isCompleted = false
        next.tasks[index].completedAt = nil
        reverseXP(amount: task.xpReward, scope: task.scope, on: &next)
        try persist(next)
    }

    @discardableResult
    public func completeChapter(taskID: String, chapterID: String, notes: String? = nil, now: Date = Date()) throws -> ActionOutcome {
        guard state.profile != nil else { throw LimitBreakStoreError.missingProfile }
        guard let taskIdx = state.tasks.firstIndex(where: { $0.id == taskID }) else {
            throw LimitBreakStoreError.missingTask
        }
        guard let chapIdx = state.tasks[taskIdx].chapters.firstIndex(where: { $0.id == chapterID }) else {
            throw LimitBreakStoreError.missingChapter
        }
        if state.tasks[taskIdx].isCompleted || state.tasks[taskIdx].chapters[chapIdx].isCompleted {
            return ActionOutcome()
        }

        var next = state
        let chapter = next.tasks[taskIdx].chapters[chapIdx]
        let chapterXP: Int
        if let explicitXP = chapter.xpReward {
            chapterXP = explicitXP
        } else {
            let count = max(1, next.tasks[taskIdx].chapters.count)
            chapterXP = Int(ceil(Double(next.tasks[taskIdx].xpReward) / Double(count)))
        }

        next.tasks[taskIdx].chapters[chapIdx].isCompleted = true
        if let notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            next.tasks[taskIdx].chapters[chapIdx].notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if next.tasks[taskIdx].chapters.allSatisfy(\.isCompleted) {
            next.tasks[taskIdx].isCompleted = true
            next.tasks[taskIdx].completedAt = now
        }

        let scope = next.tasks[taskIdx].scope
        let outcome = applyXP(amount: chapterXP, scope: scope, on: &next, now: now)
        try persist(next)
        return outcome
    }

    public func deleteTask(id: String) throws {
        guard let index = state.tasks.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingTask
        }
        var next = state
        next.tasks.remove(at: index)
        try persist(next)
    }

    @discardableResult
    public func startAtomicHabitsBook(now: Date = Date()) throws -> QuestTask {
        if let existing = state.tasks.first(where: {
            $0.scope == .mental && $0.title == AtomicHabitsCatalog.bookTitle && !$0.isCompleted
        }) {
            return existing
        }
        let chapters = AtomicHabitsCatalog.allChapters.map { ch in
            TaskChapter(id: ch.id, title: ch.title, isCompleted: false, xpReward: ch.xpReward, pdfFile: ch.pdfFile)
        }
        return try addTask(
            title: AtomicHabitsCatalog.bookTitle,
            scope: .mental,
            difficulty: 8,
            chapters: chapters,
            tags: ["book", "reading"],
            now: now
        )
    }

    // MARK: - Habits (Build & Quit)

    @discardableResult
    public func addHabit(
        title: String,
        scope: TaskScope,
        kind: HabitKind,
        difficulty: Int,
        now: Date = Date()
    ) throws -> TrackedHabit {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LimitBreakStoreError.emptyTitle }
        if kind == .quit {
            let activeQuitCount = state.habits.filter { $0.kind == .quit }.count
            if activeQuitCount >= 2 {
                throw LimitBreakStoreError.quitHabitLimitReached
            }
        }
        let habit = TrackedHabit(
            title: trimmed,
            scope: scope,
            kind: kind,
            difficulty: difficulty,
            createdAt: now
        )
        var next = state
        next.habits.append(habit)
        try persist(next)
        return habit
    }

    public func updateHabit(id: String, title: String, difficulty: Int) throws {
        guard let index = state.habits.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingHabit
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LimitBreakStoreError.emptyTitle }
        let clamped = min(10, max(1, difficulty))
        var next = state
        next.habits[index].title = trimmed
        next.habits[index].difficulty = clamped
        next.habits[index].baseXP = TaskXP.reward(difficulty: clamped)
        try persist(next)
    }

    @discardableResult
    public func completeHabit(id: String, now: Date = Date()) throws -> ActionOutcome {
        guard state.profile != nil else { throw LimitBreakStoreError.missingProfile }
        guard let index = state.habits.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingHabit
        }

        let todayKey = LimitBreakClock.dayKey(for: now)
        let habit = state.habits[index]
        if let lastKey = habit.lastActionDayKey {
            if lastKey == todayKey {
                return ActionOutcome()
            }
            if lastKey > todayKey {
                throw LimitBreakStoreError.clockMovedBack
            }
        }

        let newStreak = habit.nextStreak(on: todayKey)
        let earnedXP = HabitRules.reward(difficulty: habit.difficulty, streak: newStreak)
        let record = HabitActionRecord(
            dayKey: todayKey,
            timestamp: now,
            status: .completed,
            streakAfter: newStreak,
            earnedXP: earnedXP
        )

        var next = state
        next.habits[index].history.append(record)
        let outcome = applyXP(amount: earnedXP, scope: habit.scope, on: &next, now: now)
        try persist(next)
        return outcome
    }

    public func failHabit(id: String, now: Date = Date()) throws {
        guard state.profile != nil else { throw LimitBreakStoreError.missingProfile }
        guard let index = state.habits.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingHabit
        }

        let todayKey = LimitBreakClock.dayKey(for: now)
        let habit = state.habits[index]
        if let lastKey = habit.lastActionDayKey {
            if lastKey == todayKey {
                return
            }
            if lastKey > todayKey {
                throw LimitBreakStoreError.clockMovedBack
            }
        }

        let record = HabitActionRecord(
            dayKey: todayKey,
            timestamp: now,
            status: .failed,
            streakAfter: 0,
            earnedXP: 0
        )
        var next = state
        next.habits[index].history.append(record)
        try persist(next)
    }

    public func deleteHabit(id: String) throws {
        guard let index = state.habits.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingHabit
        }
        var next = state
        next.habits.remove(at: index)
        try persist(next)
    }

    // MARK: - 15-Day Challenge Quests & Main Tasks

    public func isCoreQuestCompletedToday(questID: String, now: Date = Date()) -> Bool {
        let dayKey = LimitBreakClock.dayKey(for: now)
        return state.questCompletions.contains { $0.questID == questID && $0.dayKey == dayKey }
    }

    @discardableResult
    public func completeCoreQuest(questID: String, now: Date = Date()) throws -> ActionOutcome {
        guard state.profile != nil else { throw LimitBreakStoreError.missingProfile }
        guard let quest = LimitBreakCatalog.coreQuests.first(where: { $0.id == questID }) else {
            throw LimitBreakStoreError.missingQuest
        }
        let dayKey = LimitBreakClock.dayKey(for: now)
        if state.questCompletions.contains(where: { $0.questID == questID && $0.dayKey == dayKey }) {
            return ActionOutcome()
        }

        var next = state
        next.questCompletions.append(
            DailyQuestCompletion(questID: quest.id, dayKey: dayKey, completedAt: now, earnedXP: quest.xpReward)
        )
        let outcome = applyXP(amount: quest.xpReward, scope: TaskScope(pillar: quest.pillar), on: &next, now: now)
        try persist(next)
        return outcome
    }

    @discardableResult
    public func completeMainTask(pillar: Pillar, now: Date = Date()) throws -> ActionOutcome {
        guard var profile = state.profile else { throw LimitBreakStoreError.missingProfile }
        let currentIndex = profile.progress(for: pillar)
        if currentIndex >= 15 {
            return ActionOutcome()
        }

        var next = state
        profile.mainTaskProgress[pillar] = currentIndex + 1
        next.profile = profile
        let outcome = applyXP(amount: 50, scope: TaskScope(pillar: pillar), on: &next, now: now)
        try persist(next)
        return outcome
    }

    // MARK: - Workouts & Battle Log

    @discardableResult
    public func saveCustomWorkout(id: String? = nil, name: String, exercises: [RoutineExercise]) throws -> WorkoutRoutine {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, (1...50).contains(exercises.count) else {
            throw LimitBreakStoreError.invalidWorkout
        }
        let normalizedExercises = exercises.enumerated().map { index, item in
            RoutineExercise(
                id: item.id,
                exerciseID: item.exerciseID,
                customName: item.customName?.trimmingCharacters(in: .whitespacesAndNewlines),
                sets: item.sets,
                reps: item.reps,
                order: index
            )
        }
        let allValid = normalizedExercises.allSatisfy { item in
            if item.exerciseID == "custom" {
                return !(item.customName ?? "").isEmpty
            }
            return LimitBreakCatalog.exercise(id: item.exerciseID) != nil
        }
        guard allValid else { throw LimitBreakStoreError.invalidWorkout }

        var next = state
        let routine: WorkoutRoutine
        if let id, let idx = next.customWorkouts.firstIndex(where: { $0.id == id }) {
            routine = WorkoutRoutine(id: id, name: trimmed, isCustom: true, exercises: normalizedExercises)
            next.customWorkouts[idx] = routine
        } else {
            routine = WorkoutRoutine(id: "w_\(UUID().uuidString)", name: trimmed, isCustom: true, exercises: normalizedExercises)
            next.customWorkouts.insert(routine, at: 0)
        }

        if let unlocked = evaluateNewAchievements(for: next), !unlocked.isEmpty, var profile = next.profile {
            profile.unlockedAchievements.append(contentsOf: unlocked)
            next.profile = profile
        }
        try persist(next)
        return routine
    }

    public func deleteCustomWorkout(id: String) throws {
        guard let index = state.customWorkouts.firstIndex(where: { $0.id == id }) else {
            throw LimitBreakStoreError.missingWorkout
        }
        var next = state
        next.customWorkouts.remove(at: index)
        try persist(next)
    }

    @discardableResult
    public func logWorkoutSession(workoutName: String, xpEarned: Int, now: Date = Date()) throws -> ActionOutcome {
        guard state.profile != nil else { throw LimitBreakStoreError.missingProfile }
        let trimmed = workoutName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Training Session" : trimmed
        let clampedXP = max(0, xpEarned)

        var next = state
        let entry = BattleLogEntry(date: now, workoutName: name, xpEarned: clampedXP)
        next.battleLog.insert(entry, at: 0)
        let outcome = applyXP(amount: clampedXP, scope: .physical, on: &next, now: now)
        try persist(next)
        return outcome
    }

    // MARK: - Backup, Restore & Import

    public func exportBackupJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(state)
    }

    public func importBackupJSON(_ data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let probe = try? decoder.decode(VersionProbe.self, from: data) else {
            throw LimitBreakStoreError.invalidData
        }
        guard probe.schemaVersion == LimitBreakState.currentSchemaVersion else {
            throw LimitBreakStoreError.unsupportedVersion
        }
        guard let decoded = try? decoder.decode(LimitBreakState.self, from: data),
              Self.isValid(decoded) else {
            throw LimitBreakStoreError.invalidData
        }
        try persist(decoded)
    }

    public func replaceWithImportedState(_ imported: LimitBreakState) throws {
        guard Self.isValid(imported) else {
            throw LimitBreakStoreError.invalidData
        }
        try persist(imported)
    }

    public func resetAllData() throws {
        try persist(LimitBreakState())
    }

    // MARK: - Internal Helpers

    private func applyXP(amount: Int, scope: TaskScope, on next: inout LimitBreakState, now: Date) -> ActionOutcome {
        guard var profile = next.profile, amount > 0 else {
            return ActionOutcome()
        }

        let previousAvatarLevel = max(next.lastSeenAvatarLevel, ProgressionEngine.avatarLevelProgress(totalXP: profile.globalXP).currentLevel)

        switch scope {
        case .physical:
            profile.pillarXP.physical += amount
            profile.globalXP += amount
        case .mental:
            profile.pillarXP.mental += amount
            profile.globalXP += amount
        case .wealth:
            profile.pillarXP.wealth += amount
            profile.globalXP += amount
        case .vitality:
            profile.pillarXP.vitality += amount
            profile.globalXP += amount
        case .general:
            let perPillar = ProgressionEngine.generalPillarShare(totalXP: amount)
            for pillar in Pillar.allCases {
                profile.pillarXP[pillar] += perPillar
            }
            profile.globalXP += perPillar * Pillar.allCases.count
        }

        profile.globalLevel = max(profile.globalLevel, ProgressionEngine.calculateGlobalLevel(totalXP: profile.globalXP))

        let todayKey = LimitBreakClock.dayKey(for: now)
        if let lastKey = profile.lastActivityDayKey {
            if todayKey > lastKey {
                if let lastDate = LimitBreakClock.date(fromDayKey: lastKey),
                   LimitBreakClock.isNextDay(now, after: lastDate) {
                    profile.currentStreak += 1
                } else {
                    profile.currentStreak = 1
                }
                profile.lastActivityDayKey = todayKey
            }
        } else {
            profile.currentStreak = 1
            profile.lastActivityDayKey = todayKey
        }

        let newAvatarLevel = ProgressionEngine.avatarLevelProgress(totalXP: profile.globalXP).currentLevel
        var unlockedLevels: [Int] = []
        if newAvatarLevel > previousAvatarLevel {
            unlockedLevels = Array((previousAvatarLevel + 1)...newAvatarLevel)
            next.lastSeenAvatarLevel = newAvatarLevel
        } else {
            next.lastSeenAvatarLevel = previousAvatarLevel
        }

        next.profile = profile

        let unlockedAchievements = evaluateNewAchievements(for: next) ?? []
        if !unlockedAchievements.isEmpty, var updatedProfile = next.profile {
            updatedProfile.unlockedAchievements.append(contentsOf: unlockedAchievements)
            next.profile = updatedProfile
        }

        return ActionOutcome(
            newlyUnlockedAvatarLevels: unlockedLevels,
            newlyUnlockedAchievementIDs: unlockedAchievements
        )
    }

    private func reverseXP(amount: Int, scope: TaskScope, on next: inout LimitBreakState) {
        guard var profile = next.profile, amount > 0 else { return }
        switch scope {
        case .physical:
            profile.pillarXP.physical = max(0, profile.pillarXP.physical - amount)
            profile.globalXP = max(0, profile.globalXP - amount)
        case .mental:
            profile.pillarXP.mental = max(0, profile.pillarXP.mental - amount)
            profile.globalXP = max(0, profile.globalXP - amount)
        case .wealth:
            profile.pillarXP.wealth = max(0, profile.pillarXP.wealth - amount)
            profile.globalXP = max(0, profile.globalXP - amount)
        case .vitality:
            profile.pillarXP.vitality = max(0, profile.pillarXP.vitality - amount)
            profile.globalXP = max(0, profile.globalXP - amount)
        case .general:
            let perPillar = ProgressionEngine.generalPillarShare(totalXP: amount)
            for pillar in Pillar.allCases {
                profile.pillarXP[pillar] = max(0, profile.pillarXP[pillar] - perPillar)
            }
            profile.globalXP = max(0, profile.globalXP - (perPillar * Pillar.allCases.count))
        }
        profile.globalLevel = ProgressionEngine.calculateGlobalLevel(totalXP: profile.globalXP)
        next.profile = profile
    }

    private func evaluateNewAchievements(for candidate: LimitBreakState) -> [String]? {
        guard let profile = candidate.profile else { return nil }
        let existing = Set(profile.unlockedAchievements)
        return LimitBreakCatalog.achievements
            .filter { !existing.contains($0.id) && $0.isSatisfied(by: candidate) }
            .map(\.id)
    }

    private static func normalizedPillars(for mode: AppMode, requested: [Pillar]) -> [Pillar] {
        switch mode {
        case .tasksOnly:
            return [.physical, .mental]
        case .full:
            return Pillar.allCases
        case .custom:
            var seen = Set<Pillar>()
            let deduped = requested.filter { seen.insert($0).inserted }
            return deduped.isEmpty ? [.physical, .mental] : deduped
        }
    }

    private static func isValid(_ candidate: LimitBreakState) -> Bool {
        guard candidate.schemaVersion == LimitBreakState.currentSchemaVersion else { return false }
        if Set(candidate.tasks.map(\.id)).count != candidate.tasks.count { return false }
        if Set(candidate.habits.map(\.id)).count != candidate.habits.count { return false }
        if Set(candidate.customWorkouts.map(\.id)).count != candidate.customWorkouts.count { return false }
        if Set(candidate.battleLog.map(\.id)).count != candidate.battleLog.count { return false }
        return candidate.tasks.allSatisfy {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (1...10).contains($0.difficulty)
        } && candidate.habits.allSatisfy {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (1...10).contains($0.difficulty)
        }
    }

    private func persist(_ updated: LimitBreakState) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(updated)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        self.state = updated
    }
}
