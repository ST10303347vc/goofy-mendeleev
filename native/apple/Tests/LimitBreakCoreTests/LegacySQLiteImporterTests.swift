import Foundation
import SQLite3
import XCTest
@testable import LimitBreakCore

final class LegacySQLiteImporterTests: XCTestCase {
    func testImportPreservesOriginalDatabaseAndMigratesAllTables() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sqlite-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("limitbreak.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &db), SQLITE_OK)
        guard let db else {
            XCTFail("Could not create test SQLite DB")
            return
        }

        let schemaAndSeed = """
        CREATE TABLE user_profile (
            id TEXT PRIMARY KEY,
            display_name TEXT NOT NULL,
            avatar_url TEXT,
            sensei_id TEXT,
            global_xp INTEGER DEFAULT 0,
            global_level INTEGER DEFAULT 1,
            current_streak INTEGER DEFAULT 0,
            has_seen_tutorial INTEGER DEFAULT 0,
            app_mode TEXT DEFAULT 'full',
            enabled_pillars TEXT DEFAULT '["physical","mental","wealth","vitality"]',
            challenge_start_date TEXT
        );
        CREATE TABLE pillar_xp (pillar TEXT PRIMARY KEY, xp INTEGER DEFAULT 0);
        CREATE TABLE custom_tasks (
            id TEXT PRIMARY KEY, title TEXT NOT NULL, pillar TEXT NOT NULL,
            difficulty INTEGER NOT NULL, xp_reward INTEGER NOT NULL, status TEXT DEFAULT 'active',
            chapters TEXT, notes TEXT, tags TEXT, timer_duration INTEGER,
            created_at TEXT, completed_at TEXT
        );
        CREATE TABLE daily_habits (
            id TEXT PRIMARY KEY, title TEXT NOT NULL, pillar TEXT NOT NULL,
            difficulty INTEGER NOT NULL, xp_reward INTEGER NOT NULL, last_completed_date TEXT
        );
        CREATE TABLE battle_log (
            id TEXT PRIMARY KEY, date TEXT NOT NULL, workout_name TEXT NOT NULL, xp_earned INTEGER NOT NULL
        );
        CREATE TABLE user_achievements (achievement_id TEXT PRIMARY KEY, unlocked_at TEXT);
        CREATE TABLE custom_workouts (id TEXT PRIMARY KEY, name TEXT NOT NULL, is_custom INTEGER DEFAULT 1, exercises TEXT NOT NULL);

        INSERT INTO user_profile (id, display_name, sensei_id, global_xp, global_level, current_streak, app_mode, enabled_pillars, challenge_start_date)
        VALUES ('u_1', 'Sam', 'sensei_2', 420, 2, 4, 'full', '["physical","mental","wealth","vitality"]', '2026-06-01');
        INSERT INTO pillar_xp VALUES ('physical', 200), ('mental', 120), ('wealth', 50), ('vitality', 50);
        INSERT INTO custom_tasks (id, title, pillar, difficulty, xp_reward, status, chapters, notes, tags, timer_duration, created_at, completed_at)
        VALUES ('t_1', 'Deep Work', 'mental', 6, 53, 'active', '[{"id":"c1","title":"Outline","isCompleted":true,"xpReward":20}]', 'Focus', '["deep"]', 1500, '2026-06-01T08:00:00Z', NULL);
        INSERT INTO daily_habits VALUES ('h_1', 'Hydrate', 'vitality', 3, 29, '2026-06-02');
        INSERT INTO custom_workouts VALUES ('w_9', 'Custom Upper', 1, '[{"id":"we_9","exerciseId":"ex_1","sets":4,"reps":15,"order":0}]');
        INSERT INTO battle_log VALUES ('b_1', '2026-06-02T12:00:00Z', 'Custom Upper', 90);
        INSERT INTO user_achievements VALUES ('a_first_blood', '2026-06-02T12:00:00Z');
        """

        XCTAssertEqual(sqlite3_exec(db, schemaAndSeed, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let originalBytes = try Data(contentsOf: dbURL)
        let imported = try LegacySQLiteImporter.importDatabase(from: dbURL)

        XCTAssertEqual(try Data(contentsOf: dbURL), originalBytes)
        XCTAssertEqual(imported.profile?.displayName, "Sam")
        XCTAssertEqual(imported.profile?.globalXP, 420)
        XCTAssertEqual(imported.profile?.pillarXP.physical, 200)
        XCTAssertEqual(imported.profile?.unlockedAchievements, ["a_first_blood"])
        XCTAssertEqual(imported.tasks.count, 1)
        XCTAssertEqual(imported.tasks.first?.chapters.first?.isCompleted, true)
        XCTAssertEqual(imported.habits.count, 1)
        XCTAssertEqual(imported.customWorkouts.count, 1)
        XCTAssertEqual(imported.battleLog.count, 1)
    }
}
