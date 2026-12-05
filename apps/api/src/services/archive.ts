import { addDaysIso, buildArchiveProgress, localDateIso } from '@goofy/core';
import type { QueryClient } from '@goofy/db';
import { getRaceSummary } from './progression.js';

export async function getArchiveProgress(tx: QueryClient, userId: string, todayIso: string) {
  const rows = (
    await tx.query<{ day: string; count: string }>(
      `WITH completions(stamp) AS (
         SELECT completed_at FROM task_occurrences
         WHERE user_id = $1 AND status IN ('completed', 'extra') AND completed_at IS NOT NULL
         UNION ALL
         SELECT t.last_completed_at FROM tasks t
         WHERE t.user_id = $1 AND t.parent_id IS NULL AND t.completed = TRUE AND t.last_completed_at IS NOT NULL
           AND NOT EXISTS (
             SELECT 1 FROM task_occurrences o
             WHERE o.user_id = $1 AND o.task_id = t.id
               AND o.status IN ('completed', 'extra')
               AND substr(o.completed_at, 1, 10) = substr(t.last_completed_at, 1, 10)
           )
       )
       SELECT substr(stamp, 1, 10) AS day, COUNT(*)::text AS count
       FROM completions
       WHERE substr(stamp, 1, 10) <= $2
       GROUP BY substr(stamp, 1, 10)`,
      [userId, todayIso],
    )
  ).rows;

  const daily = new Map<string, number>();
  for (const r of rows) {
    if (r.day) daily.set(r.day, Number(r.count));
  }
  return buildArchiveProgress(todayIso, daily);
}

export async function getWeeklyReview(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  weekStartIso: string,
  noteUpdate?: string,
) {
  const todayIso = localDateIso(now, timezone);
  const weekEndIso = addDaysIso(weekStartIso, 6);
  const throughIso = weekEndIso < todayIso ? weekEndIso : todayIso;

  if (noteUpdate !== undefined) {
    await tx.query(
      `INSERT INTO weekly_reviews (user_id, week_start, note)
       VALUES ($1, $2, $3)
       ON CONFLICT (user_id, week_start) DO UPDATE SET note = EXCLUDED.note`,
      [userId, weekStartIso, noteUpdate.trim()],
    );
  }

  const stats = await tx.queryOne<{
    training_sessions: string;
    habit_check_ins: string;
    water_days: string;
    completed_tasks: string;
    note: string | null;
  }>(
    `SELECT
       (SELECT COUNT(*)::text FROM training_completions WHERE user_id = $1 AND day BETWEEN $2 AND $3 AND kind = 'session' AND status = 'completed') AS training_sessions,
       (SELECT COUNT(*)::text FROM habit_check_ins WHERE user_id = $1 AND date BETWEEN $2 AND $3) AS habit_check_ins,
       (SELECT COUNT(*)::text FROM water_logs WHERE user_id = $1 AND date BETWEEN $2 AND $3 AND (count > 0 OR partial_ml > 0)) AS water_days,
       (SELECT COUNT(*)::text FROM task_occurrences WHERE user_id = $1 AND status IN ('completed', 'extra') AND completed_at >= $2 AND completed_at < $4) AS completed_tasks,
       (SELECT note FROM weekly_reviews WHERE user_id = $1 AND week_start = $2) AS note`,
    [userId, weekStartIso, throughIso, addDaysIso(throughIso, 1)],
  );

  const currentMonday = addDaysIso(todayIso, -((new Date(`${todayIso}T00:00:00Z`).getUTCDay() + 6) % 7));
  return {
    training_sessions: Number(stats?.training_sessions ?? 0),
    habit_check_ins: Number(stats?.habit_check_ins ?? 0),
    water_days: Number(stats?.water_days ?? 0),
    completed_tasks: Number(stats?.completed_tasks ?? 0),
    race: await getRaceSummary(tx, userId, timezone, now, weekStartIso),
    note: stats?.note || '',
    week_start: weekStartIso,
    week_end: weekEndIso,
    previous_week: addDaysIso(weekStartIso, -7),
    next_week: weekStartIso < currentMonday ? addDaysIso(weekStartIso, 7) : null,
  };
}
