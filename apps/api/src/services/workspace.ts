import { createHash } from 'node:crypto';
import { localDateParts, zonedWallTimeToUtc } from '@goofy/core';
import type { QueryClient } from '@goofy/db';

export interface BusyInterval {
  startMs: number;
  endMs: number;
}

/**
 * Pure TypeScript iCalendar (.ics) VEVENT open-slot finder (9:00–17:00 over next 7 days, >=15 min gaps).
 */
export function parseIcsOpenSlots(icsText: string, timezone: string, now = new Date()) {
  if (!icsText.includes('BEGIN:VCALENDAR')) {
    throw new Error('Choose an iCalendar file.');
  }

  const unfolded = icsText.replace(/\r?\n[ \t]/g, '');
  const lines = unfolded.split(/\r?\n/);
  const events: Array<{ start?: string; end?: string; transp?: string; status?: string }> = [];
  let current: { start?: string; end?: string; transp?: string; status?: string } | null = null;

  for (const line of lines) {
    if (line === 'BEGIN:VEVENT') {
      current = {};
    } else if (line === 'END:VEVENT') {
      if (current) events.push(current);
      current = null;
    } else if (current) {
      const colon = line.indexOf(':');
      if (colon === -1) continue;
      const keyPart = line.slice(0, colon).toUpperCase();
      const value = line.slice(colon + 1).trim();
      const key = keyPart.split(';')[0]!;
      if (key === 'DTSTART') current.start = value;
      else if (key === 'DTEND') current.end = value;
      else if (key === 'TRANSP') current.transp = value.toUpperCase();
      else if (key === 'STATUS') current.status = value.toUpperCase();
    }
  }

  const parseIcsDt = (val: string): number | null => {
    const basicDate = /^(\d{4})(\d{2})(\d{2})$/.exec(val);
    if (basicDate) {
      const dayIso = `${basicDate[1]}-${basicDate[2]}-${basicDate[3]}`;
      return zonedWallTimeToUtc(dayIso, 0, 0, 0, timezone).getTime();
    }
    const basicDt = /^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z)?$/.exec(val);
    if (basicDt) {
      const dayIso = `${basicDt[1]}-${basicDt[2]}-${basicDt[3]}`;
      const h = Number(basicDt[4]);
      const m = Number(basicDt[5]);
      const s = Number(basicDt[6]);
      if (basicDt[7] === 'Z') {
        return Date.UTC(Number(basicDt[1]), Number(basicDt[2]) - 1, Number(basicDt[3]), h, m, s);
      }
      return zonedWallTimeToUtc(dayIso, h, m, s, timezone).getTime();
    }
    const ms = Date.parse(val);
    return Number.isFinite(ms) ? ms : null;
  };

  const busy: BusyInterval[] = [];
  for (const ev of events) {
    if (ev.transp === 'TRANSPARENT' || ev.status === 'CANCELLED') continue;
    if (!ev.start || !ev.end) continue;
    const startMs = parseIcsDt(ev.start);
    const endMs = parseIcsDt(ev.end);
    if (startMs !== null && endMs !== null && endMs > startMs) {
      busy.push({ startMs, endMs });
    }
  }
  busy.sort((a, b) => a.startMs - b.startMs);

  const fmtMin = (ms: number) => {
    const p = localDateParts(new Date(ms), timezone);
    return `${p.isoDate}T${String(p.hour).padStart(2, '0')}:${String(p.minute).padStart(2, '0')}`;
  };

  const todayParts = localDateParts(now, timezone);
  const baseDate = new Date(Date.UTC(todayParts.year, todayParts.month - 1, todayParts.day));
  const slots: Array<{ start: string; end: string }> = [];

  for (let offset = 0; offset < 7; offset++) {
    const d = new Date(baseDate.getTime() + offset * 86_400_000);
    const dayIso = `${String(d.getUTCFullYear()).padStart(4, '0')}-${String(d.getUTCMonth() + 1).padStart(2, '0')}-${String(d.getUTCDate()).padStart(2, '0')}`;
    const startOfWindow = zonedWallTimeToUtc(dayIso, 9, 0, 0, timezone).getTime();
    const finish = zonedWallTimeToUtc(dayIso, 17, 0, 0, timezone).getTime();
    let cursor = Math.max(startOfWindow, now.getTime());

    for (const item of [...busy, { startMs: finish, endMs: finish }]) {
      if (cursor >= finish) break;
      if (item.endMs <= cursor) continue;
      const gapEnd = Math.min(item.startMs, finish);
      if (gapEnd - cursor >= 15 * 60_000) {
        slots.push({ start: fmtMin(cursor), end: fmtMin(gapEnd) });
      }
      cursor = Math.max(cursor, item.endMs);
    }
  }
  return slots;
}

const BACKUP_TABLES = [
  'user_settings',
  'tasks',
  'task_occurrences',
  'task_step_drafts',
  'habits',
  'habit_check_ins',
  'water_logs',
  'races',
  'race_contributions',
  'training_completions',
  'guided_lift_drafts',
  'bodyweight_logs',
  'recovery_checkins',
  'friday_freshness',
  'daily_reflections',
  'weekly_reviews',
  'shopping_items',
  'todo_workouts',
  'imported_completions',
  'forgotten_imports',
] as const;

function sha256Canonical(obj: unknown): string {
  return createHash('sha256').update(JSON.stringify(obj)).digest('hex');
}

export async function exportUserSnapshot(tx: QueryClient, userId: string) {
  const balances = await tx.queryOne(
    `SELECT task_points::text, weekly_workouts, yearly_workouts, daily_refresh_date, daily_workout_date
     FROM user_balances WHERE user_id = $1`,
    [userId],
  );
  const tables: Record<string, unknown[]> = {};
  for (const table of BACKUP_TABLES) {
    tables[table] = (await tx.query(`SELECT * FROM ${table} WHERE user_id = $1`, [userId])).rows;
  }
  const contents = { balances, tables };
  return {
    format: 'goofy-prod-workspace-v1',
    created: new Date().toISOString(),
    sha256: sha256Canonical(contents),
    ...contents,
  };
}

export function verifyUserSnapshot(raw: unknown): {
  balances: Record<string, unknown> | null;
  tables: Record<string, Array<Record<string, unknown>>>;
} {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error('Choose a valid Goofy Mendeleev JSON backup file.');
  }
  const obj = raw as Record<string, unknown>;
  if (obj['format'] !== 'goofy-prod-workspace-v1' || typeof obj['sha256'] !== 'string') {
    throw new Error('Unsupported backup format.');
  }
  const balances = (obj['balances'] ?? null) as Record<string, unknown> | null;
  const tables = obj['tables'];
  if (!tables || typeof tables !== 'object' || Array.isArray(tables)) {
    throw new Error('Backup is missing workspace tables.');
  }
  const expected = sha256Canonical({ balances, tables });
  if (expected !== obj['sha256']) {
    throw new Error('Backup checksum verification failed.');
  }
  return {
    balances,
    tables: tables as Record<string, Array<Record<string, unknown>>>,
  };
}

export async function restoreUserSnapshot(
  tx: QueryClient,
  userId: string,
  snapshot: { balances: Record<string, unknown> | null; tables: Record<string, Array<Record<string, unknown>>> },
) {
  for (let i = BACKUP_TABLES.length - 1; i >= 0; i--) {
    await tx.query(`DELETE FROM ${BACKUP_TABLES[i]} WHERE user_id = $1`, [userId]);
  }
  await tx.query(`DELETE FROM point_ledger WHERE user_id = $1`, [userId]);

  const bal = snapshot.balances;
  if (bal) {
    await tx.query(
      `INSERT INTO user_balances (user_id, task_points, weekly_workouts, yearly_workouts, daily_refresh_date, daily_workout_date, updated_at)
       VALUES ($1, $2::numeric, $3, $4, $5, $6, NOW())
       ON CONFLICT (user_id) DO UPDATE SET
         task_points = EXCLUDED.task_points,
         weekly_workouts = EXCLUDED.weekly_workouts,
         yearly_workouts = EXCLUDED.yearly_workouts,
         daily_refresh_date = EXCLUDED.daily_refresh_date,
         daily_workout_date = EXCLUDED.daily_workout_date,
         updated_at = NOW()`,
      [
        userId,
        String(bal['task_points'] ?? '0'),
        Number(bal['weekly_workouts'] ?? 0),
        Number(bal['yearly_workouts'] ?? 0),
        (bal['daily_refresh_date'] as string | null) ?? null,
        (bal['daily_workout_date'] as string | null) ?? null,
      ],
    );
  }

  for (const row of snapshot.tables['user_settings'] || []) {
    await tx.query(
      `INSERT INTO user_settings (user_id, key, value) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
      [userId, String(row['key']), String(row['value'] ?? '')],
    );
  }

  const taskRows = [...(snapshot.tables['tasks'] || [])].sort((a, b) => {
    const ap = a['parent_id'] == null ? 0 : 1;
    const bp = b['parent_id'] == null ? 0 : 1;
    return ap - bp || Number(a['id'] ?? 0) - Number(b['id'] ?? 0);
  });
  const taskIdMap = new Map<number, number>();
  for (const row of taskRows) {
    const oldParent = row['parent_id'] != null ? Number(row['parent_id']) : null;
    const newParent = oldParent != null ? taskIdMap.get(oldParent) ?? null : null;
    if (oldParent != null && newParent == null) continue;
    const inserted = await tx.queryOne<{ id: number }>(
      `INSERT INTO tasks (
         user_id, legacy_id, title, description, parent_id, completed, progress, repeat_interval,
         last_completed_at, is_priority, completion_points, goal, planned_day, deadline,
         source_url, duration_minutes, race_points, schedule_days, weekly_quota, schedule_paused
       ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20)
       RETURNING id`,
      [
        userId,
        row['legacy_id'] != null ? Number(row['legacy_id']) : null,
        String(row['title'] ?? ''),
        (row['description'] as string | null) ?? null,
        newParent,
        Boolean(row['completed']),
        Number(row['progress'] ?? 0),
        (row['repeat_interval'] as string | null) ?? null,
        (row['last_completed_at'] as string | null) ?? null,
        Boolean(row['is_priority']),
        row['completion_points'] != null ? Number(row['completion_points']) : null,
        (row['goal'] as string | null) ?? null,
        (row['planned_day'] as string | null) ?? null,
        (row['deadline'] as string | null) ?? null,
        (row['source_url'] as string | null) ?? null,
        row['duration_minutes'] != null ? Number(row['duration_minutes']) : null,
        Number(row['race_points'] ?? 0),
        (row['schedule_days'] as string | null) ?? null,
        row['weekly_quota'] != null ? Number(row['weekly_quota']) : null,
        Boolean(row['schedule_paused']),
      ],
    );
    if (inserted && row['id'] != null) {
      taskIdMap.set(Number(row['id']), Number(inserted.id));
    }
  }

  for (const row of snapshot.tables['task_occurrences'] || []) {
    const mappedTaskId = taskIdMap.get(Number(row['task_id']));
    if (!mappedTaskId) continue;
    await tx.query(
      `INSERT INTO task_occurrences (user_id, task_id, occurrence_key, planned_day, status, completed_at, title, moved)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8) ON CONFLICT DO NOTHING`,
      [
        userId,
        mappedTaskId,
        String(row['occurrence_key']),
        (row['planned_day'] as string | null) ?? null,
        String(row['status'] ?? 'open'),
        (row['completed_at'] as string | null) ?? null,
        String(row['title'] ?? ''),
        Boolean(row['moved']),
      ],
    );
  }

  for (const row of snapshot.tables['task_step_drafts'] || []) {
    const mappedTaskId = taskIdMap.get(Number(row['task_id']));
    if (!mappedTaskId) continue;
    await tx.query(
      `INSERT INTO task_step_drafts (user_id, task_id, request_id, fingerprint, added, existing)
       VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT DO NOTHING`,
      [
        userId,
        mappedTaskId,
        String(row['request_id']),
        String(row['fingerprint']),
        Number(row['added'] ?? 0),
        Number(row['existing'] ?? 0),
      ],
    );
  }

  const habitIdMap = new Map<number, number>();
  for (const row of snapshot.tables['habits'] || []) {
    const inserted = await tx.queryOne<{ id: number }>(
      `INSERT INTO habits (user_id, title, kind, streak, last_completed_at)
       VALUES ($1, $2, $3, $4, $5) RETURNING id`,
      [
        userId,
        String(row['title'] ?? ''),
        String(row['kind'] ?? 'build'),
        Number(row['streak'] ?? 0),
        (row['last_completed_at'] as string | null) ?? null,
      ],
    );
    if (inserted && row['id'] != null) {
      habitIdMap.set(Number(row['id']), Number(inserted.id));
    }
  }

  for (const row of snapshot.tables['habit_check_ins'] || []) {
    const mappedHabitId = habitIdMap.get(Number(row['habit_id']));
    if (!mappedHabitId) continue;
    await tx.query(
      `INSERT INTO habit_check_ins (user_id, habit_id, date) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
      [userId, mappedHabitId, String(row['date'])],
    );
  }

  for (const row of snapshot.tables['water_logs'] || []) {
    await tx.query(
      `INSERT INTO water_logs (user_id, date, count, partial_ml) VALUES ($1, $2, $3, $4) ON CONFLICT DO NOTHING`,
      [userId, String(row['date']), Number(row['count'] ?? 0), Number(row['partial_ml'] ?? 0)],
    );
  }

  for (const row of snapshot.tables['races'] || []) {
    await tx.query(
      `INSERT INTO races (user_id, week_start, target, starts_at, ends_at, paused_at, include_health)
       VALUES ($1, $2, $3, $4, $5, $6, $7) ON CONFLICT DO NOTHING`,
      [
        userId,
        String(row['week_start']),
        Number(row['target'] ?? 10),
        String(row['starts_at']),
        String(row['ends_at']),
        (row['paused_at'] as string | null) ?? null,
        Boolean(row['include_health']),
      ],
    );
  }

  for (const row of snapshot.tables['race_contributions'] || []) {
    await tx.query(
      `INSERT INTO race_contributions (user_id, week_start, occurrence, kind, title, goal, day, occurred_at, amount, rule_version)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      [
        userId,
        String(row['week_start']),
        String(row['occurrence']),
        String(row['kind']),
        String(row['title']),
        String(row['goal'] ?? ''),
        String(row['day']),
        String(row['occurred_at']),
        Number(row['amount'] ?? 0),
        Number(row['rule_version'] ?? 1),
      ],
    );
  }

  for (const row of snapshot.tables['training_completions'] || []) {
    const details = typeof row['planned_details'] === 'string' ? row['planned_details'] : JSON.stringify(row['planned_details'] ?? {});
    await tx.query(
      `INSERT INTO training_completions (user_id, day, slot, title, kind, completed_at, plan_version, planned_details, status)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9) ON CONFLICT DO NOTHING`,
      [
        userId,
        String(row['day']),
        String(row['slot']),
        String(row['title']),
        String(row['kind']),
        String(row['completed_at']),
        Number(row['plan_version'] ?? 5),
        details,
        String(row['status'] ?? 'completed'),
      ],
    );
  }

  for (const row of snapshot.tables['guided_lift_drafts'] || []) {
    const block = typeof row['block'] === 'string' ? row['block'] : JSON.stringify(row['block'] ?? {});
    const draft = typeof row['draft'] === 'string' ? row['draft'] : JSON.stringify(row['draft'] ?? {});
    await tx.query(
      `INSERT INTO guided_lift_drafts (user_id, day, slot, revision, previous_revision, block, draft)
       VALUES ($1, $2, $3, $4, $5, $6::jsonb, $7::jsonb) ON CONFLICT DO NOTHING`,
      [
        userId,
        String(row['day']),
        String(row['slot']),
        Number(row['revision'] ?? 1),
        Number(row['previous_revision'] ?? 0),
        block,
        draft,
      ],
    );
  }

  for (const row of snapshot.tables['bodyweight_logs'] || []) {
    await tx.query(
      `INSERT INTO bodyweight_logs (user_id, day, kg, condition, measured_time)
       VALUES ($1, $2, $3, $4, $5) ON CONFLICT DO NOTHING`,
      [
        userId,
        String(row['day']),
        Number(row['kg']),
        (row['condition'] as string | null) ?? null,
        (row['measured_time'] as string | null) ?? null,
      ],
    );
  }

  for (const row of snapshot.tables['recovery_checkins'] || []) {
    const rec = typeof row['record'] === 'string' ? row['record'] : JSON.stringify(row['record'] ?? {});
    await tx.query(
      `INSERT INTO recovery_checkins (user_id, day, record) VALUES ($1, $2, $3::jsonb) ON CONFLICT DO NOTHING`,
      [userId, String(row['day']), rec],
    );
  }

  for (const row of snapshot.tables['friday_freshness'] || []) {
    await tx.query(
      `INSERT INTO friday_freshness (user_id, day, score) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
      [userId, String(row['day']), Number(row['score'])],
    );
  }

  for (const row of snapshot.tables['daily_reflections'] || []) {
    await tx.query(
      `INSERT INTO daily_reflections (user_id, date, note) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
      [userId, String(row['date']), String(row['note'] ?? '')],
    );
  }

  for (const row of snapshot.tables['weekly_reviews'] || []) {
    await tx.query(
      `INSERT INTO weekly_reviews (user_id, week_start, note) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
      [userId, String(row['week_start']), String(row['note'] ?? '')],
    );
  }

  for (const row of snapshot.tables['shopping_items'] || []) {
    await tx.query(
      `INSERT INTO shopping_items (user_id, name, level, points_required, progress, completed)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      [
        userId,
        String(row['name'] ?? ''),
        Number(row['level'] ?? 1),
        Number(row['points_required'] ?? 1),
        Number(row['progress'] ?? 0),
        Boolean(row['completed']),
      ],
    );
  }

  for (const row of snapshot.tables['todo_workouts'] || []) {
    await tx.query(
      `INSERT INTO todo_workouts (user_id, exercise_name, date_added, completed)
       VALUES ($1, $2, $3, $4)`,
      [userId, String(row['exercise_name'] ?? ''), String(row['date_added'] ?? ''), Boolean(row['completed'])],
    );
  }

  for (const row of snapshot.tables['imported_completions'] || []) {
    const mappedTaskId = taskIdMap.get(Number(row['task_id'])) ?? Number(row['task_id']);
    await tx.query(
      `INSERT INTO imported_completions (user_id, external_id, completed_at, task_id, occurrence)
       VALUES ($1, $2, $3, $4, $5) ON CONFLICT DO NOTHING`,
      [userId, String(row['external_id']), String(row['completed_at']), mappedTaskId, String(row['occurrence'])],
    );
  }

  for (const row of snapshot.tables['forgotten_imports'] || []) {
    await tx.query(
      `INSERT INTO forgotten_imports (user_id, fingerprint) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
      [userId, String(row['fingerprint'])],
    );
  }
}
