import Foundation
import SQLite3

public enum LegacySQLiteImportError: LocalizedError {
    case unreadableSource
    case integrityCheckFailed
    case missingProfile

    public var errorDescription: String? {
        switch self {
        case .unreadableSource:
            return "The selected SQLite database could not be opened."
        case .integrityCheckFailed:
            return "The database failed SQLite's quick integrity check and was not imported."
        case .missingProfile:
            return "No user profile was found inside this database."
        }
    }
}

/// Read-only importer for copies of the legacy Expo SQLite database (`limitbreak.db`).
/// Copies the source database to a temporary file before opening in read-only mode so the
/// original file is never modified or locked.
public enum LegacySQLiteImporter {
    private struct LegacyChapter: Decodable {
        let id: String
        let title: String
        let isCompleted: Bool
        let xpReward: Int?
        let pdfFile: String?
        let notes: String?
    }

    private struct LegacyWorkoutExercise: Decodable {
        let id: String
        let exerciseId: String
        let customName: String?
        let sets: Int
        let reps: Int
        let order: Int?
    }

    public static func importDatabase(from sourceURL: URL) throws -> LimitBreakState {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("limitbreak-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempCopy = tempDir.appendingPathComponent("copy.sqlite")
        try FileManager.default.copyItem(at: sourceURL, to: tempCopy)

        var db: OpaquePointer?
        guard sqlite3_open_v2(tempCopy.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            throw LegacySQLiteImportError.unreadableSource
        }
        defer { sqlite3_close(db) }

        guard try quickCheckPassed(db: db) else {
            throw LegacySQLiteImportError.integrityCheckFailed
        }

        guard var profile = try loadProfile(db: db) else {
            throw LegacySQLiteImportError.missingProfile
        }

        profile.pillarXP = try loadPillarXP(db: db)
        profile.unlockedAchievements = try loadAchievements(db: db)

        let tasks = try loadTasks(db: db)
        let habits = try loadHabits(db: db)
        let customWorkouts = try loadWorkouts(db: db)
        let battleLog = try loadBattleLog(db: db)
        let avatarLevel = ProgressionEngine.avatarLevelProgress(totalXP: profile.globalXP).currentLevel

        return LimitBreakState(
            schemaVersion: LimitBreakState.currentSchemaVersion,
            profile: profile,
            tasks: tasks,
            habits: habits,
            customWorkouts: customWorkouts,
            battleLog: battleLog,
            questCompletions: [],
            lastSeenAvatarLevel: avatarLevel
        )
    }

    private static func quickCheckPassed(db: OpaquePointer) throws -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA quick_check;", -1, &stmt, nil) == SQLITE_OK else {
            throw LegacySQLiteImportError.integrityCheckFailed
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) else {
            return false
        }
        return String(cString: ptr).lowercased() == "ok"
    }

    private static func loadProfile(db: OpaquePointer) throws -> UserProfile? {
        let sql = """
        SELECT id, display_name, sensei_id, global_xp, global_level, current_streak,
               app_mode, enabled_pillars, challenge_start_date
        FROM user_profile LIMIT 1;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            return nil
        }

        let id = stringCol(stmt, 0) ?? UUID().uuidString
        let displayName = stringCol(stmt, 1) ?? "Warrior"
        let senseiID = stringCol(stmt, 2) ?? "sensei_2"
        let globalXP = Int(sqlite3_column_int(stmt, 3))
        let globalLevel = max(1, Int(sqlite3_column_int(stmt, 4)))
        let streak = max(0, Int(sqlite3_column_int(stmt, 5)))
        let appModeRaw = stringCol(stmt, 6) ?? AppMode.full.rawValue
        let appMode = AppMode(rawValue: appModeRaw) ?? .full

        let pillarsJSON = stringCol(stmt, 7) ?? "[]"
        let pillarStrings = (try? JSONDecoder().decode([String].self, from: Data(pillarsJSON.utf8))) ?? []
        let enabledPillars = pillarStrings.compactMap(Pillar.init(rawValue:))

        let challengeStart = stringCol(stmt, 8).flatMap { raw -> String? in
            if let date = parseDate(raw) {
                return LimitBreakClock.dayKey(for: date)
            }
            return raw.count >= 10 ? String(raw.prefix(10)) : nil
        }

        let experienceMode: ExperienceMode = challengeStart != nil ? .challenge : .tasks
        return UserProfile(
            id: id,
            displayName: displayName,
            senseiID: senseiID,
            experienceMode: experienceMode,
            appMode: appMode,
            enabledPillars: enabledPillars.isEmpty ? Pillar.allCases : enabledPillars,
            pillarXP: PillarXP(),
            globalXP: globalXP,
            globalLevel: globalLevel,
            currentStreak: streak,
            challengeStartDayKey: challengeStart,
            hasCompletedOnboarding: true
        )
    }

    private static func loadPillarXP(db: OpaquePointer) throws -> PillarXP {
        var result = PillarXP()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT pillar, xp FROM pillar_xp;", -1, &stmt, nil) == SQLITE_OK else {
            return result
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let key = stringCol(stmt, 0), let pillar = Pillar(rawValue: key) {
                result[pillar] = Int(sqlite3_column_int(stmt, 1))
            }
        }
        return result
    }

    private static func loadAchievements(db: OpaquePointer) throws -> [String] {
        var ids: [String] = []
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT achievement_id FROM user_achievements;", -1, &stmt, nil) == SQLITE_OK else {
            return ids
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let id = stringCol(stmt, 0) {
                ids.append(id)
            }
        }
        return ids
    }

    private static func loadTasks(db: OpaquePointer) throws -> [QuestTask] {
        let sql = """
        SELECT id, title, pillar, difficulty, xp_reward, status, chapters, notes, tags, timer_duration, created_at, completed_at
        FROM custom_tasks;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        var tasks: [QuestTask] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = stringCol(stmt, 0) ?? UUID().uuidString
            let title = (stringCol(stmt, 1) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let scope = TaskScope(rawValue: stringCol(stmt, 2) ?? "general") ?? .general
            let difficulty = min(10, max(1, Int(sqlite3_column_int(stmt, 3))))
            let xpReward = max(0, Int(sqlite3_column_int(stmt, 4)))
            let isCompleted = (stringCol(stmt, 5) ?? "active") == "completed"

            var chapters: [TaskChapter] = []
            if let chapJSON = stringCol(stmt, 6),
               let decoded = try? JSONDecoder().decode([LegacyChapter].self, from: Data(chapJSON.utf8)) {
                chapters = decoded.map {
                    TaskChapter(id: $0.id, title: $0.title, isCompleted: $0.isCompleted, xpReward: $0.xpReward, pdfFile: $0.pdfFile, notes: $0.notes)
                }
            }

            let notes = stringCol(stmt, 7)
            let tags: [String]
            if let tagsJSON = stringCol(stmt, 8),
               let decodedTags = try? JSONDecoder().decode([String].self, from: Data(tagsJSON.utf8)) {
                tags = decodedTags
            } else {
                tags = []
            }
            let timerDuration = sqlite3_column_type(stmt, 9) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 9))
            let createdAt = stringCol(stmt, 10).flatMap(parseDate) ?? Date()
            let completedAt = stringCol(stmt, 11).flatMap(parseDate)

            tasks.append(QuestTask(
                id: id,
                title: title,
                scope: scope,
                difficulty: difficulty,
                xpReward: xpReward,
                isCompleted: isCompleted,
                chapters: chapters,
                notes: notes,
                tags: tags,
                timerDurationSeconds: timerDuration,
                createdAt: createdAt,
                completedAt: completedAt
            ))
        }
        return tasks
    }

    private static func loadHabits(db: OpaquePointer) throws -> [TrackedHabit] {
        let sql = "SELECT id, title, pillar, difficulty, xp_reward, last_completed_date FROM daily_habits;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        var habits: [TrackedHabit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = stringCol(stmt, 0) ?? UUID().uuidString
            let title = (stringCol(stmt, 1) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let scope = TaskScope(rawValue: stringCol(stmt, 2) ?? "general") ?? .general
            let kind: HabitKind = scope == .general ? .quit : .build
            let difficulty = min(10, max(1, Int(sqlite3_column_int(stmt, 3))))
            let baseXP = max(1, Int(sqlite3_column_int(stmt, 4)))

            var history: [HabitActionRecord] = []
            if let lastDay = stringCol(stmt, 5), !lastDay.isEmpty,
               let dayDate = LimitBreakClock.date(fromDayKey: String(lastDay.prefix(10))) {
                history.append(HabitActionRecord(
                    dayKey: String(lastDay.prefix(10)),
                    timestamp: dayDate,
                    status: .completed,
                    streakAfter: 1,
                    earnedXP: baseXP
                ))
            }

            habits.append(TrackedHabit(
                id: id,
                title: title,
                scope: scope,
                kind: kind,
                difficulty: difficulty,
                baseXP: baseXP,
                history: history
            ))
        }
        return habits
    }

    private static func loadWorkouts(db: OpaquePointer) throws -> [WorkoutRoutine] {
        let sql = "SELECT id, name, is_custom, exercises FROM custom_workouts;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        var workouts: [WorkoutRoutine] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = stringCol(stmt, 0) ?? UUID().uuidString
            let name = (stringCol(stmt, 1) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let isCustom = sqlite3_column_int(stmt, 2) != 0
            let exJSON = stringCol(stmt, 3) ?? "[]"
            let decoded = (try? JSONDecoder().decode([LegacyWorkoutExercise].self, from: Data(exJSON.utf8))) ?? []
            let exercises = decoded.enumerated().map { idx, ex in
                RoutineExercise(
                    id: ex.id,
                    exerciseID: ex.exerciseId,
                    customName: ex.customName,
                    sets: ex.sets,
                    reps: ex.reps,
                    order: ex.order ?? idx
                )
            }
            workouts.append(WorkoutRoutine(id: id, name: name, isCustom: isCustom, exercises: exercises))
        }
        return workouts
    }

    private static func loadBattleLog(db: OpaquePointer) throws -> [BattleLogEntry] {
        let sql = "SELECT id, date, workout_name, xp_earned FROM battle_log;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        var entries: [BattleLogEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = stringCol(stmt, 0) ?? UUID().uuidString
            let date = stringCol(stmt, 1).flatMap(parseDate) ?? Date()
            let workoutName = stringCol(stmt, 2) ?? "Workout"
            let xp = max(0, Int(sqlite3_column_int(stmt, 3)))
            entries.append(BattleLogEntry(id: id, date: date, workoutName: workoutName, xpEarned: xp))
        }
        return entries
    }

    private static func stringCol(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: ptr)
    }

    private static func parseDate(_ raw: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: raw) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: raw) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let d = df.date(from: raw) { return d }
        df.dateFormat = "yyyy-MM-dd"
        return df.date(from: raw)
    }
}
