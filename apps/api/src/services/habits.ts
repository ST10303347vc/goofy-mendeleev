import { addDaysIso, cleanDayPoints, DomainError, HEALTH_GOALS, healthGoal, type HealthGoalKey } from '@goofy/core';
import type { QueryClient } from '@goofy/db';
import { recordRaceContribution } from './progression.js';

export interface HabitRow {
  id: number;
  title: string;
  kind: 'build' | 'quit';
  streak: number;
  last_completed_at: string | null;
}

function formatHabitPayload(row: HabitRow, checkInsDesc: string[], todayIso: string) {
  const id = Number(row.id);
  if (row.kind === 'build') {
    let idx = 0;
    const latest = checkInsDesc[idx];
    const checked = latest === todayIso;
    let expected = checked ? todayIso : addDaysIso(todayIso, -1);
    let streak = 0;
    while (idx < checkInsDesc.length && checkInsDesc[idx] === expected) {
      streak += 1;
      expected = addDaysIso(expected, -1);
      idx += 1;
    }
    return {
      id,
      title: row.title,
      kind: row.kind,
      streak,
      last_completed_at: row.last_completed_at,
      checked_today: checked,
    };
  }
  const boundary = row.last_completed_at ? row.last_completed_at.slice(0, 10) : null;
  const lapsedToday = Boolean(boundary && boundary > todayIso);
  return {
    id,
    title: row.title,
    kind: row.kind,
    streak: Number(row.streak || 0),
    last_completed_at: row.last_completed_at,
    lapsed_today: lapsedToday,
    health_goal: healthGoal(row.title || ''),
    next_clean_day_points: cleanDayPoints(Math.max(0, Number(row.streak || 0)) + 1).toString(),
  };
}

export async function listHabits(tx: QueryClient, userId: string, todayIso: string) {
  const habits = (
    await tx.query<HabitRow>(`SELECT id, title, kind, streak, last_completed_at FROM habits WHERE user_id = $1 ORDER BY id`, [
      userId,
    ])
  ).rows;
  const checkIns = (
    await tx.query<{ habit_id: number; date: string }>(
      `SELECT habit_id, date FROM habit_check_ins WHERE user_id = $1 AND date <= $2 ORDER BY date DESC`,
      [userId, todayIso],
    )
  ).rows;

  const byHabit = new Map<number, string[]>();
  for (const row of checkIns) {
    const hid = Number(row.habit_id);
    const list = byHabit.get(hid) ?? [];
    list.push(row.date);
    byHabit.set(hid, list);
  }

  return habits.map((h) => formatHabitPayload(h, byHabit.get(Number(h.id)) ?? [], todayIso));
}

export async function createHabit(
  tx: QueryClient,
  userId: string,
  title: string,
  kind: 'build' | 'quit',
  todayIso: string,
) {
  const inserted = await tx.queryOne<HabitRow>(
    `INSERT INTO habits (user_id, title, streak, last_completed_at, kind)
     VALUES ($1, $2, 0, $3, $4) RETURNING id, title, kind, streak, last_completed_at`,
    [userId, title.trim(), kind === 'quit' ? todayIso : null, kind],
  );
  return formatHabitPayload(inserted!, [], todayIso);
}

export async function checkInHabit(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  habitId: number,
  checked: boolean,
  todayIso: string,
) {
  const row = await tx.queryOne<HabitRow>(
    `SELECT id, title, kind, streak, last_completed_at FROM habits WHERE user_id = $1 AND id = $2`,
    [userId, habitId],
  );
  if (!row || row.kind !== 'build') {
    throw new DomainError('Build habit not found.', 404, 'HABIT_NOT_FOUND');
  }

  const res = checked
    ? await tx.query(
        `INSERT INTO habit_check_ins (user_id, habit_id, date) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
        [userId, habitId, todayIso],
      )
    : await tx.query(`DELETE FROM habit_check_ins WHERE user_id = $1 AND habit_id = $2 AND date = $3`, [
        userId,
        habitId,
        todayIso,
      ]);

  if (res.rowCount > 0) {
    await recordRaceContribution(tx, userId, timezone, now, {
      kind: 'habit',
      occurrence: `habit:${habitId}:${todayIso}`,
      title: row.title,
      completed: checked,
      value: 1,
      dayIso: todayIso,
    });
  }

  const dates = (
    await tx.query<{ date: string }>(
      `SELECT date FROM habit_check_ins WHERE user_id = $1 AND habit_id = $2 AND date <= $3 ORDER BY date DESC`,
      [userId, habitId, todayIso],
    )
  ).rows.map((r) => r.date);

  return formatHabitPayload(row, dates, todayIso);
}

export async function fumbleHabit(tx: QueryClient, userId: string, habitId: number, todayIso: string) {
  const row = await tx.queryOne<HabitRow>(
    `SELECT id, title, kind, streak, last_completed_at FROM habits WHERE user_id = $1 AND id = $2`,
    [userId, habitId],
  );
  if (!row || row.kind !== 'quit') {
    throw new DomainError('Quit habit not found', 404, 'HABIT_NOT_FOUND');
  }
  const resumeStr = addDaysIso(todayIso, 1);
  const updated = await tx.queryOne<HabitRow>(
    `UPDATE habits SET streak = 0, last_completed_at = $3 WHERE user_id = $1 AND id = $2
     RETURNING id, title, kind, streak, last_completed_at`,
    [userId, habitId, resumeStr],
  );
  return formatHabitPayload(updated!, [], todayIso);
}

export async function startHealthGoal(tx: QueryClient, userId: string, goal: HealthGoalKey, todayIso: string) {
  const existing = (
    await tx.query<HabitRow>(
      `SELECT id, title, kind, streak, last_completed_at FROM habits WHERE user_id = $1 AND kind = 'quit' ORDER BY id`,
      [userId],
    )
  ).rows;
  for (const row of existing) {
    if (healthGoal(row.title || '') === goal) {
      return formatHabitPayload(row, [], todayIso);
    }
  }
  const inserted = await tx.queryOne<HabitRow>(
    `INSERT INTO habits (user_id, title, streak, last_completed_at, kind)
     VALUES ($1, $2, 0, $3, 'quit') RETURNING id, title, kind, streak, last_completed_at`,
    [userId, HEALTH_GOALS[goal], todayIso],
  );
  return formatHabitPayload(inserted!, [], todayIso);
}
