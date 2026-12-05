import { createHash } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { afterEach, describe, expect, it } from 'vitest';
import { createDatabase, runMigrations, type Database } from '@goofy/db';
import { defaultProdDataDir, importLegacySqlite } from '../src/index.js';

describe('@goofy/importer read-only SQLite import', () => {
  const cleanups: Array<() => Promise<void> | void> = [];

  afterEach(async () => {
    while (cleanups.length > 0) {
      await cleanups.pop()!();
    }
  });

  it('imports full Goofy Mendeleev SQLite workspace without modifying the source DB', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'goofy-legacy-src-'));
    const sqlitePath = join(dir, 'tracker.db');
    cleanups.push(() => rmSync(dir, { recursive: true, force: true }));

    const sqlite = new DatabaseSync(sqlitePath);
    sqlite.exec(`
      CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
      CREATE TABLE tasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT, description TEXT, parent_id INTEGER,
        completed BOOLEAN DEFAULT 0, progress REAL DEFAULT 0, repeat_interval TEXT,
        last_completed_at TEXT, is_priority BOOLEAN DEFAULT 0, completion_points INTEGER,
        goal TEXT, planned_day TEXT, deadline TEXT, source_url TEXT, duration_minutes INTEGER,
        race_points INTEGER NOT NULL DEFAULT 0, schedule_days TEXT, weekly_quota INTEGER,
        schedule_paused INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE task_occurrences (
        task_id INTEGER NOT NULL, occurrence_key TEXT NOT NULL, planned_day TEXT,
        status TEXT NOT NULL, completed_at TEXT, title TEXT NOT NULL, moved INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(task_id, occurrence_key)
      );
      CREATE TABLE habits (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT, streak INTEGER DEFAULT 0, last_completed_at TEXT, kind TEXT NOT NULL DEFAULT 'quit');
      CREATE TABLE habit_check_ins (habit_id INTEGER NOT NULL, date TEXT NOT NULL, PRIMARY KEY(habit_id, date));
      CREATE TABLE water_log (id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT UNIQUE NOT NULL, count INTEGER DEFAULT 0, partial_ml INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE races (week_start TEXT PRIMARY KEY, target INTEGER NOT NULL, starts_at TEXT NOT NULL, ends_at TEXT NOT NULL, paused_at TEXT, include_health INTEGER NOT NULL);
      CREATE TABLE race_contributions (id INTEGER PRIMARY KEY, week_start TEXT NOT NULL, occurrence TEXT NOT NULL, kind TEXT NOT NULL, title TEXT NOT NULL, goal TEXT NOT NULL, day TEXT NOT NULL, occurred_at TEXT NOT NULL, amount INTEGER NOT NULL, rule_version INTEGER NOT NULL DEFAULT 1);
      CREATE TABLE training_completions (day TEXT NOT NULL, slot TEXT NOT NULL, title TEXT NOT NULL, kind TEXT NOT NULL, completed_at TEXT NOT NULL, plan_version INTEGER NOT NULL, planned_details TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'completed', PRIMARY KEY(day, slot));
      CREATE TABLE bodyweight_log (day TEXT PRIMARY KEY NOT NULL, kg REAL NOT NULL);
      CREATE TABLE bodyweight_context (day TEXT PRIMARY KEY NOT NULL, condition TEXT NOT NULL, measured_time TEXT);
      CREATE TABLE daily_reflections (date TEXT PRIMARY KEY, note TEXT NOT NULL);
      CREATE TABLE weekly_reviews (week_start TEXT PRIMARY KEY, note TEXT NOT NULL);
      CREATE TABLE shopping_items (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, level INTEGER, points_required INTEGER, progress INTEGER DEFAULT 0, completed BOOLEAN DEFAULT 0);
    `);

    const bigPoints = '9007199254740993123'; // larger than JS MAX_SAFE_INTEGER
    sqlite.prepare(`INSERT INTO settings (key, value) VALUES (?, ?)`).run('task_points', bigPoints);
    sqlite.prepare(`INSERT INTO settings (key, value) VALUES (?, ?)`).run('weekly_workouts', '3');
    sqlite.prepare(`INSERT INTO settings (key, value) VALUES (?, ?)`).run('yearly_workouts', '84');
    sqlite.prepare(`INSERT INTO settings (key, value) VALUES (?, ?)`).run('theme', 'dark');
    sqlite.prepare(`INSERT INTO settings (key, value) VALUES (?, ?)`).run('athlete_checkin:2026-12-04', JSON.stringify({ sleep_hours: 8, protein_g: 135 }));
    sqlite.prepare(`INSERT INTO settings (key, value) VALUES (?, ?)`).run('athlete_friday_freshness:2026-12-04', '4');

    sqlite.prepare(`INSERT INTO tasks (id, title, is_priority, race_points) VALUES (1, 'Parent Task', 1, 3)`).run();
    sqlite.prepare(`INSERT INTO tasks (id, title, parent_id, completed) VALUES (2, 'Child Step', 1, 1)`).run();
    sqlite.prepare(`INSERT INTO task_occurrences VALUES (1, 'once', '2026-12-04', 'open', NULL, 'Parent Task', 0)`).run();

    sqlite.prepare(`INSERT INTO habits (id, title, streak, last_completed_at, kind) VALUES (1, 'Read 20m', 5, NULL, 'build')`).run();
    sqlite.prepare(`INSERT INTO habit_check_ins VALUES (1, '2026-12-04')`).run();
    sqlite.prepare(`INSERT INTO habits (id, title, streak, last_completed_at, kind) VALUES (2, 'Alcohol-free', 12, '2026-12-04', 'quit')`).run();

    sqlite.prepare(`INSERT INTO water_log (date, count, partial_ml) VALUES ('2026-12-04', 2, 450)`).run();
    sqlite.prepare(`INSERT INTO races VALUES ('2026-11-30', 20, '2026-11-30T08:00:00+02:00', '2026-12-07T00:00:00+02:00', NULL, 1)`).run();
    sqlite.prepare(`INSERT INTO race_contributions VALUES (1, '2026-11-30', 'water:2026-12-04', 'water', 'First water bottle', '', '2026-12-04', '2026-12-04T09:00:00+02:00', 1, 1)`).run();
    sqlite.prepare(`INSERT INTO training_completions VALUES ('2026-12-04', 'boxing', 'Boxing · Sparring', 'session', '2026-12-04T19:00:00+02:00', 5, '{"minutes":60,"tracking":{"rpe":7}}', 'completed')`).run();
    sqlite.prepare(`INSERT INTO bodyweight_log VALUES ('2026-12-04', 64.5)`).run();
    sqlite.prepare(`INSERT INTO bodyweight_context VALUES ('2026-12-04', 'morning', '07:15')`).run();
    sqlite.prepare(`INSERT INTO daily_reflections VALUES ('2026-12-04', 'Sharp footwork')`).run();
    sqlite.prepare(`INSERT INTO weekly_reviews VALUES ('2026-11-30', 'Solid week')`).run();
    sqlite.prepare(`INSERT INTO shopping_items (name, level, points_required, completed) VALUES ('New wraps', 2, 4, 0)`).run();
    sqlite.close();

    const hashBefore = createHash('sha256').update(readFileSync(sqlitePath)).digest('hex');

    const db: Database = await createDatabase({ dataDir: 'memory://' });
    cleanups.push(() => db.close());
    await runMigrations(db);

    const summary = await importLegacySqlite({
      db,
      sourcePath: sqlitePath,
      email: 'local@goofy.local',
      timezone: 'Africa/Johannesburg',
    });

    const hashAfter = createHash('sha256').update(readFileSync(sqlitePath)).digest('hex');
    expect(hashAfter).toBe(hashBefore);
    expect(summary.tasks).toBe(2);
    expect(summary.habits).toBe(2);
    expect(summary.habitCheckIns).toBe(1);
    expect(summary.waterLogs).toBe(1);
    expect(summary.races).toBe(1);
    expect(summary.raceContributions).toBe(1);
    expect(summary.trainingCompletions).toBe(1);
    expect(summary.bodyweightLogs).toBe(1);
    expect(summary.taskPoints).toBe(bigPoints);

    const bal = await db.queryOne<{ task_points: string; yearly_workouts: number }>(
      `SELECT task_points::text, yearly_workouts FROM user_balances WHERE user_id = $1`,
      [summary.userId],
    );
    expect(bal?.task_points).toBe(bigPoints);
    expect(bal?.yearly_workouts).toBe(84);

    // Parent/child remapping integrity check
    const child = await db.queryOne<{ parent_id: string | null; title: string }>(
      `SELECT parent_id::text, title FROM tasks WHERE user_id = $1 AND title = 'Child Step'`,
      [summary.userId],
    );
    expect(child?.parent_id).not.toBeNull();

    // Duplicate import blocked unless forceReplace
    await expect(
      importLegacySqlite({ db, sourcePath: sqlitePath, email: 'local@goofy.local' }),
    ).rejects.toThrow(/already imported/i);
  });

  it('resolves macOS prod data directory to Goofy Mendeleev Prod/pgdata', () => {
    expect(defaultProdDataDir('darwin')).toMatch(/Library[\\/]Application Support[\\/]Goofy Mendeleev Prod[\\/]pgdata$/);
  });
});
