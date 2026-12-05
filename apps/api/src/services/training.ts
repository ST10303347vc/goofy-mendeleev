import {
  addDaysIso,
  BRIEF_VOICES,
  buildBriefSnapshot,
  buildBriefText,
  buildEightWeekPlan,
  buildFourWeekPlan,
  categoryFor,
  CREATINE_BLOCK,
  DAILY_REMINDERS,
  DomainError,
  EIGHT_WEEK_KEYS,
  EIGHT_WEEK_LENGTH,
  EIGHT_WEEK_START,
  EXAMPLE_SESSIONS,
  EXERCISES,
  isCustomWorkoutTitleForDay,
  isValidIsoDate,
  localDateIso,
  localIsoTimestamp,
  mondayOfIso,
  MORNING_BLOCK,
  MOVEMENT_DAYS_PER_LEVEL,
  MOVEMENT_PROGRESSION_VERSION,
  MOVEMENT_TARGETS,
  namedExerciseDetails,
  PLAN_VERSION,
  planDayBlocks,
  totalWaterMl,
  validateCheckinDetails,
  validateNumber,
  validateWorkoutDetails,
  weekdayIndex,
  type PastExerciseSession,
  type TrainingBlock,
} from '@goofy/core';
import type { QueryClient } from '@goofy/db';
import { adjustTaskPoints, ensureBalanceRow, readStats } from './balances.js';
import { readWater } from './hydration.js';
import { listHabits } from './habits.js';
import { recordTrainingInRace } from './progression.js';

function parseJsonCol<T>(v: unknown, fallback: T): T {
  if (v === null || v === undefined) return fallback;
  if (typeof v === 'string') {
    try {
      return JSON.parse(v) as T;
    } catch {
      return fallback;
    }
  }
  return v as T;
}

export async function healthContextForUser(
  tx: QueryClient,
  userId: string,
  userTimezone: string,
  now: Date,
): Promise<{ tz: string; todayIso: string }> {
  const athleteSetting = await tx.queryOne<{ key: string }>(
    `SELECT key FROM user_settings
     WHERE user_id = $1 AND key IN ('athlete_plan_start', 'athlete_eight_week_start')
     LIMIT 1`,
    [userId],
  );
  const tz = athleteSetting ? 'Africa/Johannesburg' : userTimezone;
  return { tz, todayIso: localDateIso(now, tz) };
}

export async function adjustWorkoutCountsTx(
  tx: QueryClient,
  userId: string,
  delta: number,
  dayIso?: string,
  todayIso?: string,
) {
  const bal = await ensureBalanceRow(tx, userId);
  let weekly = Number(bal.weekly_workouts);
  let yearly = Number(bal.yearly_workouts);

  const sameWeek = !dayIso || !todayIso || mondayOfIso(dayIso) === mondayOfIso(todayIso);
  const sameYear = !dayIso || !todayIso || dayIso.slice(0, 4) === todayIso.slice(0, 4);

  if (sameWeek) weekly = Math.max(0, weekly + delta);
  if (sameYear) yearly = Math.max(0, yearly + delta);

  await tx.query(
    `UPDATE user_balances SET weekly_workouts = $2, yearly_workouts = $3, updated_at = NOW() WHERE user_id = $1`,
    [userId, weekly, yearly],
  );
  return { weekly_workouts: weekly, yearly_workouts: yearly };
}

function historyEntry(row: {
  day: string;
  slot: string;
  title: string;
  kind: string;
  status: string;
  completed_at: string;
  planned_details: unknown;
}) {
  const details = parseJsonCol<Record<string, any>>(row.planned_details, {});
  const slot = row.slot;
  let muscles = details['muscle_groups'] || [];
  if (slot === 'boxing' && (!Array.isArray(muscles) || muscles.length === 0)) {
    muscles = EXERCISES['boxing']!.muscle_groups;
  }
  const entry: Record<string, any> = {
    day: row.day,
    slot,
    title: details['exercise_title'] || row.title,
    category: details['category'] || categoryFor(slot),
    status: row.status,
    completed_at: row.completed_at,
    muscle_groups: muscles,
    minutes: details['minutes'] ?? null,
    reps: details['reps'] ?? null,
    exercise_id: details['exercise_id'] ?? null,
    source: details['source'] === 'legacy' ? 'plan' : details['source'] || 'plan',
  };
  for (const k of ['tracking', 'creatine_grams', 'prescription'] as const) {
    if (k in details) entry[k] = details[k];
  }
  return entry;
}

async function pastWork(tx: QueryClient, userId: string, dayIso: string) {
  const start7 = addDaysIso(dayIso, -7);
  const latestSessions = (
    await tx.query<{ day: string; slot: string; planned_details: unknown }>(
      `SELECT day, slot, planned_details FROM training_completions
       WHERE user_id = $1 AND day BETWEEN $2 AND $3 AND status = 'completed'
         AND slot IN ('boxing', 'athlete-lift-a', 'athlete-lift-b')
       ORDER BY day DESC, completed_at DESC, slot`,
      [userId, start7, dayIso],
    )
  ).rows;

  const boxing = latestSessions.find((r) => r.slot === 'boxing');
  let freshness: number | null = boxing
    ? (parseJsonCol<Record<string, any>>(boxing.planned_details, {})['tracking']?.leg_freshness ?? null)
    : null;
  let nextLift = Boolean(boxing && latestSessions[0]?.slot === 'boxing');

  const wd = weekdayIndex(dayIso);
  const offsetToFri = (wd - 4 + 7) % 7;
  const fridayIso = addDaysIso(dayIso, -offsetToFri);
  if (!boxing || boxing.day <= fridayIso) {
    const fridayRow = await tx.queryOne<{ score: number }>(
      `SELECT score FROM friday_freshness WHERE user_id = $1 AND day = $2`,
      [userId, fridayIso],
    );
    if (fridayRow) {
      freshness = Number(fridayRow.score);
      nextLift = !latestSessions.some((r) => r.slot.startsWith('athlete-lift-') && r.day >= fridayIso);
    }
  }

  const historySince = addDaysIso(dayIso, -365);
  const allCompleted = (
    await tx.query<{ day: string; planned_details: unknown }>(
      `SELECT day, planned_details FROM training_completions
       WHERE user_id = $1 AND day >= $3 AND day < $2 AND status = 'completed' AND kind IN ('session', 'movement')
       ORDER BY day DESC, completed_at DESC, slot
       LIMIT 500`,
      [userId, dayIso, historySince],
    )
  ).rows;

  const byExercise = new Map<string, PastExerciseSession[]>();
  for (const row of allCompleted) {
    const details = parseJsonCol<Record<string, any>>(row.planned_details, {});
    const tracking = details['tracking'];
    if (!tracking || !Array.isArray(tracking.sets)) continue;
    const groups = new Map<string, any[]>();
    for (const item of tracking.sets) {
      if (item?.set_class === 'working' && typeof item.exercise_id === 'string') {
        const list = groups.get(item.exercise_id) ?? [];
        list.push(item);
        groups.set(item.exercise_id, list);
      }
    }
    for (const [key, sets] of groups.entries()) {
      const sessions = byExercise.get(key) ?? [];
      if (sessions.length < 2 && (sessions.length === 0 || sessions[sessions.length - 1]!.day !== row.day)) {
        sessions.push({
          day: row.day,
          sets,
          symptoms: Boolean(tracking.symptom_note) || sets.some((s) => Boolean(s.symptom_note)),
        });
        byExercise.set(key, sessions);
      }
    }
  }

  return { byExercise, freshness, nextLift };
}

async function resolveAthletePlan(tx: QueryClient, userId: string, dayIso: string) {
  const rows = (
    await tx.query<{ key: string; value: string }>(
      `SELECT key, value FROM user_settings
       WHERE user_id = $1 AND key IN ('athlete_plan_start', 'athlete_plan_week', $2, $3)`,
      [userId, EIGHT_WEEK_KEYS[0], EIGHT_WEEK_KEYS[1]],
    )
  ).rows;
  const settings = new Map(rows.map((r) => [r.key, r.value]));

  const creatineStart = async (startIso?: string) => {
    const r = await tx.query<{ day: string; planned_details: unknown }>(
      `SELECT day, planned_details FROM training_completions
       WHERE user_id = $1 AND slot = 'creatine' AND status = 'completed' AND day BETWEEN $2 AND $3
       ORDER BY day ASC`,
      [userId, startIso || '0001-01-01', dayIso],
    );
    for (const row of r.rows) {
      const grams = parseJsonCol<Record<string, any>>(row.planned_details, {})['creatine_grams'];
      if (typeof grams === 'number' && grams > 0) return row.day;
    }
    return null;
  };

  if (settings.get(EIGHT_WEEK_KEYS[0]) === EIGHT_WEEK_START) {
    if (dayIso >= EIGHT_WEEK_START || !settings.has('athlete_plan_start')) {
      const { byExercise, freshness, nextLift } = await pastWork(tx, userId, dayIso);
      const selected = Number(settings.get(EIGHT_WEEK_KEYS[1]) || '1');
      const restart = await creatineStart(EIGHT_WEEK_START);
      return buildEightWeekPlan(dayIso, selected, byExercise, freshness, nextLift, restart);
    }
  }

  const startStr = settings.get('athlete_plan_start');
  if (!startStr || !isValidIsoDate(startStr) || weekdayIndex(startStr) !== 0) {
    return null;
  }
  const selected = Number(settings.get('athlete_plan_week') || '1') || 1;
  const { byExercise, freshness, nextLift } = await pastWork(tx, userId, dayIso);
  const restart = await creatineStart();
  return buildFourWeekPlan(dayIso, startStr, selected, byExercise, freshness, nextLift, restart);
}

async function exampleBlocksFor(tx: QueryClient, userId: string, dayIso: string): Promise<TrainingBlock[]> {
  const row = await tx.queryOne<{ value: string }>(
    `SELECT value FROM user_settings WHERE user_id = $1 AND key = 'example_training_plan'`,
    [userId],
  );
  // In SaaS / cloud or fresh local workspaces, example plan only shows when opted in ('1'), matching desktop_data.py
  if (!row || row.value === '0') return [];

  const session = EXAMPLE_SESSIONS[weekdayIndex(dayIso)]!;
  if (session.slot === 'recovery') {
    return [MORNING_BLOCK, session, CREATINE_BLOCK];
  }
  const countRow = await tx.queryOne<{ count: string }>(
    `SELECT COUNT(*)::text AS count FROM training_completions
     WHERE user_id = $1 AND slot = 'movement' AND plan_version >= $2 AND day < $3 AND status = 'completed'`,
    [userId, MOVEMENT_PROGRESSION_VERSION, dayIso],
  );
  const completedDays = Number(countRow?.count ?? 0);
  const levelIndex = Math.min(Math.floor(completedDays / MOVEMENT_DAYS_PER_LEVEL), MOVEMENT_TARGETS.length - 1);
  const level = levelIndex + 1;
  const boxingDay = session.slot === 'boxing';
  const target = boxingDay
    ? 'Choose one for your warm-up: 1 minute of easy rope, 5 easy bodyweight squats, or a 15-second plank.'
    : MOVEMENT_TARGETS[levelIndex]!;
  const progress =
    level < MOVEMENT_TARGETS.length
      ? `Level ${level + 1} starts after ${level * MOVEMENT_DAYS_PER_LEVEL} days checked off on this routine.`
      : 'Keep this level as long as it feels easy.';

  const movement: TrainingBlock = {
    slot: 'movement',
    title: `Light daily movement · Level ${level}`,
    kind: 'movement',
    steps: [target, 'An easier version counts. Skip this if you’ve already trained or need more recovery.', progress],
    muscle_groups: [],
    optional: true,
    exercise_options: boxingDay ? ['jump-rope', 'squat', 'plank'] : ['squat', 'push-up', 'plank'],
  };
  return [MORNING_BLOCK, movement, session, CREATINE_BLOCK];
}

export async function blocksForDay(tx: QueryClient, userId: string, dayIso: string): Promise<TrainingBlock[]> {
  const plan = await resolveAthletePlan(tx, userId, dayIso);
  if (plan) return planDayBlocks(plan, dayIso);
  return exampleBlocksFor(tx, userId, dayIso);
}

export interface ExerciseWeightEntry {
  weight_kg: number | null;
  feel?: 'easy' | 'solid' | 'hard';
  step_kg?: number;
  updated_at?: string;
}

export async function readExerciseWeights(
  tx: QueryClient,
  userId: string,
): Promise<Record<string, ExerciseWeightEntry>> {
  const row = await tx.queryOne<{ value: string }>(
    `SELECT value FROM user_settings WHERE user_id = $1 AND key = 'exercise_weights'`,
    [userId],
  );
  let weights: Record<string, ExerciseWeightEntry> = {};
  if (row?.value) {
    try {
      const parsed = JSON.parse(row.value);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        weights = { ...parsed };
      }
    } catch {
      weights = {};
    }
  }

  const recentRows = (
    await tx.query<{ day: string; planned_details: unknown }>(
      `SELECT day, planned_details FROM training_completions
       WHERE user_id = $1 AND status = 'completed' AND kind IN ('session', 'movement')
       ORDER BY day DESC, completed_at DESC LIMIT 80`,
      [userId],
    )
  ).rows;
  for (const r of recentRows) {
    const sets = parseJsonCol<Record<string, any>>(r.planned_details, {})['tracking']?.sets;
    if (!Array.isArray(sets)) continue;
    for (const s of sets) {
      if (typeof s?.exercise_id !== 'string' || s.exercise_id in weights) continue;
      if (typeof s.load_kg === 'number' && Number.isFinite(s.load_kg)) {
        weights[s.exercise_id] = { weight_kg: s.load_kg, updated_at: r.day };
      }
    }
  }
  return weights;
}

export async function upsertExerciseWeightTx(
  tx: QueryClient,
  userId: string,
  exerciseKey: string,
  update: ExerciseWeightEntry,
): Promise<Record<string, ExerciseWeightEntry>> {
  const row = await tx.queryOne<{ value: string }>(
    `SELECT value FROM user_settings WHERE user_id = $1 AND key = 'exercise_weights' FOR UPDATE`,
    [userId],
  );
  let current: Record<string, ExerciseWeightEntry> = {};
  if (row?.value) {
    try {
      const parsed = JSON.parse(row.value);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        current = parsed;
      }
    } catch {
      current = {};
    }
  }
  const existing = current[exerciseKey];
  current[exerciseKey] = {
    ...(existing || {}),
    ...update,
    updated_at: update.updated_at || new Date().toISOString(),
  };
  await tx.query(
    `INSERT INTO user_settings (user_id, key, value)
     VALUES ($1, 'exercise_weights', $2)
     ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
    [userId, JSON.stringify(current)],
  );
  return current;
}

export async function readBodyweight(tx: QueryClient, userId: string, startIso: string, endIso: string) {
  const rows = (
    await tx.query<{ day: string; kg: string | number; condition: string | null; measured_time: string | null }>(
      `SELECT day, kg::text, condition, measured_time FROM bodyweight_logs
       WHERE user_id = $1 AND day BETWEEN $2 AND $3 ORDER BY day`,
      [userId, startIso, endIso],
    )
  ).rows;
  return rows.map((r) => {
    const entry: Record<string, unknown> = { day: r.day, kg: Number(r.kg) };
    if (r.condition !== null) {
      entry['condition'] = r.condition;
      entry['measured_time'] = r.measured_time;
    }
    return entry;
  });
}

export async function trainingPayload(tx: QueryClient, userId: string, dayIso: string) {
  const dates = Array.from({ length: 28 }, (_, i) => addDaysIso(dayIso, -i));
  const startIso = dates[dates.length - 1]!;
  const dailyBasics: Record<string, any> = {};
  for (const d of dates) dailyBasics[d] = { water_ml: null, reminders: {} };

  const recoveryRows = (
    await tx.query<{ day: string; record: unknown }>(
      `SELECT day, record FROM recovery_checkins WHERE user_id = $1 AND day BETWEEN $2 AND $3`,
      [userId, startIso, dayIso],
    )
  ).rows;
  for (const r of recoveryRows) {
    if (dailyBasics[r.day]) dailyBasics[r.day].recovery = parseJsonCol(r.record, {});
  }

  const waterRows = (
    await tx.query<{ date: string; count: number; partial_ml: number }>(
      `SELECT date, count, partial_ml FROM water_logs WHERE user_id = $1 AND date BETWEEN $2 AND $3`,
      [userId, startIso, dayIso],
    )
  ).rows;
  for (const w of waterRows) {
    if (dailyBasics[w.date]) dailyBasics[w.date].water_ml = totalWaterMl(Number(w.count), Number(w.partial_ml));
  }

  const compRows = (
    await tx.query<{
      day: string;
      slot: string;
      title: string;
      kind: string;
      completed_at: string;
      planned_details: unknown;
      status: string;
    }>(
      `SELECT day, slot, title, kind, completed_at, planned_details, status
       FROM training_completions WHERE user_id = $1 AND day BETWEEN $2 AND $3
       ORDER BY day DESC, completed_at DESC, slot`,
      [userId, startIso, dayIso],
    )
  ).rows;

  const latest: Record<string, any> = {};
  const history: any[] = [];
  const savedPrescriptions: Record<string, any> = {};

  for (const row of compRows) {
    const entry = historyEntry(row);
    if (row.day === dayIso) {
      latest[row.slot] = entry;
      if (row.slot.startsWith('athlete-lift-') && row.status === 'completed' && entry['prescription']) {
        savedPrescriptions[row.slot] = entry['prescription'];
      }
    }
    if (row.kind === 'session' || row.kind === 'movement') {
      history.push(entry);
    } else if (
      row.kind === 'reminder' &&
      (row.slot in DAILY_REMINDERS || row.slot === 'first-spring' || row.slot === 'afterglow')
    ) {
      if (dailyBasics[row.day]) {
        dailyBasics[row.day].reminders[row.slot] = row.status;
        if (row.slot === 'creatine' && entry['creatine_grams'] !== undefined && row.status === 'completed') {
          dailyBasics[row.day].creatine_grams = entry['creatine_grams'];
        }
      }
    }
  }

  const preview = (slot: string, category: string, muscleGroups: string[]) => {
    const rec = latest[slot] || {};
    const status = rec.status || 'pending';
    return {
      status,
      completed: status === 'completed',
      category: rec.category || category,
      muscle_groups: rec.muscle_groups || muscleGroups,
    };
  };

  const plan = await resolveAthletePlan(tx, userId, dayIso);
  const tomorrowIso = addDaysIso(dayIso, 1);
  let scheduled: TrainingBlock[];
  let nextSession: any = null;

  if (plan) {
    scheduled = planDayBlocks(plan, dayIso);
    const nextPlan = await resolveAthletePlan(tx, userId, tomorrowIso);
    const nextBlocks = nextPlan ? planDayBlocks(nextPlan, tomorrowIso) : [];
    nextSession = nextBlocks.find((b) => b.kind === 'session' || b.kind === 'recovery') ?? null;
  } else {
    scheduled = await exampleBlocksFor(tx, userId, dayIso);
    nextSession = scheduled.length > 0 ? EXAMPLE_SESSIONS[weekdayIndex(tomorrowIso)]! : null;
  }

  const blocks: any[] = scheduled.map((b) => ({
    ...b,
    ...preview(b.slot, categoryFor(b.slot), b.muscle_groups),
  }));

  const fridayRows = (
    await tx.query<{ day: string; score: number }>(
      `SELECT day, score FROM friday_freshness WHERE user_id = $1 AND day BETWEEN $2 AND $3`,
      [userId, startIso, dayIso],
    )
  ).rows;
  const fridayRatings: Record<string, number> = {};
  for (const r of fridayRows) fridayRatings[r.day] = Number(r.score);

  const drafts = (
    await tx.query<{ day: string; slot: string; revision: string; block: unknown }>(
      `SELECT day, slot, revision::text, block FROM guided_lift_drafts WHERE user_id = $1 ORDER BY day DESC, slot DESC`,
      [userId],
    )
  ).rows.map((r) => ({
    ...parseJsonCol<Record<string, any>>(r.block, {}),
    slot: r.slot,
    day: r.day,
    guided_revision: Number(r.revision),
    status: 'pending',
    category: 'strength',
  }));

  const todaysDrafts = new Map(drafts.filter((d) => d.day === dayIso).map((d) => [d.slot as string, d]));
  for (const block of blocks) {
    const draft = todaysDrafts.get(block.slot);
    if (draft) Object.assign(block, draft);
    if (block.slot === 'boxing' && dayIso in fridayRatings) {
      block.tracking = { leg_freshness: fridayRatings[dayIso] };
    }
    if (block.slot in savedPrescriptions) {
      block.prescription = savedPrescriptions[block.slot];
    }
  }

  const custom: Record<string, any> = {};
  const parentTasks = (
    await tx.query<{ id: number; title: string }>(
      `SELECT id, title FROM tasks WHERE user_id = $1 AND parent_id IS NULL ORDER BY id`,
      [userId],
    )
  ).rows;
  const customParents = parentTasks.filter((t) => isCustomWorkoutTitleForDay(t.title, dayIso));
  if (customParents.length > 0) {
    const stepRows = (
      await tx.query<{ parent_id: number; title: string }>(
        `SELECT parent_id, title FROM tasks
         WHERE user_id = $1 AND parent_id = ANY($2::bigint[])
         ORDER BY id`,
        [userId, customParents.map((t) => Number(t.id))],
      )
    ).rows;
    const stepsByParent = new Map<number, string[]>();
    for (const s of stepRows) {
      const pid = Number(s.parent_id);
      const arr = stepsByParent.get(pid) ?? [];
      arr.push(s.title);
      stepsByParent.set(pid, arr);
    }
    for (const task of customParents) {
      const tid = Number(task.id);
      const slot = `custom-${tid}`;
      const details = namedExerciseDetails(task.title, stepsByParent.get(tid) ?? []);
      custom[slot] = preview(slot, details.category, details.muscle_groups);
    }
  }

  const eightWeek = Boolean(plan && plan.total_weeks === EIGHT_WEEK_LENGTH);
  const eightWeekStarted = Boolean(
    await tx.queryOne(
      `SELECT 1 FROM user_settings WHERE user_id = $1 AND key = $2 AND value = $3`,
      [userId, EIGHT_WEEK_KEYS[0], EIGHT_WEEK_START],
    ),
  );

  return {
    day: dayIso,
    today: blocks,
    custom,
    daily_basics: dailyBasics,
    friday_freshness: fridayRatings,
    guided_drafts: drafts,
    bodyweight: await readBodyweight(tx, userId, addDaysIso(dayIso, -3650), dayIso),
    exercise_weights: await readExerciseWeights(tx, userId),
    athlete_plan: plan,
    boxing_recovery: [],
    athlete_start_suggestion: EIGHT_WEEK_START,
    athlete_eight_week_started: eightWeekStarted,
    tomorrow: nextSession,
    history,
    exercises: Object.values(EXERCISES),
    eight_week: eightWeek,
  };
}

export async function saveTrainingOutcomeTx(
  tx: QueryClient,
  userId: string,
  dayIso: string,
  block: TrainingBlock,
  status: string,
  timestamp: string,
  details: Record<string, any>,
  version = PLAN_VERSION,
) {
  const snapshot: Record<string, any> = {
    steps: block.steps,
    muscle_groups: block.muscle_groups,
    ...details,
  };
  if (block.prescription) {
    snapshot['prescription'] ??= block.prescription;
  }
  await tx.query(
    `INSERT INTO training_completions (user_id, day, slot, title, kind, completed_at, plan_version, planned_details, status)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9)
     ON CONFLICT (user_id, day, slot) DO UPDATE SET
       title = EXCLUDED.title,
       kind = EXCLUDED.kind,
       completed_at = EXCLUDED.completed_at,
       plan_version = EXCLUDED.plan_version,
       planned_details = EXCLUDED.planned_details,
       status = EXCLUDED.status`,
    [userId, dayIso, block.slot, block.title, block.kind, timestamp, version, JSON.stringify(snapshot), status],
  );
}

export async function syncCustomWorkoutCompletionTx(
  tx: QueryClient,
  userId: string,
  todayIso: string,
  now: Date,
  task: { id: number; title: string },
  completed: boolean,
): Promise<void> {
  const steps = (
    await tx.query<{ title: string }>(`SELECT title FROM tasks WHERE user_id = $1 AND parent_id = $2 ORDER BY id`, [
      userId,
      Number(task.id),
    ])
  ).rows.map((s) => s.title);
  const details = namedExerciseDetails(task.title, steps);
  const slot = `custom-${task.id}`;
  const prior = await tx.queryOne<{ status: string }>(
    `SELECT status FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`,
    [userId, todayIso, slot],
  );
  const wasDone = prior?.status === 'completed';
  if (!completed) {
    await tx.query(`DELETE FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`, [
      userId,
      todayIso,
      slot,
    ]);
  } else {
    await saveTrainingOutcomeTx(
      tx,
      userId,
      todayIso,
      { slot, title: task.title, kind: 'session', steps: details.steps, muscle_groups: details.muscle_groups },
      'completed',
      now.toISOString(),
      details,
    );
  }
  const delta = (completed ? 1 : 0) - (wasDone ? 1 : 0);
  if (delta !== 0) await adjustWorkoutCountsTx(tx, userId, delta);
}

export async function changeTrainingSlotTx(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  dayIso: string,
  slot: string,
  action: string,
  data: Record<string, any>,
) {
  const statusMap: Record<string, string> = { complete: 'completed', skip: 'skipped', undo: 'pending' };
  const status = statusMap[action];
  if (!status) throw new DomainError('Unknown workout action.', 404, 'UNKNOWN_ACTION');
  if (!isValidIsoDate(dayIso)) throw new DomainError('Choose a valid training date.');

  const { tz, todayIso } = await healthContextForUser(tx, userId, timezone, now);
  const guided = 'draft_revision' in data;
  const isGuidedSlot = slot === 'athlete-lift-a' || slot === 'athlete-lift-b';
  const savedDraft = isGuidedSlot
    ? await tx.queryOne<{ revision: string; block: unknown }>(
        `SELECT revision::text, block FROM guided_lift_drafts WHERE user_id = $1 AND day = $2 AND slot = $3`,
        [userId, dayIso, slot],
      )
    : null;

  if (guided && (!isGuidedSlot || typeof data['draft_revision'] !== 'number' || !Number.isInteger(data['draft_revision']) || status !== 'completed')) {
    throw new DomainError('Choose a saved lift to finish.');
  }
  if (dayIso !== todayIso && !guided) {
    throw new DomainError('This plan has rolled over. Reopen today’s plan.', 409, 'PLAN_ROLLED_OVER');
  }

  const prior = await tx.queryOne<{
    status: string;
    completed_at: string;
    plan_version: number;
    planned_details: unknown;
  }>(`SELECT status, completed_at, plan_version, planned_details FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`, [
    userId,
    dayIso,
    slot,
  ]);
  let details = prior ? parseJsonCol<Record<string, any>>(prior.planned_details, {}) : {};

  if (guided) {
    if (prior && prior.status === 'completed' && details['guided_finish_revision'] === data['draft_revision']) {
      return { training: await trainingPayload(tx, userId, todayIso), stats: await readStats(tx, userId) };
    }
    if (!savedDraft || Number(savedDraft.revision) !== data['draft_revision']) {
      throw new DomainError('This lift changed. Reopen the saved draft before finishing.', 409, 'DRAFT_CHANGED');
    }
    details['guided_finish_revision'] = data['draft_revision'];
  }

  const block: TrainingBlock | undefined = savedDraft
    ? (parseJsonCol<TrainingBlock>(savedDraft.block, {} as TrainingBlock))
    : (await blocksForDay(tx, userId, todayIso)).find((b) => b.slot === slot) || DAILY_REMINDERS[slot];

  if (!block) {
    throw new DomainError('This item is not in today’s plan.', 404, 'SLOT_NOT_IN_PLAN');
  }

  details = validateWorkoutDetails(data, status, details, block.exercise_options || [], block.prescription || []);

  if (slot === 'boxing' && weekdayIndex(todayIso) === 4 && status === 'completed') {
    const fridayRow = await tx.queryOne<{ score: number }>(
      `SELECT score FROM friday_freshness WHERE user_id = $1 AND day = $2`,
      [userId, todayIso],
    );
    if (fridayRow) {
      const supplied = (data['tracking'] as Record<string, any>) || {};
      if ('leg_freshness' in supplied) {
        const score = validateNumber(supplied['leg_freshness'], 'leg freshness', 1, 5, true);
        if (score !== null) {
          await tx.query(
            `INSERT INTO friday_freshness (user_id, day, score) VALUES ($1, $2, $3)
             ON CONFLICT (user_id, day) DO UPDATE SET score = EXCLUDED.score`,
            [userId, todayIso, score],
          );
        }
      } else {
        details['tracking'] = { ...(details['tracking'] || {}), leg_freshness: Number(fridayRow.score) };
      }
    }
  }

  if (slot === 'creatine' && status === 'completed' && block.title.startsWith('Power') && !('creatine_grams' in data)) {
    throw new DomainError('Record the actual grams taken in Health.');
  }
  if (slot === 'creatine' && status === 'completed' && 'creatine_grams' in data) {
    const grams = validateNumber(data['creatine_grams'], 'creatine grams taken', 0.01, 100);
    if (grams === null) throw new DomainError('Enter the actual grams taken.');
    details['creatine_grams'] = grams;
  }

  if (slot.startsWith('athlete-lift-') && status === 'completed') {
    const sets = (details['tracking']?.sets || []) as Array<{ exercise_id: string; set_class: string }>;
    details['muscle_groups'] = Array.from(
      new Set(sets.filter((s) => s.set_class === 'working').flatMap((s) => EXERCISES[s.exercise_id]?.muscle_groups || [])),
    ).sort();
  }

  const wasComplete = Boolean(prior && prior.status === 'completed');
  const delta = (status === 'completed' ? 1 : 0) - (wasComplete ? 1 : 0);
  const legacyCredit = wasComplete && details['source'] === 'legacy';
  if (delta > 0) delete details['source'];

  if (status === 'pending') {
    await tx.query(`DELETE FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`, [
      userId,
      todayIso,
      slot,
    ]);
  } else if (!prior || prior.status !== status || Object.keys(data).length > 0) {
    const stamp = prior && prior.status === status ? prior.completed_at : localIsoTimestamp(now, tz);
    const version = legacyCredit ? prior!.plan_version : PLAN_VERSION;
    await saveTrainingOutcomeTx(tx, userId, dayIso, block, status, stamp, details, version);
  }

  if (savedDraft && (status === 'completed' || status === 'skipped')) {
    await tx.query(`DELETE FROM guided_lift_drafts WHERE user_id = $1 AND day = $2 AND slot = $3`, [
      userId,
      dayIso,
      slot,
    ]);
  }

  if (delta !== 0 && block.kind === 'session') {
    await adjustWorkoutCountsTx(tx, userId, delta, dayIso, todayIso);
    await recordTrainingInRace(tx, userId, tz, now, dayIso);
  }
  if (delta !== 0 && block.kind !== 'recovery' && !(delta < 0 && legacyCredit)) {
    await adjustTaskPoints(tx, userId, BigInt(delta), 'training', `${dayIso}:${slot}`);
  }

  return { training: await trainingPayload(tx, userId, todayIso), stats: await readStats(tx, userId) };
}

export async function writeManualWorkoutTx(
  tx: QueryClient,
  userId: string,
  dayIso: string,
  slot: string,
  data: Record<string, any>,
  timestamp: string,
  prior?: { status: string; completed_at: string } | null,
) {
  const exercise = EXERCISES[data['exercise_id']];
  if (!exercise) throw new DomainError('Choose an exercise from the list.');
  const details = validateWorkoutDetails(data, data['status'], { source: 'manual' }, Object.keys(EXERCISES));
  const block: TrainingBlock = {
    slot,
    title: exercise.title,
    kind: 'session',
    steps: [],
    muscle_groups: exercise.muscle_groups,
  };
  if (exercise.id === 'gym-session') {
    const sets = (details['tracking']?.sets || []) as Array<{ exercise_id: string; set_class: string }>;
    details['muscle_groups'] = Array.from(
      new Set(sets.filter((s) => s.set_class === 'working').flatMap((s) => EXERCISES[s.exercise_id]?.muscle_groups || [])),
    ).sort();
  }
  const stamp = prior && prior.status === data['status'] ? prior.completed_at : timestamp;
  await saveTrainingOutcomeTx(tx, userId, dayIso, block, data['status'], stamp, details);
}

export async function getBriefingData(tx: QueryClient, userId: string, userTimezone: string, now: Date, voice: string) {
  if (!(voice in BRIEF_VOICES)) {
    throw new DomainError('Choose a briefing voice.');
  }
  const { todayIso } = await healthContextForUser(tx, userId, userTimezone, now);
  const training = await trainingPayload(tx, userId, todayIso);
  const water = await readWater(tx, userId, todayIso);
  const habits = await listHabits(tx, userId, todayIso);
  const snapshot = buildBriefSnapshot(training, water, habits);
  const transcript = buildBriefText(snapshot, voice);

  const voices = Object.entries(BRIEF_VOICES).map(([id, label]) => ({
    id,
    label,
    reference_required: id === 'morgan' || id === 'bane',
    configured: id !== 'morgan' && id !== 'bane',
  }));

  return {
    day: snapshot.day,
    transcript,
    voice,
    voices,
    prescriptions: snapshot.prescriptions,
    logged: {
      water_ml: snapshot.water_ml,
      creatine_grams: snapshot.creatine_grams,
      bodyweight: snapshot.bodyweight,
    },
    engine_ready: false,
  };
}

export { validateCheckinDetails };
