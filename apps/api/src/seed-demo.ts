import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import {
  addDaysIso,
  EXERCISES,
  localDateIso,
  localIsoTimestamp,
  mondayOfIso,
  MOVES,
} from '@goofy/core';
import { createDatabase, runMigrations, type Database, type QueryClient } from '@goofy/db';
import { defaultLocalDataDir, loadConfig, localStateDir } from './config.js';
import { ensureLocalUser } from './middleware/auth.js';
import { writeLockedProgressFile } from './services/balances.js';
import { exportUserSnapshot } from './services/workspace.js';

export interface SeedDemoOptions {
  todayIso?: string;
  reset?: boolean;
  stateDir?: string | null;
}

export interface SeedDemoSummary {
  todayIso: string;
  yearlyWorkouts: number;
  weeklyWorkouts: number;
  taskPoints: number;
  sessionsSeeded: number;
  bodyweightLogs: number;
  waterLogs: number;
  habitsCount: number;
  tasksCount: number;
  backupPath?: string;
}

function yearProgressFraction(dayIso: string): number {
  const year = Number(dayIso.slice(0, 4));
  const month = Number(dayIso.slice(5, 7));
  const day = Number(dayIso.slice(8, 10));
  const start = Date.UTC(year, 0, 1);
  const current = Date.UTC(year, month - 1, day);
  const nextYear = Date.UTC(year + 1, 0, 1);
  const elapsedDays = Math.floor((current - start) / 86400000) + 1;
  const totalDays = Math.round((nextYear - start) / 86400000);
  return Math.max(0.05, Math.min(1, elapsedDays / totalDays));
}

function makeSets(exerciseId: string, repsList: number[], loadKg?: number, rpe = 8) {
  return repsList.map((reps) => ({
    exercise_id: exerciseId,
    set_class: 'working',
    reps,
    ...(loadKg !== undefined ? { load_kg: loadKg } : {}),
    rpe,
  }));
}

function unionMuscles(exerciseIds: string[]): string[] {
  const out = new Set<string>();
  for (const id of exerciseIds) {
    const muscles = MOVES[id]?.muscles || EXERCISES[id]?.muscle_groups || [];
    for (const m of muscles) out.add(m);
  }
  return [...out];
}

function writeJsonAtomic(filePath: string, payload: unknown): void {
  const temp = `${filePath}.tmp.${process.pid}`;
  writeFileSync(temp, JSON.stringify(payload, null, 2), { encoding: 'utf8', mode: 0o600 });
  renameSync(temp, filePath);
}

function assertLocalServerStopped(stateDir: string | null | undefined): void {
  if (!stateDir) return;
  const runtimePath = join(stateDir, '.runtime.json');
  if (!existsSync(runtimePath)) return;
  try {
    const parsed = JSON.parse(readFileSync(runtimePath, 'utf8')) as { pid?: unknown };
    const pid = Number(parsed.pid);
    if (Number.isInteger(pid) && pid > 0) {
      try {
        process.kill(pid, 0);
        throw new Error(
          `Goofy Mendeleev server appears to be running (PID ${pid}). Close the app before seeding to preserve PGlite's single-writer lock.`,
        );
      } catch (err) {
        if (err instanceof Error && err.message.includes('appears to be running')) {
          throw err;
        }
      }
    }
  } catch (err) {
    if (err instanceof Error && err.message.includes('appears to be running')) {
      throw err;
    }
  }
}

async function userHasExistingData(tx: QueryClient, userId: string): Promise<boolean> {
  const res = await tx.queryOne<{ has_data: boolean }>(
    `SELECT (
       EXISTS(SELECT 1 FROM tasks WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM habits WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM training_completions WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM bodyweight_logs WHERE user_id = $1)
       OR EXISTS(SELECT 1 FROM water_logs WHERE user_id = $1 AND (count > 0 OR partial_ml > 0))
       OR EXISTS(SELECT 1 FROM races WHERE user_id = $1)
     ) AS has_data`,
    [userId],
  );
  return Boolean(res?.has_data);
}

async function clearUserDemoTables(tx: QueryClient, userId: string): Promise<void> {
  const statements = [
    `DELETE FROM race_contributions WHERE user_id = $1`,
    `DELETE FROM races WHERE user_id = $1`,
    `DELETE FROM task_occurrences WHERE user_id = $1`,
    `DELETE FROM task_step_drafts WHERE user_id = $1`,
    `DELETE FROM tasks WHERE user_id = $1`,
    `DELETE FROM habit_check_ins WHERE user_id = $1`,
    `DELETE FROM habits WHERE user_id = $1`,
    `DELETE FROM guided_lift_drafts WHERE user_id = $1`,
    `DELETE FROM training_completions WHERE user_id = $1`,
    `DELETE FROM bodyweight_logs WHERE user_id = $1`,
    `DELETE FROM recovery_checkins WHERE user_id = $1`,
    `DELETE FROM friday_freshness WHERE user_id = $1`,
    `DELETE FROM water_logs WHERE user_id = $1`,
    `DELETE FROM shopping_items WHERE user_id = $1`,
    `DELETE FROM todo_workouts WHERE user_id = $1`,
    `DELETE FROM daily_reflections WHERE user_id = $1`,
    `DELETE FROM weekly_reviews WHERE user_id = $1`,
    `DELETE FROM point_ledger WHERE user_id = $1`,
  ];
  for (const sql of statements) {
    await tx.query(sql, [userId]);
  }
}

interface SeedSessionSpec {
  offset: number;
  slot: string;
  title: string;
  kind: 'session' | 'movement';
  status?: 'completed' | 'skipped';
  category: string;
  exerciseId?: string | null;
  minutes?: number | null;
  reps?: number | null;
  sets?: Array<{ exercise_id: string; set_class: string; reps: number; load_kg?: number; rpe?: number }>;
  muscles?: string[];
  extraTracking?: Record<string, unknown>;
}

function buildTrainingSchedule(): SeedSessionSpec[] {
  return [
    // Today (offset 0): completed morning push-up movement (~5–6h ago -> Chest/Shoulders/Triceps/Core Red).
    {
      offset: 0,
      slot: 'movement',
      title: 'Push-ups',
      kind: 'movement',
      category: 'movement',
      exerciseId: 'push-up',
      minutes: 10,
      reps: 36,
      sets: makeSets('push-up', [18, 18], undefined, 7),
    },
    // -2 (~48h ago): Lower body Push/Hinge -> Quads/Glutes/Hamstrings Orange (Recovering).
    {
      offset: -2,
      slot: 'strength-b',
      title: 'Lower body · Split squat & Hinge',
      kind: 'session',
      category: 'strength',
      minutes: 44,
      sets: [
        ...makeSets('supported-split-squat', [10, 10, 10], undefined, 8),
        ...makeSets('db-hip-thrust', [12, 12, 12], 32, 8),
        ...makeSets('band-hamstring-curl', [12, 12, 12], undefined, 8),
      ],
    },
    // -3: Skipped leg extra (shows skipped state cleanly in Trends).
    {
      offset: -3,
      slot: 'legs-extra',
      title: 'Muscle gain · Short leg session',
      kind: 'session',
      status: 'skipped',
      category: 'strength',
      muscles: ['quads', 'hamstrings', 'calves'],
    },
    // -4 (~96h ago): Upper Pull -> Back/Biceps/Forearms Green (Good to go).
    {
      offset: -4,
      slot: 'strength-a',
      title: 'Upper pull · Row & Curls',
      kind: 'session',
      category: 'strength',
      minutes: 45,
      sets: [
        ...makeSets('chest-supported-db-row', [12, 10, 10], 20, 8),
        ...makeSets('biceps-curl', [12, 12, 11], 12, 8),
      ],
    },
    // -5: Push conditioning + Easy run (Calves/Quads/Shoulders/Triceps/Core Green).
    {
      offset: -5,
      slot: 'movement',
      title: 'Push-ups',
      kind: 'movement',
      category: 'movement',
      exerciseId: 'push-up',
      minutes: 12,
      reps: 45,
      sets: makeSets('push-up', [15, 15, 15], undefined, 7),
    },
    {
      offset: -6,
      slot: 'athlete-run',
      title: 'Easy aerobic run',
      kind: 'session',
      category: 'conditioning',
      exerciseId: 'easy-run',
      minutes: 28,
      muscles: ['quads', 'glutes', 'hamstrings'],
      extraTracking: { distance_km: 5.1 },
    },
    // -8: Boxing & Calves (Green).
    {
      offset: -8,
      slot: 'boxing',
      title: 'Boxing · Full fitness',
      kind: 'session',
      category: 'boxing',
      exerciseId: 'boxing',
      minutes: 52,
      muscles: EXERCISES['boxing']!.muscle_groups,
    },
    {
      offset: -8,
      slot: 'legs-extra',
      title: 'Supported standing calf raise',
      kind: 'session',
      category: 'strength',
      minutes: 18,
      sets: makeSets('standing-calf-raise', [16, 16, 16], 16, 8),
    },
    // -10: Hinge, Chest & Shoulders
    {
      offset: -10,
      slot: 'strength-a',
      title: 'Muscle gain A · Hinge & Upper',
      kind: 'session',
      category: 'strength',
      minutes: 46,
      sets: [
        ...makeSets('db-rdl', [10, 10, 10], 22, 8),
        ...makeSets('incline-db-press', [10, 10, 10], 20, 8),
        ...makeSets('db-lateral-raise', [15, 15, 14], 8, 8),
      ],
    },
    // -11: Back, Biceps & Forearms (forearms 11d ago -> 'Needs focus' variety)
    {
      offset: -11,
      slot: 'strength-b',
      title: 'Pull & Arms focus',
      kind: 'session',
      category: 'strength',
      minutes: 38,
      sets: [
        ...makeSets('pull-up', [5, 5, 4], undefined, 8),
        ...makeSets('biceps-curl', [12, 12, 12], 12, 8),
        ...makeSets('triceps-extension', [12, 12, 12], 14, 8),
      ],
    },
    // -12: Boxing technique + Run
    {
      offset: -12,
      slot: 'boxing',
      title: 'Boxing · Technique',
      kind: 'session',
      category: 'boxing',
      exerciseId: 'boxing',
      minutes: 45,
      muscles: EXERCISES['boxing']!.muscle_groups,
    },
    // -14: Strength A
    {
      offset: -14,
      slot: 'strength-a',
      title: 'Muscle gain A · Squat & Hinge',
      kind: 'session',
      category: 'strength',
      minutes: 45,
      sets: [
        ...makeSets('goblet-squat', [12, 12, 10], 22, 8),
        ...makeSets('db-bench-press', [10, 10, 10], 22, 8),
        ...makeSets('db-rdl', [10, 10, 10], 20, 8),
        ...makeSets('ab-wheel', [8, 8], undefined, 7),
      ],
    },
    // -16: Calves & Shoulders
    {
      offset: -16,
      slot: 'strength-b',
      title: 'Shoulders & Calves',
      kind: 'session',
      category: 'strength',
      minutes: 34,
      sets: [
        ...makeSets('db-lateral-raise', [16, 15, 15], 8, 8),
        ...makeSets('standing-calf-raise', [16, 16, 15], 16, 8),
        ...makeSets('push-up', [16, 16], undefined, 7),
      ],
    },
    // -18: Boxing sparring
    {
      offset: -18,
      slot: 'boxing',
      title: 'Boxing · Sparring',
      kind: 'session',
      category: 'boxing',
      exerciseId: 'boxing',
      minutes: 50,
      muscles: EXERCISES['boxing']!.muscle_groups,
    },
    // -20: Full Body Lift
    {
      offset: -20,
      slot: 'strength-a',
      title: 'Muscle gain · Split Squat & Row',
      kind: 'session',
      category: 'strength',
      minutes: 46,
      sets: [
        ...makeSets('db-split-squat', [10, 10, 10], 14, 8),
        ...makeSets('one-arm-db-row', [12, 12, 12], 20, 8),
        ...makeSets('incline-db-press', [10, 10, 10], 20, 8),
      ],
    },
    // -22: Easy run & Core
    {
      offset: -22,
      slot: 'athlete-run',
      title: 'Easy aerobic run',
      kind: 'session',
      category: 'conditioning',
      exerciseId: 'easy-run',
      minutes: 31,
      muscles: ['quads', 'glutes', 'hamstrings'],
      extraTracking: { distance_km: 5.6 },
    },
    {
      offset: -22,
      slot: 'movement',
      title: 'Push-ups',
      kind: 'movement',
      category: 'movement',
      exerciseId: 'push-up',
      minutes: 10,
      reps: 32,
      sets: makeSets('push-up', [16, 16], undefined, 7),
    },
    // -24: Calves + Posterior Chain
    {
      offset: -24,
      slot: 'strength-b',
      title: 'Hinge & Calves',
      kind: 'session',
      category: 'strength',
      minutes: 40,
      sets: [
        ...makeSets('db-rdl', [10, 10, 10], 20, 8),
        ...makeSets('standing-calf-raise', [16, 16, 14], 14, 8),
        ...makeSets('db-hip-thrust', [12, 12, 12], 30, 8),
      ],
    },
    // -26: Boxing full fitness
    {
      offset: -26,
      slot: 'boxing',
      title: 'Boxing · Full fitness',
      kind: 'session',
      category: 'boxing',
      exerciseId: 'boxing',
      minutes: 55,
      muscles: EXERCISES['boxing']!.muscle_groups,
    },
  ];
}

export async function seedDemoData(db: Database, opts: SeedDemoOptions = {}): Promise<SeedDemoSummary> {
  const localUser = await ensureLocalUser(db);
  const now = new Date();
  const todayIso = opts.todayIso || localDateIso(now, localUser.timezone);
  const yearFrac = yearProgressFraction(todayIso);
  const weekStart = mondayOfIso(todayIso);

  const yearlyWorkouts = Math.max(12, Math.min(189, Math.round(189 * yearFrac * 0.96)));
  const taskPoints = Math.max(60, Math.min(1000, Math.round(1000 * yearFrac * 0.89)));

  let backupPath: string | undefined;

  const result = await db.transaction(async (tx) => {
    const hasExisting = await userHasExistingData(tx, localUser.id);
    if (hasExisting && !opts.reset) {
      throw new Error('Database already contains user data. Re-run with --reset to back up and replace with demo data.');
    }

    if (hasExisting && opts.reset) {
      if (opts.stateDir) {
        const snapshot = await exportUserSnapshot(tx, localUser.id);
        const backupDir = join(opts.stateDir, 'backups');
        mkdirSync(backupDir, { recursive: true });
        const stamp = new Date().toISOString().replace(/[:.]/g, '-');
        backupPath = join(backupDir, `pre-seed-${stamp}.json`);
        writeJsonAtomic(backupPath, snapshot);
      }
      await clearUserDemoTables(tx, localUser.id);
    }

    await tx.query(
      `INSERT INTO user_settings (user_id, key, value) VALUES ($1, 'example_training_plan', '1')
       ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
      [localUser.id],
    );
    await tx.query(
      `INSERT INTO user_settings (user_id, key, value) VALUES ($1, 'example_week_state', 'dismissed')
       ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
      [localUser.id],
    );

    const demoWeights = {
      'leg-press': { weight_kg: 110, feel: 'solid', step_kg: 5, updated_at: addDaysIso(todayIso, -2) },
      'dumbbell-split-squat': { weight_kg: 16, feel: 'solid', step_kg: 2, updated_at: addDaysIso(todayIso, -2) },
      'seated-leg-curl': { weight_kg: 45, feel: 'easy', step_kg: 2.5, updated_at: addDaysIso(todayIso, -2) },
      'incline-dumbbell-press': { weight_kg: 22, feel: 'solid', step_kg: 2, updated_at: addDaysIso(todayIso, -4) },
      'lat-pulldown': { weight_kg: 55, feel: 'solid', step_kg: 2.5, updated_at: addDaysIso(todayIso, -4) },
      'cable-triceps-pressdown': { weight_kg: 25, feel: 'easy', step_kg: 2.5, updated_at: addDaysIso(todayIso, -4) },
      'standing-calf-raise': { weight_kg: 30, feel: 'solid', step_kg: 2.5, updated_at: addDaysIso(todayIso, -8) },
      plank: { weight_kg: null, feel: 'solid', updated_at: addDaysIso(todayIso, -5) },
      'goblet-squat': { weight_kg: 24, feel: 'solid', step_kg: 2, updated_at: addDaysIso(todayIso, -14) },
      'dumbbell-romanian-deadlift': { weight_kg: 22, feel: 'solid', step_kg: 2, updated_at: addDaysIso(todayIso, -10) },
      'dumbbell-bench-press': { weight_kg: 24, feel: 'solid', step_kg: 2, updated_at: addDaysIso(todayIso, -14) },
      'chest-supported-dumbbell-row': { weight_kg: 20, feel: 'easy', step_kg: 2, updated_at: addDaysIso(todayIso, -4) },
      'dumbbell-lateral-raise': { weight_kg: 8, feel: 'solid', step_kg: 1, updated_at: addDaysIso(todayIso, -10) },
      'dumbbell-biceps-curl': { weight_kg: 12, feel: 'solid', step_kg: 1, updated_at: addDaysIso(todayIso, -4) },
      'leg-extension': { weight_kg: 50, feel: 'solid', step_kg: 2.5, updated_at: addDaysIso(todayIso, -10) },
    };
    await tx.query(
      `INSERT INTO user_settings (user_id, key, value) VALUES ($1, 'exercise_weights', $2)
       ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
      [localUser.id, JSON.stringify(demoWeights)],
    );

    const schedule = buildTrainingSchedule();
    let weeklyWorkouts = 0;

    for (const item of schedule) {
      const dayIso = addDaysIso(todayIso, item.offset);
      const status = item.status ?? 'completed';
      const muscles = item.muscles ?? unionMuscles((item.sets || []).map((s) => s.exercise_id));
      const plannedDetails: Record<string, unknown> = {
        category: item.category,
        muscle_groups: muscles,
        source: 'plan',
      };
      if (item.exerciseId) plannedDetails['exercise_id'] = item.exerciseId;
      if (item.minutes != null) plannedDetails['minutes'] = item.minutes;
      if (item.reps != null) plannedDetails['reps'] = item.reps;
      if (item.sets?.length || item.extraTracking) {
        plannedDetails['tracking'] = {
          ...(item.sets?.length ? { sets: item.sets } : {}),
          ...(item.extraTracking || {}),
        };
      }

      const completedAt = item.offset === 0 ? `${dayIso}T08:30:00Z` : `${dayIso}T15:00:00Z`;
      await tx.query(
        `INSERT INTO training_completions (user_id, day, slot, title, kind, completed_at, plan_version, planned_details, status)
         VALUES ($1, $2, $3, $4, $5, $6, 5, $7::jsonb, $8)`,
        [localUser.id, dayIso, item.slot, item.title, item.kind, completedAt, JSON.stringify(plannedDetails), status],
      );

      if (status === 'completed' && dayIso >= weekStart && dayIso <= todayIso && item.kind === 'session') {
        weeklyWorkouts += 1;
      }
    }
    weeklyWorkouts = Math.max(weeklyWorkouts, 3);

    // Daily essentials reminders: salt water + creatine over the last 21 days.
    // On Today: morning-water is completed; creatine stays open to try checking off.
    for (let offset = -20; offset <= 0; offset += 1) {
      const dayIso = addDaysIso(todayIso, offset);
      const saltDone = offset === 0 || offset % 5 !== 0;
      if (saltDone) {
        await tx.query(
          `INSERT INTO training_completions (user_id, day, slot, title, kind, completed_at, plan_version, planned_details, status)
           VALUES ($1, $2, 'morning-water', 'Morning: Water with salt', 'reminder', $3, 5, '{}'::jsonb, 'completed')`,
          [localUser.id, dayIso, `${dayIso}T07:20:00Z`],
        );
      }
      if (offset < 0 && offset % 6 !== 0) {
        await tx.query(
          `INSERT INTO training_completions (user_id, day, slot, title, kind, completed_at, plan_version, planned_details, status)
           VALUES ($1, $2, 'creatine', 'Creatine', 'reminder', $3, 5, '{"creatine_grams": 5}'::jsonb, 'completed')`,
          [localUser.id, dayIso, `${dayIso}T08:15:00Z`],
        );
      }
    }

    // Water logs over 21 days; Today = 1,350 mL (one +150 mL tap completes the 1.5 L bottle)
    let waterLogs = 0;
    for (let offset = -20; offset <= 0; offset += 1) {
      const dayIso = addDaysIso(todayIso, offset);
      const count = offset === 0 ? 0 : offset % 3 === 0 ? 2 : 1;
      const partialMl = offset === 0 ? 1350 : offset % 2 === 0 ? 450 : 300;
      await tx.query(
        `INSERT INTO water_logs (user_id, date, count, partial_ml) VALUES ($1, $2, $3, $4)`,
        [localUser.id, dayIso, count, partialMl],
      );
      waterLogs += 1;
    }

    // Bodyweight logs: 19 weigh-ins across ~2.5 months so 1W, 1M, 3M, All & Custom ranges show real curves
    const weightEntries: Array<{ offset: number; kg: number }> = [
      { offset: -72, kg: 66.1 },
      { offset: -60, kg: 65.8 },
      { offset: -48, kg: 65.5 },
      { offset: -35, kg: 65.2 },
      { offset: -23, kg: 65.1 },
      { offset: -22, kg: 65.0 },
      { offset: -21, kg: 64.9 },
      { offset: -18, kg: 64.8 },
      { offset: -17, kg: 64.9 },
      { offset: -16, kg: 64.7 },
      { offset: -12, kg: 64.6 },
      { offset: -11, kg: 64.7 },
      { offset: -10, kg: 64.5 },
      { offset: -6, kg: 64.5 },
      { offset: -5, kg: 64.4 },
      { offset: -4, kg: 64.6 },
      { offset: -2, kg: 64.4 },
      { offset: -1, kg: 64.3 },
      { offset: 0, kg: 64.2 },
    ];
    for (const w of weightEntries) {
      const dayIso = addDaysIso(todayIso, w.offset);
      await tx.query(
        `INSERT INTO bodyweight_logs (user_id, day, kg, condition, measured_time) VALUES ($1, $2, $3, 'morning', '07:15')`,
        [localUser.id, dayIso, w.kg],
      );
    }

    // Habits: Alcohol-free (34d), Cannabis-free (61d), plus two build habits with recent check-ins
    await tx.query(
      `INSERT INTO habits (user_id, title, kind, streak, last_completed_at) VALUES ($1, 'Alcohol-free', 'quit', 34, $2)`,
      [localUser.id, todayIso],
    );
    await tx.query(
      `INSERT INTO habits (user_id, title, kind, streak, last_completed_at) VALUES ($1, 'Cannabis-free', 'quit', 61, $2)`,
      [localUser.id, todayIso],
    );
    const readHabit = await tx.queryOne<{ id: number }>(
      `INSERT INTO habits (user_id, title, kind, streak, last_completed_at)
       VALUES ($1, 'Read 20 pages', 'build', 6, $2) RETURNING id`,
      [localUser.id, todayIso],
    );
    const mobHabit = await tx.queryOne<{ id: number }>(
      `INSERT INTO habits (user_id, title, kind, streak, last_completed_at)
       VALUES ($1, 'Evening mobility', 'build', 4, $2) RETURNING id`,
      [localUser.id, addDaysIso(todayIso, -1)],
    );
    for (let offset = -5; offset <= 0; offset += 1) {
      await tx.query(
        `INSERT INTO habit_check_ins (user_id, habit_id, date) VALUES ($1, $2, $3)`,
        [localUser.id, readHabit!.id, addDaysIso(todayIso, offset)],
      );
    }
    for (let offset = -4; offset <= -1; offset += 1) {
      await tx.query(
        `INSERT INTO habit_check_ins (user_id, habit_id, date) VALUES ($1, $2, $3)`,
        [localUser.id, mobHabit!.id, addDaysIso(todayIso, offset)],
      );
    }

    // Tasks: realistic open, priority, subtasks & completed work
    const projectTask = await tx.queryOne<{ id: number }>(
      `INSERT INTO tasks (user_id, title, description, completed, is_priority, goal, planned_day, completion_points, race_points)
       VALUES ($1, 'Ship Q4 personal training review', 'Review December lifting progressions & winter conditioning blocks.', FALSE, TRUE, 'Health & Focus', $2, 12, 4)
       RETURNING id`,
      [localUser.id, todayIso],
    );
    const subtasks = [
      { title: 'Audit 28-day muscle coverage balance', completed: true },
      { title: 'Plan next week upper/lower progression', completed: false },
      { title: 'Restock creatine & electrolytes', completed: false },
    ];
    for (const st of subtasks) {
      await tx.query(
        `INSERT INTO tasks (user_id, title, parent_id, completed, completion_points) VALUES ($1, $2, $3, $4, 3)`,
        [localUser.id, st.title, projectTask!.id, st.completed],
      );
    }
    await tx.query(
      `INSERT INTO tasks (user_id, title, description, completed, is_priority, goal, planned_day, repeat_interval, completion_points, race_points)
       VALUES ($1, '20-minute deep work cleanup', 'Inbox zero and desk reset.', FALSE, TRUE, 'Focus', $2, 'daily', 5, 2)`,
      [localUser.id, todayIso],
    );
    await tx.query(
      `INSERT INTO tasks (user_id, title, description, completed, is_priority, goal, planned_day, completion_points, race_points)
       VALUES ($1, 'Prep high-protein dinner & hydration', NULL, FALSE, FALSE, 'Health', $2, 5, 2)`,
      [localUser.id, todayIso],
    );
    const completedTitles = [
      { title: 'Morning deep focus block (90m)', offset: 0, goal: 'Deep Work' },
      { title: 'Submit weekly checkpoint notes', offset: -1, goal: 'Craft' },
      { title: 'Long aerobic session gear prep', offset: -2, goal: 'Health' },
      { title: 'Zero-distraction evening wind-down', offset: -3, goal: 'Focus' },
    ];
    for (const ct of completedTitles) {
      const d = addDaysIso(todayIso, ct.offset);
      await tx.query(
        `INSERT INTO tasks (user_id, title, completed, last_completed_at, goal, planned_day, completion_points)
         VALUES ($1, $2, TRUE, $3, $4, $5, 10)`,
        [localUser.id, ct.title, `${d}T16:00:00Z`, ct.goal, d],
      );
    }

    // Active weekly race with contributions
    const sundayIso = addDaysIso(weekStart, 6);
    await tx.query(
      `INSERT INTO races (user_id, week_start, target, starts_at, ends_at, paused_at, include_health)
       VALUES ($1, $2, 35, $3, $4, NULL, TRUE)`,
      [localUser.id, weekStart, `${weekStart}T00:00:00Z`, `${sundayIso}T23:59:59Z`],
    );
    const raceItems = [
      { occ: `training:${todayIso}`, kind: 'training', title: 'Morning movement & Push-ups', goal: 'Health', day: todayIso, amount: 8 },
      { occ: `training:${addDaysIso(todayIso, -1)}`, kind: 'training', title: 'Muscle gain · Push & Quads', goal: 'Health', day: addDaysIso(todayIso, -1), amount: 8 },
      { occ: `task:demo:1`, kind: 'task', title: 'Morning deep focus block (90m)', goal: 'Deep Work', day: todayIso, amount: 6 },
      { occ: `water:${todayIso}`, kind: 'water', title: 'Hydration streak', goal: 'Health', day: todayIso, amount: 4 },
    ];
    for (const rc of raceItems) {
      await tx.query(
        `INSERT INTO race_contributions (user_id, week_start, occurrence, kind, title, goal, day, occurred_at, amount)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
        [localUser.id, weekStart, rc.occ, rc.kind, rc.title, rc.goal, rc.day, localIsoTimestamp(now, localUser.timezone), rc.amount],
      );
    }

    await tx.query(
      `INSERT INTO shopping_items (user_id, name, level, points_required, progress, completed)
       VALUES ($1, 'New running socks', 1, 25, 20, FALSE),
              ($1, 'Gym chalk & wrist wraps', 2, 50, 35, FALSE)`,
      [localUser.id],
    );

    // Balances aligned to current year progress
    await tx.query(
      `UPDATE user_balances
       SET task_points = $2::numeric,
           weekly_workouts = $3,
           yearly_workouts = $4,
           daily_refresh_date = $5,
           daily_workout_date = $5,
           updated_at = NOW()
       WHERE user_id = $1`,
      [localUser.id, String(taskPoints), weeklyWorkouts, yearlyWorkouts, todayIso],
    );

    return {
      todayIso,
      yearlyWorkouts,
      weeklyWorkouts,
      taskPoints,
      sessionsSeeded: schedule.length,
      bodyweightLogs: weightEntries.length,
      waterLogs,
      habitsCount: 4,
      tasksCount: 4 + subtasks.length + completedTitles.length,
      ...(backupPath ? { backupPath } : {}),
    };
  });

  if (opts.stateDir) {
    await writeLockedProgressFile(db, localUser.id, opts.stateDir);
  }
  return result;
}

function parseCliArgs(argv: string[]) {
  let dataDir = process.env['GOOFY_DATA_DIR'] || defaultLocalDataDir();
  let todayIso: string | undefined;
  let reset = false;

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--reset') reset = true;
    else if (arg === '--data-dir' && argv[i + 1]) dataDir = argv[++i]!;
    else if (arg === '--date' && argv[i + 1]) todayIso = argv[++i]!;
  }
  return { dataDir, todayIso, reset };
}

async function runCli() {
  const args = parseCliArgs(process.argv.slice(2));
  const config = loadConfig({ mode: 'local', dataDir: args.dataDir });
  const stateDir = localStateDir(config);

  assertLocalServerStopped(stateDir);

  const db = await createDatabase({
    dataDir: config.dataDir,
  });
  try {
    await runMigrations(db);
    const summary = await seedDemoData(db, {
      todayIso: args.todayIso,
      reset: args.reset,
      stateDir,
    });
    console.log(JSON.stringify(summary, null, 2));
  } finally {
    await db.close();
  }
}

const entryHref = process.argv[1] ? pathToFileURL(resolve(process.argv[1])).href : '';
if (entryHref === import.meta.url) {
  runCli().catch((err) => {
    console.error(err instanceof Error ? err.message : String(err));
    process.exit(1);
  });
}
