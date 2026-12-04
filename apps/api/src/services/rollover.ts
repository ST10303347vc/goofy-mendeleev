import {
  addDaysIso,
  diffDaysIso,
  isCustomWorkoutTitleForDay,
  isSameIsoWeek,
  localDateIso,
  newlyEarnedPoints,
} from '@goofy/core';
import type { Database, QueryClient } from '@goofy/db';
import { adjustTaskPoints, ensureBalanceRow } from './balances.js';

export async function resetTaskTreeTx(tx: QueryClient, userId: string, taskId: number): Promise<void> {
  await tx.query(
    `WITH RECURSIVE tree(id) AS (
       SELECT $2::bigint
       UNION
       SELECT t.id FROM tasks t JOIN tree ON t.parent_id = tree.id WHERE t.user_id = $1
     )
     UPDATE tasks
     SET completed = FALSE, progress = 0, last_completed_at = NULL, completion_points = NULL, updated_at = NOW()
     WHERE user_id = $1 AND id IN (SELECT id FROM tree)`,
    [userId, taskId],
  );
}

async function resetDailyWorkoutsTx(tx: QueryClient, userId: string, todayIso: string): Promise<void> {
  const bal = await ensureBalanceRow(tx, userId);
  const lastDay = bal.daily_workout_date;
  if (lastDay === todayIso) return;

  let weeklyWorkouts = Number(bal.weekly_workouts);
  let yearlyWorkouts = Number(bal.yearly_workouts);

  if (lastDay && lastDay < todayIso) {
    if (lastDay.slice(0, 4) !== todayIso.slice(0, 4)) yearlyWorkouts = 0;
    if (!isSameIsoWeek(lastDay, todayIso)) weeklyWorkouts = 0;

    const span = Math.min(diffDaysIso(lastDay, todayIso), 7);
    const parentTasks = (
      await tx.query<{ id: number; title: string }>(
        `SELECT id, title FROM tasks WHERE user_id = $1 AND parent_id IS NULL`,
        [userId],
      )
    ).rows;

    for (let offset = 0; offset < span; offset++) {
      const priorIso = addDaysIso(lastDay, offset);
      for (const workout of parentTasks) {
        if (!isCustomWorkoutTitleForDay(workout.title, priorIso)) continue;
        const skipped = await tx.queryOne<{ exists: number }>(
          `SELECT 1 AS exists FROM training_completions
           WHERE user_id = $1 AND day = $2 AND slot = $3 AND status = 'skipped'`,
          [userId, priorIso, `custom-${workout.id}`],
        );
        if (!skipped) {
          await tx.query(
            `INSERT INTO todo_workouts (user_id, exercise_name, date_added, completed)
             SELECT $1, title, $2, FALSE FROM tasks
             WHERE user_id = $1 AND parent_id = $3 AND completed = FALSE`,
            [userId, priorIso, workout.id],
          );
        }
        await resetTaskTreeTx(tx, userId, Number(workout.id));
      }
    }
  }

  await tx.query(
    `UPDATE user_balances
     SET weekly_workouts = $2, yearly_workouts = $3, daily_workout_date = $4, updated_at = NOW()
     WHERE user_id = $1`,
    [userId, weeklyWorkouts, yearlyWorkouts, todayIso],
  );
}

async function resetRepeatingTasksTx(tx: QueryClient, userId: string, todayIso: string): Promise<void> {
  const tasks = (
    await tx.query<{ id: number; parent_id: number | null; repeat_interval: string; last_completed_at: string }>(
      `SELECT id, parent_id, repeat_interval, last_completed_at
       FROM tasks
       WHERE user_id = $1 AND completed = TRUE AND repeat_interval IS NOT NULL AND last_completed_at IS NOT NULL`,
      [userId],
    )
  ).rows;

  const affectedParents = new Set<number>();
  for (const task of tasks) {
    const lastIso = task.last_completed_at.slice(0, 10);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(lastIso)) continue;

    let shouldReset = false;
    if (task.repeat_interval === 'daily' || task.repeat_interval === 'weekdays' || task.repeat_interval === 'quota') {
      if (lastIso < todayIso) shouldReset = true;
    } else if (task.repeat_interval === 'weekly') {
      if (lastIso < todayIso && !isSameIsoWeek(lastIso, todayIso)) shouldReset = true;
    }

    if (shouldReset) {
      await resetTaskTreeTx(tx, userId, Number(task.id));
      if (task.parent_id !== null) affectedParents.add(Number(task.parent_id));
    }
  }

  for (const parentId of affectedParents) {
    const counts = await tx.queryOne<{ done: string; total: string }>(
      `SELECT COUNT(CASE WHEN completed THEN 1 END)::text AS done, COUNT(*)::text AS total
       FROM tasks WHERE user_id = $1 AND parent_id = $2`,
      [userId, parentId],
    );
    const total = Number(counts?.total ?? 0);
    const done = Number(counts?.done ?? 0);
    if (total > 0) {
      const completed = done === total;
      const progress = completed ? 100 : Math.min(99, Math.round((100 * done) / total));
      await tx.query(
        `UPDATE tasks SET completed = $3, progress = $4, updated_at = NOW() WHERE user_id = $1 AND id = $2`,
        [userId, parentId, completed, progress],
      );
    }
  }
}

async function autoCompleteQuitHabitsTx(tx: QueryClient, userId: string, todayIso: string): Promise<void> {
  const habits = (
    await tx.query<{ id: number; streak: number; last_completed_at: string | null }>(
      `SELECT id, streak, last_completed_at FROM habits WHERE user_id = $1 AND kind = 'quit'`,
      [userId],
    )
  ).rows;

  let pointsToAdd = 0n;
  for (const habit of habits) {
    const lastIso = habit.last_completed_at ? habit.last_completed_at.slice(0, 10) : null;
    if (lastIso && /^\d{4}-\d{2}-\d{2}$/.test(lastIso) && lastIso < todayIso) {
      const daysDiff = diffDaysIso(lastIso, todayIso);
      const prevStreak = Number(habit.streak || 0);
      const newStreak = prevStreak + daysDiff;
      pointsToAdd += newlyEarnedPoints(prevStreak, newStreak);
      await tx.query(`UPDATE habits SET streak = $3, last_completed_at = $4 WHERE user_id = $1 AND id = $2`, [
        userId,
        Number(habit.id),
        newStreak,
        todayIso,
      ]);
    }
  }

  if (pointsToAdd > 0n) {
    await adjustTaskPoints(tx, userId, pointsToAdd, 'quit_streak', todayIso, `quit_rollover:${todayIso}`);
  }
}

export async function refreshDailyStateTx(tx: QueryClient, userId: string, todayIso: string): Promise<void> {
  const bal = await tx.queryOne<{ daily_refresh_date: string | null }>(
    `SELECT daily_refresh_date FROM user_balances WHERE user_id = $1 FOR UPDATE`,
    [userId],
  );
  if (bal && bal.daily_refresh_date === todayIso) return;
  if (!bal) {
    await ensureBalanceRow(tx, userId);
  }
  await resetDailyWorkoutsTx(tx, userId, todayIso);
  await resetRepeatingTasksTx(tx, userId, todayIso);
  await autoCompleteQuitHabitsTx(tx, userId, todayIso);
  await tx.query(
    `UPDATE user_balances SET daily_refresh_date = $2, updated_at = NOW() WHERE user_id = $1`,
    [userId, todayIso],
  );
}

/**
 * Fast-path read check avoids write-on-GET lock contention unless a day rollover actually occurred.
 */
export async function ensureDailyRollover(
  db: Database,
  userId: string,
  timezone: string,
  now = new Date(),
): Promise<string> {
  const todayIso = localDateIso(now, timezone);
  const row = await db.queryOne<{ daily_refresh_date: string | null }>(
    `SELECT daily_refresh_date FROM user_balances WHERE user_id = $1`,
    [userId],
  );
  if (row && row.daily_refresh_date === todayIso) {
    return todayIso;
  }
  await db.transaction(async (tx) => {
    await refreshDailyStateTx(tx, userId, todayIso);
  });
  return todayIso;
}
