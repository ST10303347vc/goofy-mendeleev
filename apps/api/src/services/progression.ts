import {
  addDaysIso,
  computeOccurrence,
  computeRacePace,
  computeRaceStatus,
  diffDaysIso,
  DomainError,
  endOfWeekInstantIso,
  isCustomWorkoutTitleForDay,
  localDateIso,
  localIsoTimestamp,
  mondayOfIso,
  weekdayIndex,
  type TaskOccurrenceLike,
  type TaskRecordLike,
} from '@goofy/core';
import type { QueryClient } from '@goofy/db';

interface RaceTotalsRow {
  week_start: string;
  target: number;
  starts_at: string;
  ends_at: string;
  paused_at: string | null;
  include_health: boolean;
  earned: string | number;
}

export async function exampleWeekAvailable(tx: QueryClient, userId: string): Promise<boolean> {
  const row = await tx.queryOne<{ value: string }>(
    `SELECT value FROM user_settings WHERE user_id = $1 AND key = 'example_week_state'`,
    [userId],
  );
  if (row && row.value !== 'new') return false;
  const exists = await tx.queryOne<{ any_data: boolean }>(
    `SELECT (
       EXISTS(SELECT 1 FROM tasks WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM habits WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM races WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM water_logs WHERE user_id = $1 AND (count > 0 OR partial_ml > 0))
       OR EXISTS(SELECT 1 FROM training_completions WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM daily_reflections WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM weekly_reviews WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM shopping_items WHERE user_id = $1)
     ) AS any_data`,
    [userId],
  );
  return !exists?.any_data;
}

export async function recordRaceContribution(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  opts: {
    kind: string;
    occurrence: string;
    title: string;
    completed: boolean;
    value: number;
    goal?: string | null;
    dayIso?: string;
  },
): Promise<void> {
  const dayIso = opts.dayIso || localDateIso(now, timezone);
  const week = mondayOfIso(dayIso);
  const race = await tx.queryOne<{
    week_start: string;
    target: number;
    starts_at: string;
    ends_at: string;
    paused_at: string | null;
    include_health: boolean;
  }>(`SELECT * FROM races WHERE user_id = $1 AND week_start = $2`, [userId, week]);

  if (!race) return;
  if (computeRaceStatus(race, now.getTime()) !== 'active' || now.getTime() < Date.parse(race.starts_at)) {
    return;
  }
  if ((opts.kind === 'training' || opts.kind === 'water') && !race.include_health) {
    return;
  }

  const last = await tx.queryOne<{
    week_start: string;
    amount: number;
    title: string;
    goal: string;
    day: string;
  }>(
    `SELECT week_start, amount, title, goal, day
     FROM race_contributions WHERE user_id = $1 AND occurrence = $2 ORDER BY id DESC LIMIT 1`,
    [userId, opts.occurrence],
  );

  let amount: number;
  let title = opts.title;
  let goal = opts.goal || '';
  let entryDay = dayIso;

  if (opts.completed) {
    if (opts.value <= 0 || (last && Number(last.amount) > 0)) return;
    amount = opts.value;
  } else {
    if (!last || Number(last.amount) < 0 || last.week_start !== week) return;
    amount = -Math.abs(Number(last.amount));
    title = last.title;
    goal = last.goal;
    entryDay = last.day;
  }

  await tx.query(
    `INSERT INTO race_contributions (user_id, week_start, occurrence, kind, title, goal, day, occurred_at, amount)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
    [userId, week, opts.occurrence, opts.kind, title, goal, entryDay, localIsoTimestamp(now, timezone), amount],
  );
}

export async function recordTrainingInRace(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  dayIso: string,
): Promise<void> {
  const week = mondayOfIso(dayIso);
  const race = await tx.queryOne<{
    week_start: string;
    target: number;
    starts_at: string;
    ends_at: string;
    paused_at: string | null;
    include_health: boolean;
  }>(`SELECT * FROM races WHERE user_id = $1 AND week_start = $2`, [userId, week]);
  if (!race || computeRaceStatus(race, now.getTime()) !== 'active' || !race.include_health) return;

  const startMs = Date.parse(race.starts_at);
  const sessions = (
    await tx.query<{ completed_at: string }>(
      `SELECT completed_at FROM training_completions
       WHERE user_id = $1 AND day = $2 AND kind = 'session' AND status = 'completed' AND slot NOT LIKE 'custom-%'`,
      [userId, dayIso],
    )
  ).rows;
  const completed = sessions.some((r) => {
    const ms = Date.parse(r.completed_at);
    return Number.isFinite(ms) && ms >= startMs;
  });

  await recordRaceContribution(tx, userId, timezone, now, {
    kind: 'training',
    occurrence: `training:${dayIso}`,
    title: 'Training session',
    completed,
    value: 1,
    dayIso,
  });
}

export async function getRaceTotals(tx: QueryClient, userId: string, timezone: string, now: Date) {
  const week = mondayOfIso(localDateIso(now, timezone));
  const row = await tx.queryOne<RaceTotalsRow>(
    `SELECT r.week_start, r.target, r.starts_at, r.ends_at, r.paused_at, r.include_health,
            COALESCE(SUM(c.amount), 0)::text AS earned
     FROM races r
     LEFT JOIN race_contributions c ON c.user_id = r.user_id AND c.week_start = r.week_start
     WHERE r.user_id = $1 AND r.week_start = $2
     GROUP BY r.user_id, r.week_start`,
    [userId, week],
  );
  return {
    status: computeRaceStatus(row, now.getTime()),
    target: row ? Number(row.target) : 0,
    earned: row ? Number(row.earned) : 0,
  };
}

async function availableActions(tx: QueryClient, userId: string, todayIso: string, state: string) {
  const wd = weekdayIndex(todayIso);
  const remainingDays: string[] = [];
  for (let n = 0; n < 7 - wd; n++) remainingDays.push(addDaysIso(todayIso, n));

  const habitStats = await tx.queryOne<{ total: string; checked: string }>(
    `SELECT
       (SELECT COUNT(*)::text FROM habits WHERE user_id = $1 AND kind = 'build') AS total,
       (SELECT COUNT(*)::text FROM habit_check_ins WHERE user_id = $1 AND date = $2) AS checked`,
    [userId, todayIso],
  );
  let proposed = Number(habitStats?.total ?? 0) * remainingDays.length - Number(habitStats?.checked ?? 0);
  let nextAction: { id: number; title: string; race_points: number; occurrence_key: string } | null = null;

  const tasks = (
    await tx.query<TaskRecordLike & { race_points: number }>(
      `SELECT id, title, parent_id, completed, repeat_interval, last_completed_at, planned_day,
              schedule_days, weekly_quota, schedule_paused, race_points
       FROM tasks
       WHERE user_id = $1 AND parent_id IS NULL AND race_points > 0 AND schedule_paused = FALSE
       ORDER BY is_priority DESC, planned_day IS NULL, planned_day, id`,
      [userId],
    )
  ).rows;

  const occRows = (
    await tx.query<TaskOccurrenceLike & { task_id: number }>(
      `SELECT task_id, occurrence_key, planned_day, status, completed_at, moved
       FROM task_occurrences WHERE user_id = $1`,
      [userId],
    )
  ).rows;
  const occByTask = new Map<number, TaskOccurrenceLike[]>();
  for (const row of occRows) {
    const tid = Number(row.task_id);
    const list = occByTask.get(tid) ?? [];
    list.push(row);
    occByTask.set(tid, list);
  }

  // Compute latest amount per occurrence in JS using single ordered query
  const latestContribByOcc = new Map<string, number>();
  const allTaskContribs = (
    await tx.query<{ occurrence: string; amount: number }>(
      `SELECT occurrence, amount FROM race_contributions
       WHERE user_id = $1 AND occurrence LIKE 'task:%' ORDER BY id DESC`,
      [userId],
    )
  ).rows;
  for (const c of allTaskContribs) {
    if (!latestContribByOcc.has(c.occurrence)) {
      latestContribByOcc.set(c.occurrence, Number(c.amount));
    }
  }

  const weekStart = mondayOfIso(todayIso);
  const weekDays = Array.from({ length: 7 }, (_, i) => addDaysIso(weekStart, i));

  for (const task of tasks) {
    const tid = Number(task.id);
    if (weekDays.some((d) => isCustomWorkoutTitleForDay(task.title, d))) continue;
    if (task.completed && !task.repeat_interval) continue;

    const taskOccs = occByTask.get(tid) ?? [];
    const pendingTask: TaskRecordLike = { ...task, id: tid, completed: false };
    const keys = new Set<string>();

    for (const dayIso of remainingDays) {
      if (task.completed && dayIso === todayIso) continue;
      const occ = computeOccurrence(pendingTask, taskOccs, dayIso);
      if (occ.status !== 'open' || keys.has(occ.key) || (occ.day && occ.day > dayIso)) continue;
      const priorAmount = latestContribByOcc.get(`task:${tid}:${occ.key}`);
      if (priorAmount && priorAmount > 0) continue;
      keys.add(occ.key);
      if (state === 'active' && dayIso === todayIso && nextAction === null) {
        nextAction = {
          id: tid,
          title: task.title,
          race_points: Number(task.race_points),
          occurrence_key: occ.key,
        };
      }
      if (!task.repeat_interval || state === 'active') break;
    }

    let count = keys.size;
    if (count > 0 && task.repeat_interval === 'quota' && task.weekly_quota) {
      const weekEnd = addDaysIso(weekStart, 7);
      const done = new Set(
        taskOccs
          .filter((o) => o.status === 'completed' && o.completed_at && o.completed_at >= weekStart && o.completed_at < weekEnd)
          .map((o) => o.completed_at!.slice(0, 10)),
      ).size;
      count = Math.min(count, Math.max(0, Number(task.weekly_quota) - done));
    }
    proposed += count * Number(task.race_points);
    if (state === 'active' && nextAction) break;
  }

  return { proposed, nextAction };
}

export async function getRaceSummary(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  requestedWeek?: string,
) {
  const todayIso = localDateIso(now, timezone);
  const currentWeek = mondayOfIso(todayIso);
  const week = requestedWeek || currentWeek;
  const lastDay = addDaysIso(week, 6);

  const row = await tx.queryOne<RaceTotalsRow>(
    `SELECT r.week_start, r.target, r.starts_at, r.ends_at, r.paused_at, r.include_health,
            COALESCE(SUM(c.amount), 0)::text AS earned
     FROM races r
     LEFT JOIN race_contributions c ON c.user_id = r.user_id AND c.week_start = r.week_start
     WHERE r.user_id = $1 AND r.week_start = $2
     GROUP BY r.user_id, r.week_start`,
    [userId, week],
  );

  const state = computeRaceStatus(row, now.getTime());
  const target = row ? Number(row.target) : 0;
  const earned = row ? Number(row.earned) : 0;
  const pace = row ? computeRacePace(target, row.starts_at, row.ends_at, row.paused_at, now.getTime()) : 0;

  const contributions = (
    await tx.query<{
      id: number;
      kind: string;
      title: string;
      goal: string;
      day: string;
      occurred_at: string;
      amount: number;
    }>(
      `SELECT id, kind, title, goal, day, occurred_at, amount
       FROM race_contributions WHERE user_id = $1 AND week_start = $2 ORDER BY id DESC`,
      [userId, week],
    )
  ).rows.map((e) => ({ ...e, id: Number(e.id), amount: Number(e.amount) }));

  const historyRows = (
    await tx.query<RaceTotalsRow>(
      `SELECT r.week_start, r.target, r.starts_at, r.ends_at, r.paused_at, r.include_health,
              COALESCE(SUM(c.amount), 0)::text AS earned
       FROM races r
       LEFT JOIN race_contributions c ON c.user_id = r.user_id AND c.week_start = r.week_start
       WHERE r.user_id = $1 AND r.week_start <= $2
       GROUP BY r.user_id, r.week_start
       ORDER BY r.week_start DESC`,
      [userId, currentWeek],
    )
  ).rows;

  const history = historyRows.map((item) => ({
    week_start: item.week_start,
    status: computeRaceStatus(item, now.getTime()),
    target: Number(item.target),
    earned: Number(item.earned),
  }));

  let proposed = 0;
  let nextAction: { id: number; title: string; race_points: number; occurrence_key: string } | null = null;
  if (week === currentWeek && (state === 'unstarted' || state === 'active')) {
    const avail = await availableActions(tx, userId, todayIso, state);
    proposed = avail.proposed;
    nextAction = avail.nextAction;
  }

  const remaining = Math.max(1, diffDaysIso(todayIso, lastDay) + 1);
  return {
    week_start: week,
    week_end: lastDay,
    status: state,
    target,
    earned,
    pace,
    gap: Math.round((earned - pace) * 100) / 100,
    starts_at: row ? row.starts_at : null,
    ends_at: row ? row.ends_at : null,
    include_health: Boolean(row && row.include_health),
    suggested_target: Math.min(1000, proposed || 2 * remaining),
    planned_distance: state === 'unstarted' ? proposed : null,
    example_week_available: state === 'unstarted' ? await exampleWeekAvailable(tx, userId) : false,
    next_action: nextAction,
    contributions,
    history,
  };
}

export async function startRaceTx(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  target: number,
  includeHealth: boolean,
) {
  const todayIso = localDateIso(now, timezone);
  const week = mondayOfIso(todayIso);
  const existing = await tx.queryOne<{ target: number; include_health: boolean; paused_at: string | null }>(
    `SELECT target, include_health, paused_at FROM races WHERE user_id = $1 AND week_start = $2`,
    [userId, week],
  );
  if (
    existing &&
    (Number(existing.target) !== target || Boolean(existing.include_health) !== includeHealth || existing.paused_at)
  ) {
    throw new DomainError("This week's race is already set. Choose a new target next week.", 409, 'RACE_EXISTS');
  }
  if (!existing) {
    await tx.query(
      `INSERT INTO races (user_id, week_start, target, starts_at, ends_at, include_health)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      [userId, week, target, localIsoTimestamp(now, timezone), endOfWeekInstantIso(week, timezone), includeHealth],
    );
  }
  return getRaceSummary(tx, userId, timezone, now, week);
}

export async function pauseRaceTx(tx: QueryClient, userId: string, timezone: string, now: Date) {
  const week = mondayOfIso(localDateIso(now, timezone));
  const res = await tx.query(
    `UPDATE races SET paused_at = COALESCE(paused_at, $3) WHERE user_id = $1 AND week_start = $2`,
    [userId, week, localIsoTimestamp(now, timezone)],
  );
  if (res.rowCount === 0) {
    throw new DomainError('Start a race before pausing it.', 409, 'NO_ACTIVE_RACE');
  }
  return getRaceSummary(tx, userId, timezone, now, week);
}
