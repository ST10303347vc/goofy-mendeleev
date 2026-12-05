import { createHash, randomUUID } from 'node:crypto';
import { copyFileSync, existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { DomainError, systemTimezone } from '@goofy/core';
import { hashPassword, randomToken, type Database, type QueryClient } from '@goofy/db';

export interface ImportOptions {
  db: Database;
  sourcePath: string;
  userId?: string;
  email?: string;
  timezone?: string;
  forceReplace?: boolean;
}

export interface ImportSummary {
  userId: string;
  sourceSha256: string;
  tasks: number;
  taskOccurrences: number;
  habits: number;
  habitCheckIns: number;
  waterLogs: number;
  races: number;
  raceContributions: number;
  trainingCompletions: number;
  bodyweightLogs: number;
  shoppingItems: number;
  reflections: number;
  weeklyReviews: number;
  taskPoints: string;
}

export function defaultLegacySqlitePath(): string {
  if (process.platform === 'win32') {
    const localAppData = process.env['LOCALAPPDATA'] || join(process.env['USERPROFILE'] || '', 'AppData', 'Local');
    return join(localAppData, 'Goofy Mendeleev', 'tracker.db');
  }
  if (process.platform === 'darwin') {
    return join(process.env['HOME'] || '', 'Library', 'Application Support', 'Goofy Mendeleev', 'tracker.db');
  }
  const xdg = process.env['XDG_DATA_HOME'] || join(process.env['HOME'] || '', '.local', 'share');
  return join(xdg, 'goofy-mendeleev', 'tracker.db');
}

export function defaultProdDataDir(platform: NodeJS.Platform = process.platform): string {
  if (platform === 'win32') {
    const localAppData = process.env['LOCALAPPDATA'] || join(process.env['USERPROFILE'] || '', 'AppData', 'Local');
    return join(localAppData, 'Goofy Mendeleev Prod', 'pgdata');
  }
  if (platform === 'darwin') {
    return join(process.env['HOME'] || '.', 'Library', 'Application Support', 'Goofy Mendeleev Prod', 'pgdata');
  }
  const xdg = process.env['XDG_DATA_HOME'] || join(process.env['HOME'] || '.', '.local', 'share');
  return join(xdg, 'goofy-mendeleev-prod', 'pgdata');
}

function sqliteTables(sqlite: DatabaseSync): Set<string> {
  const rows = sqlite.prepare(`SELECT name FROM sqlite_master WHERE type = 'table'`).all() as Array<{ name: string }>;
  return new Set(rows.map((r) => r.name));
}

function sqliteColumns(sqlite: DatabaseSync, table: string): Set<string> {
  const rows = sqlite.prepare(`PRAGMA table_info("${table}")`).all() as Array<{ name: string }>;
  return new Set(rows.map((r) => r.name));
}

function parseJsonSafe(raw: string | null | undefined, fallback: unknown = {}): string {
  if (!raw) return JSON.stringify(fallback);
  try {
    return JSON.stringify(JSON.parse(raw));
  } catch {
    return JSON.stringify(fallback);
  }
}

export async function ensureImportUser(
  tx: QueryClient,
  options: { userId?: string; email?: string; timezone?: string },
): Promise<string> {
  if (options.userId) {
    const found = await tx.queryOne<{ id: string }>(`SELECT id FROM users WHERE id = $1`, [options.userId]);
    if (!found) {
      throw new DomainError(`Target user ${options.userId} not found.`, 404, 'USER_NOT_FOUND');
    }
    return found.id;
  }

  const email = (options.email || 'local@goofy.local').trim().toLowerCase();
  const existing = await tx.queryOne<{ id: string }>(`SELECT id FROM users WHERE email = $1`, [email]);
  if (existing) return existing.id;

  const id = randomUUID();
  const pwHash = await hashPassword(randomToken(24));
  const tz = options.timezone || systemTimezone();
  await tx.query(
    `INSERT INTO users (id, email, password_hash, display_name, timezone, role)
     VALUES ($1, $2, $3, $4, $5, 'user')`,
    [id, email, pwHash, email === 'local@goofy.local' ? 'Local Athlete' : email.split('@')[0] || 'User', tz],
  );
  await tx.query(`INSERT INTO user_balances (user_id) VALUES ($1) ON CONFLICT (user_id) DO NOTHING`, [id]);
  return id;
}

export async function importLegacySqlite(options: ImportOptions): Promise<ImportSummary> {
  const sourcePath = resolve(options.sourcePath);
  if (!existsSync(sourcePath)) {
    throw new DomainError(`Legacy SQLite file not found: ${sourcePath}`, 404, 'SOURCE_NOT_FOUND');
  }

  const tempDir = mkdtempSync(join(tmpdir(), 'goofy-import-'));
  const copyPath = join(tempDir, 'tracker-copy.db');
  let sqlite: DatabaseSync | null = null;

  try {
    // Copy first so the original SQLite file is never opened for writing or locked.
    copyFileSync(sourcePath, copyPath);
    const sourceSha256 = createHash('sha256').update(readFileSync(copyPath)).digest('hex');

    sqlite = new DatabaseSync(copyPath, { readOnly: true });
    const check = sqlite.prepare('PRAGMA quick_check').get() as Record<string, string> | undefined;
    const checkValue = check ? Object.values(check)[0] : null;
    if (checkValue !== 'ok') {
      throw new DomainError('The SQLite copy failed its integrity check.', 400, 'CORRUPT_SQLITE');
    }

    const tables = sqliteTables(sqlite);
    for (const req of ['tasks', 'habits', 'settings']) {
      if (!tables.has(req)) {
        throw new DomainError(`Missing required Goofy Mendeleev table: ${req}`, 400, 'INVALID_SCHEMA');
      }
    }

    return await options.db.transaction(async (tx) => {
      const userId = await ensureImportUser(tx, options);
      const existingMarker = await tx.queryOne<{ value: string }>(
        `SELECT value FROM user_settings WHERE user_id = $1 AND key = 'legacy_import_sha256'`,
        [userId],
      );
      if (existingMarker && !options.forceReplace) {
        throw new DomainError(
          'Legacy workspace was already imported for this user. Pass --force-replace to overwrite.',
          409,
          'ALREADY_IMPORTED',
        );
      }

      if (options.forceReplace) {
        const wipeTables = [
          'imported_completions',
          'forgotten_imports',
          'task_step_drafts',
          'task_occurrences',
          'tasks',
          'habit_check_ins',
          'habits',
          'water_logs',
          'race_contributions',
          'races',
          'training_completions',
          'guided_lift_drafts',
          'bodyweight_logs',
          'recovery_checkins',
          'friday_freshness',
          'daily_reflections',
          'weekly_reviews',
          'shopping_items',
          'todo_workouts',
          'point_ledger',
          'user_settings',
        ];
        for (const table of wipeTables) {
          await tx.query(`DELETE FROM ${table} WHERE user_id = $1`, [userId]);
        }
      }

      // 1. Settings -> user_balances + recovery_checkins + friday_freshness + guided_lift_drafts + user_settings
      const settingRows = sqlite!.prepare('SELECT key, value FROM settings').all() as Array<{
        key: string;
        value: string | null;
      }>;
      const settingsMap = new Map<string, string>();
      for (const row of settingRows) {
        if (row.key !== null && row.value !== null) settingsMap.set(row.key, String(row.value));
      }

      const taskPoints = settingsMap.get('task_points') || '0';
      const weeklyWorkouts = Number(settingsMap.get('weekly_workouts') || 0) || 0;
      const yearlyWorkouts = Number(settingsMap.get('yearly_workouts') || 0) || 0;
      const dailyRefreshDate = settingsMap.get('daily_refresh_date') ?? null;
      const dailyWorkoutDate = settingsMap.get('daily_workout_date') ?? null;

      await tx.query(
        `INSERT INTO user_balances (user_id, task_points, weekly_workouts, yearly_workouts, daily_refresh_date, daily_workout_date)
         VALUES ($1, $2::numeric, $3, $4, $5, $6)
         ON CONFLICT (user_id) DO UPDATE SET
           task_points = EXCLUDED.task_points,
           weekly_workouts = EXCLUDED.weekly_workouts,
           yearly_workouts = EXCLUDED.yearly_workouts,
           daily_refresh_date = EXCLUDED.daily_refresh_date,
           daily_workout_date = EXCLUDED.daily_workout_date,
           updated_at = NOW()`,
        [userId, taskPoints, weeklyWorkouts, yearlyWorkouts, dailyRefreshDate, dailyWorkoutDate],
      );

      if (BigInt(taskPoints) !== 0n) {
        await tx.query(
          `INSERT INTO point_ledger (user_id, delta, source_kind, source_ref, idempotency_key)
           VALUES ($1, $2::numeric, 'legacy_import', $3, $4)
           ON CONFLICT (user_id, idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING`,
          [userId, taskPoints, sourceSha256, `legacy-import:${sourceSha256}`],
        );
      }

      const balanceKeys = new Set([
        'task_points',
        'weekly_workouts',
        'yearly_workouts',
        'daily_refresh_date',
        'daily_workout_date',
      ]);

      for (const [key, value] of settingsMap.entries()) {
        if (balanceKeys.has(key)) continue;
        if (key.startsWith('athlete_checkin:')) {
          const day = key.slice('athlete_checkin:'.length);
          await tx.query(
            `INSERT INTO recovery_checkins (user_id, day, record) VALUES ($1, $2, $3::jsonb)
             ON CONFLICT (user_id, day) DO UPDATE SET record = EXCLUDED.record`,
            [userId, day, parseJsonSafe(value, {})],
          );
          continue;
        }
        if (key.startsWith('athlete_friday_freshness:')) {
          const day = key.slice('athlete_friday_freshness:'.length);
          const score = Number(value);
          if (Number.isInteger(score) && score >= 1 && score <= 5) {
            await tx.query(
              `INSERT INTO friday_freshness (user_id, day, score) VALUES ($1, $2, $3)
               ON CONFLICT (user_id, day) DO UPDATE SET score = EXCLUDED.score`,
              [userId, day, score],
            );
          }
          continue;
        }
        if (key.startsWith('guided_lift:')) {
          const rest = key.slice('guided_lift:'.length);
          const sep = rest.indexOf(':');
          if (sep > 0) {
            const day = rest.slice(0, sep);
            const slot = rest.slice(sep + 1);
            try {
              const rec = JSON.parse(value) as {
                revision?: number;
                previous_revision?: number;
                block?: unknown;
                draft?: unknown;
              };
              await tx.query(
                `INSERT INTO guided_lift_drafts (user_id, day, slot, revision, previous_revision, block, draft)
                 VALUES ($1, $2, $3, $4, $5, $6::jsonb, $7::jsonb)
                 ON CONFLICT (user_id, day, slot) DO UPDATE SET
                   revision = EXCLUDED.revision, previous_revision = EXCLUDED.previous_revision,
                   block = EXCLUDED.block, draft = EXCLUDED.draft`,
                [
                  userId,
                  day,
                  slot,
                  Number(rec.revision || 1),
                  Number(rec.previous_revision || 0),
                  JSON.stringify(rec.block || {}),
                  JSON.stringify(rec.draft || {}),
                ],
              );
            } catch {
              // Skip malformed draft
            }
          }
          continue;
        }
        await tx.query(
          `INSERT INTO user_settings (user_id, key, value) VALUES ($1, $2, $3)
           ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
          [userId, key, value],
        );
      }

      // If legacy DB has athlete plan settings, align user timezone to Africa/Johannesburg if unset
      if (
        (settingsMap.has('athlete_plan_start') || settingsMap.has('athlete_eight_week_start')) &&
        !options.timezone
      ) {
        await tx.query(`UPDATE users SET timezone = 'Africa/Johannesburg' WHERE id = $1`, [userId]);
      }

      // 2. Tasks (multi-pass so parent_id always resolves)
      const taskRows = sqlite!.prepare('SELECT * FROM tasks ORDER BY id').all() as Array<Record<string, any>>;
      const taskIdMap = new Map<number, number>();
      let remaining = [...taskRows];
      while (remaining.length > 0) {
        const nextRemaining: Array<Record<string, any>> = [];
        let progressed = false;
        for (const row of remaining) {
          const legacyParent = row['parent_id'] as number | null;
          if (legacyParent !== null && !taskIdMap.has(legacyParent)) {
            nextRemaining.push(row);
            continue;
          }
          const newParentId = legacyParent !== null ? taskIdMap.get(legacyParent)! : null;
          const inserted = await tx.queryOne<{ id: number }>(
            `INSERT INTO tasks (
               user_id, legacy_id, title, description, parent_id, completed, progress,
               repeat_interval, last_completed_at, is_priority, completion_points,
               goal, planned_day, deadline, source_url, duration_minutes,
               race_points, schedule_days, weekly_quota, schedule_paused
             ) VALUES (
               $1, $2, $3, $4, $5, $6, $7,
               $8, $9, $10, $11,
               $12, $13, $14, $15, $16,
               $17, $18, $19, $20
             ) RETURNING id`,
            [
              userId,
              Number(row['id']),
              String(row['title'] ?? ''),
              row['description'] ?? null,
              newParentId,
              Boolean(row['completed']),
              Number(row['progress'] ?? 0),
              row['repeat_interval'] ?? null,
              row['last_completed_at'] ?? null,
              Boolean(row['is_priority']),
              row['completion_points'] ?? null,
              row['goal'] ?? null,
              row['planned_day'] ?? null,
              row['deadline'] ?? null,
              row['source_url'] ?? null,
              row['duration_minutes'] ?? null,
              Number(row['race_points'] ?? 0),
              row['schedule_days'] ?? null,
              row['weekly_quota'] ?? null,
              Boolean(row['schedule_paused']),
            ],
          );
          taskIdMap.set(Number(row['id']), Number(inserted!.id));
          progressed = true;
        }
        if (!progressed) {
          // Orphaned parent references fallback to top-level
          for (const row of nextRemaining) {
            row['parent_id'] = null;
          }
        }
        remaining = nextRemaining;
      }

      // 3. Task occurrences & step drafts
      let taskOccurrencesCount = 0;
      if (tables.has('task_occurrences')) {
        const occRows = sqlite!.prepare('SELECT * FROM task_occurrences').all() as Array<Record<string, any>>;
        for (const occ of occRows) {
          const newTaskId = taskIdMap.get(Number(occ['task_id']));
          if (!newTaskId) continue;
          await tx.query(
            `INSERT INTO task_occurrences (user_id, task_id, occurrence_key, planned_day, status, completed_at, title, moved)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
             ON CONFLICT (user_id, task_id, occurrence_key) DO NOTHING`,
            [
              userId,
              newTaskId,
              String(occ['occurrence_key']),
              occ['planned_day'] ?? null,
              String(occ['status']),
              occ['completed_at'] ?? null,
              String(occ['title'] ?? ''),
              Boolean(occ['moved']),
            ],
          );
          taskOccurrencesCount += 1;
        }
      }

      if (tables.has('task_step_drafts')) {
        const drafts = sqlite!.prepare('SELECT * FROM task_step_drafts').all() as Array<Record<string, any>>;
        for (const d of drafts) {
          const newTaskId = taskIdMap.get(Number(d['task_id']));
          if (!newTaskId) continue;
          await tx.query(
            `INSERT INTO task_step_drafts (user_id, task_id, request_id, fingerprint, added, existing)
             VALUES ($1, $2, $3, $4, $5, $6)
             ON CONFLICT (user_id, task_id, request_id) DO NOTHING`,
            [userId, newTaskId, String(d['request_id']), String(d['fingerprint']), Number(d['added']), Number(d['existing'])],
          );
        }
      }

      // 4. Habits & check-ins
      const habitRows = sqlite!.prepare('SELECT * FROM habits ORDER BY id').all() as Array<Record<string, any>>;
      const habitIdMap = new Map<number, number>();
      for (const h of habitRows) {
        const kind = h['kind'] === 'build' ? 'build' : 'quit';
        const inserted = await tx.queryOne<{ id: number }>(
          `INSERT INTO habits (user_id, title, kind, streak, last_completed_at)
           VALUES ($1, $2, $3, $4, $5) RETURNING id`,
          [userId, String(h['title'] ?? ''), kind, Number(h['streak'] ?? 0), h['last_completed_at'] ?? null],
        );
        habitIdMap.set(Number(h['id']), Number(inserted!.id));
      }

      let habitCheckInsCount = 0;
      if (tables.has('habit_check_ins')) {
        const checkIns = sqlite!.prepare('SELECT habit_id, date FROM habit_check_ins').all() as Array<{
          habit_id: number;
          date: string;
        }>;
        for (const ci of checkIns) {
          const newHabitId = habitIdMap.get(Number(ci.habit_id));
          if (!newHabitId) continue;
          await tx.query(
            `INSERT INTO habit_check_ins (user_id, habit_id, date) VALUES ($1, $2, $3)
             ON CONFLICT (user_id, habit_id, date) DO NOTHING`,
            [userId, newHabitId, String(ci.date)],
          );
          habitCheckInsCount += 1;
        }
      }

      // 5. Water logs
      let waterLogsCount = 0;
      if (tables.has('water_log')) {
        const waterCols = sqliteColumns(sqlite!, 'water_log');
        const waterRows = sqlite!.prepare('SELECT * FROM water_log').all() as Array<Record<string, any>>;
        for (const w of waterRows) {
          await tx.query(
            `INSERT INTO water_logs (user_id, date, count, partial_ml) VALUES ($1, $2, $3, $4)
             ON CONFLICT (user_id, date) DO UPDATE SET count = EXCLUDED.count, partial_ml = EXCLUDED.partial_ml`,
            [
              userId,
              String(w['date']),
              Number(w['count'] ?? 0),
              waterCols.has('partial_ml') ? Number(w['partial_ml'] ?? 0) : 0,
            ],
          );
          waterLogsCount += 1;
        }
      }

      // 6. Races & race contributions
      let racesCount = 0;
      if (tables.has('races')) {
        const raceRows = sqlite!.prepare('SELECT * FROM races').all() as Array<Record<string, any>>;
        for (const r of raceRows) {
          await tx.query(
            `INSERT INTO races (user_id, week_start, target, starts_at, ends_at, paused_at, include_health)
             VALUES ($1, $2, $3, $4, $5, $6, $7)
             ON CONFLICT (user_id, week_start) DO NOTHING`,
            [
              userId,
              String(r['week_start']),
              Number(r['target']),
              String(r['starts_at']),
              String(r['ends_at']),
              r['paused_at'] ?? null,
              Boolean(r['include_health']),
            ],
          );
          racesCount += 1;
        }
      }

      let raceContribCount = 0;
      if (tables.has('race_contributions')) {
        const contribRows = sqlite!.prepare('SELECT * FROM race_contributions ORDER BY id').all() as Array<Record<string, any>>;
        for (const c of contribRows) {
          await tx.query(
            `INSERT INTO race_contributions (user_id, week_start, occurrence, kind, title, goal, day, occurred_at, amount, rule_version)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
            [
              userId,
              String(c['week_start']),
              String(c['occurrence']),
              String(c['kind']),
              String(c['title']),
              String(c['goal'] ?? ''),
              String(c['day']),
              String(c['occurred_at']),
              Number(c['amount']),
              Number(c['rule_version'] ?? 1),
            ],
          );
          raceContribCount += 1;
        }
      }

      // 7. Training completions
      let trainingCount = 0;
      if (tables.has('training_completions')) {
        const tCols = sqliteColumns(sqlite!, 'training_completions');
        const tRows = sqlite!.prepare('SELECT * FROM training_completions').all() as Array<Record<string, any>>;
        for (const t of tRows) {
          await tx.query(
            `INSERT INTO training_completions (user_id, day, slot, title, kind, completed_at, plan_version, planned_details, status)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9)
             ON CONFLICT (user_id, day, slot) DO NOTHING`,
            [
              userId,
              String(t['day']),
              String(t['slot']),
              String(t['title']),
              String(t['kind']),
              String(t['completed_at']),
              Number(t['plan_version'] ?? 5),
              parseJsonSafe(t['planned_details'], {}),
              tCols.has('status') && t['status'] === 'skipped' ? 'skipped' : 'completed',
            ],
          );
          trainingCount += 1;
        }
      }

      // 8. Bodyweight log + context
      let bwCount = 0;
      if (tables.has('bodyweight_log')) {
        const hasContext = tables.has('bodyweight_context');
        const bwRows = hasContext
          ? (sqlite!.prepare(
              `SELECT l.day, l.kg, c.condition, c.measured_time
               FROM bodyweight_log l LEFT JOIN bodyweight_context c ON c.day = l.day`,
            ).all() as Array<Record<string, any>>)
          : (sqlite!.prepare(`SELECT day, kg, NULL AS condition, NULL AS measured_time FROM bodyweight_log`).all() as Array<
              Record<string, any>
            >);
        for (const bw of bwRows) {
          await tx.query(
            `INSERT INTO bodyweight_logs (user_id, day, kg, condition, measured_time)
             VALUES ($1, $2, $3, $4, $5)
             ON CONFLICT (user_id, day) DO UPDATE SET
               kg = EXCLUDED.kg, condition = EXCLUDED.condition, measured_time = EXCLUDED.measured_time`,
            [userId, String(bw['day']), Number(bw['kg']), bw['condition'] ?? null, bw['measured_time'] ?? null],
          );
          bwCount += 1;
        }
      }

      // 9. Reflections, weekly reviews, shopping, todo_workouts, imports
      let reflectionsCount = 0;
      if (tables.has('daily_reflections')) {
        const refRows = sqlite!.prepare('SELECT date, note FROM daily_reflections').all() as Array<{
          date: string;
          note: string;
        }>;
        for (const r of refRows) {
          await tx.query(
            `INSERT INTO daily_reflections (user_id, date, note) VALUES ($1, $2, $3)
             ON CONFLICT (user_id, date) DO UPDATE SET note = EXCLUDED.note`,
            [userId, String(r.date), String(r.note)],
          );
          reflectionsCount += 1;
        }
      }

      let reviewsCount = 0;
      if (tables.has('weekly_reviews')) {
        const revRows = sqlite!.prepare('SELECT week_start, note FROM weekly_reviews').all() as Array<{
          week_start: string;
          note: string;
        }>;
        for (const r of revRows) {
          await tx.query(
            `INSERT INTO weekly_reviews (user_id, week_start, note) VALUES ($1, $2, $3)
             ON CONFLICT (user_id, week_start) DO UPDATE SET note = EXCLUDED.note`,
            [userId, String(r.week_start), String(r.note)],
          );
          reviewsCount += 1;
        }
      }

      let shoppingCount = 0;
      if (tables.has('shopping_items')) {
        const shopRows = sqlite!.prepare('SELECT * FROM shopping_items ORDER BY id').all() as Array<Record<string, any>>;
        for (const s of shopRows) {
          await tx.query(
            `INSERT INTO shopping_items (user_id, name, level, points_required, progress, completed)
             VALUES ($1, $2, $3, $4, $5, $6)`,
            [
              userId,
              String(s['name'] ?? ''),
              Number(s['level'] ?? 1),
              Number(s['points_required'] ?? 2),
              Number(s['progress'] ?? 0),
              Boolean(s['completed']),
            ],
          );
          shoppingCount += 1;
        }
      }

      if (tables.has('todo_workouts')) {
        const twRows = sqlite!.prepare('SELECT * FROM todo_workouts ORDER BY id').all() as Array<Record<string, any>>;
        for (const tw of twRows) {
          await tx.query(
            `INSERT INTO todo_workouts (user_id, exercise_name, date_added, completed)
             VALUES ($1, $2, $3, $4)`,
            [userId, String(tw['exercise_name'] ?? ''), String(tw['date_added'] ?? ''), Boolean(tw['completed'])],
          );
        }
      }

      if (tables.has('imported_completions')) {
        const icRows = sqlite!.prepare('SELECT * FROM imported_completions').all() as Array<Record<string, any>>;
        for (const ic of icRows) {
          const mappedTaskId = taskIdMap.get(Number(ic['task_id'])) ?? Number(ic['task_id']);
          await tx.query(
            `INSERT INTO imported_completions (user_id, external_id, completed_at, task_id, occurrence)
             VALUES ($1, $2, $3, $4, $5) ON CONFLICT DO NOTHING`,
            [userId, String(ic['external_id']), String(ic['completed_at']), mappedTaskId, String(ic['occurrence'])],
          );
        }
      }

      if (tables.has('forgotten_imports')) {
        const fgRows = sqlite!.prepare('SELECT fingerprint FROM forgotten_imports').all() as Array<{ fingerprint: string }>;
        for (const fg of fgRows) {
          await tx.query(
            `INSERT INTO forgotten_imports (user_id, fingerprint) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
            [userId, String(fg.fingerprint)],
          );
        }
      }

      await tx.query(
        `INSERT INTO user_settings (user_id, key, value) VALUES ($1, 'legacy_import_sha256', $2)
         ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
        [userId, sourceSha256],
      );

      return {
        userId,
        sourceSha256,
        tasks: taskIdMap.size,
        taskOccurrences: taskOccurrencesCount,
        habits: habitIdMap.size,
        habitCheckIns: habitCheckInsCount,
        waterLogs: waterLogsCount,
        races: racesCount,
        raceContributions: raceContribCount,
        trainingCompletions: trainingCount,
        bodyweightLogs: bwCount,
        shoppingItems: shoppingCount,
        reflections: reflectionsCount,
        weeklyReviews: reviewsCount,
        taskPoints,
      };
    });
  } finally {
    try {
      sqlite?.close();
    } catch {
      // ignore
    }
    rmSync(tempDir, { recursive: true, force: true });
  }
}
