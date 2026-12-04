import type { FastifyInstance } from 'fastify';
import {
  addDaysIso,
  BOTTLE_ML,
  checkInHabitSchema,
  createHabitSchema,
  DomainError,
  HEALTH_GOALS,
  isValidIsoDate,
  localDateIso,
  mondayOfIso,
  noteSchema,
  racePauseSchema,
  raceStartSchema,
  shoppingCreateSchema,
  TAP_ML,
  weekdayIndex,
  type HealthGoalKey,
} from '@goofy/core';
import type { Database } from '@goofy/db';
import { requireUser } from '../middleware/auth.js';
import { getArchiveProgress, getWeeklyReview } from '../services/archive.js';
import { ensureBalanceRow, readStats, toJsonPoints } from '../services/balances.js';
import { checkInHabit, createHabit, fumbleHabit, listHabits, startHealthGoal } from '../services/habits.js';
import { logWaterTx, readWater } from '../services/hydration.js';
import { getRaceSummary, getRaceTotals, pauseRaceTx, startRaceTx } from '../services/progression.js';
import { ensureDailyRollover, refreshDailyStateTx } from '../services/rollover.js';
import { completeShoppingItemTx, listShoppingItems, restoreShoppingItemTx } from '../services/shopping.js';
import {
  changeOccurrenceTx,
  changeTask,
  commitStepDraftsTx,
  deleteTaskTx,
  getPlannerList,
  insertTask,
  installExampleWeekTx,
  listTasks,
  preserveCompletionPoints,
} from '../services/tasks.js';
import { adjustWorkoutCountsTx, healthContextForUser, saveTrainingOutcomeTx, trainingPayload } from '../services/training.js';
import { namedExerciseDetails } from '@goofy/core';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function registerTrackerRoutes(app: FastifyInstance, db: Database) {
  app.get('/api/dashboard', async (request) => {
    const user = requireUser(request);
    const now = new Date();
    const todayIso = await ensureDailyRollover(db, user.id, user.timezone, now);
    return db.transaction(async (tx) => {
      const healthCtx = await healthContextForUser(tx, user.id, user.timezone, now);
      const todoWorkouts = (
        await tx.query(
          `SELECT * FROM todo_workouts WHERE user_id = $1 AND completed = FALSE
           AND lower(trim(exercise_name)) NOT IN ('drink power', 'creatine', 'morning: water with salt')
           ORDER BY id`,
          [user.id],
        )
      ).rows;
      return {
        tasks: await listTasks(tx, user.id, todayIso),
        race: await getRaceSummary(tx, user.id, user.timezone, now),
        todo_workouts: todoWorkouts,
        training: await trainingPayload(tx, user.id, healthCtx.todayIso),
        stats: await readStats(tx, user.id),
        water: await readWater(tx, user.id, healthCtx.todayIso),
        habits: await listHabits(tx, user.id, todayIso),
        shopping_items: await listShoppingItems(tx, user.id),
      };
    });
  });

  app.get('/api/stats', async (request) => {
    const user = requireUser(request);
    await ensureDailyRollover(db, user.id, user.timezone);
    return db.transaction((tx) => readStats(tx, user.id));
  });

  app.get('/api/public-progress', async (request) => {
    const user = requireUser(request);
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);
    return db.transaction(async (tx) => {
      const bal = await ensureBalanceRow(tx, user.id);
      let yearlyWorkouts = Number(bal.yearly_workouts);
      if (bal.daily_workout_date && bal.daily_workout_date.slice(0, 4) < todayIso.slice(0, 4)) {
        yearlyWorkouts = 0;
      }
      return {
        task_points: toJsonPoints(bal.task_points),
        yearly_workouts: yearlyWorkouts,
        race: await getRaceTotals(tx, user.id, user.timezone, now),
      };
    });
  });

  app.post('/api/stats/increment_workout', async (request) => {
    const user = requireUser(request);
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);
    return db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      return adjustWorkoutCountsTx(tx, user.id, 1);
    });
  });

  app.get('/api/archive/progress', async (request) => {
    const user = requireUser(request);
    const todayIso = await ensureDailyRollover(db, user.id, user.timezone);
    return db.transaction((tx) => getArchiveProgress(tx, user.id, todayIso));
  });

  // --- Tasks ---
  app.get('/api/tasks', async (request) => {
    const user = requireUser(request);
    const todayIso = await ensureDailyRollover(db, user.id, user.timezone);
    return db.transaction((tx) => listTasks(tx, user.id, todayIso));
  });

  app.post('/api/tasks', async (request) => {
    const user = requireUser(request);
    const body = request.body as Record<string, unknown> | null;
    if (!body || typeof body !== 'object' || typeof body['title'] !== 'string' || !body['title'].trim()) {
      throw new DomainError('Enter a task title.');
    }
    const cleanData: Record<string, unknown> = { ...body, title: body['title'].trim() };
    const parentId = cleanData['parent_id'];
    if (parentId !== null && parentId !== undefined && (typeof parentId !== 'number' || !Number.isInteger(parentId) || parentId <= 0)) {
      throw new DomainError('Invalid parent task.');
    }
    if (cleanData['description'] !== null && cleanData['description'] !== undefined && typeof cleanData['description'] !== 'string') {
      throw new DomainError('Enter task notes as text.');
    }
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);
    return db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      if (parentId !== null && parentId !== undefined) {
        if (!(await preserveCompletionPoints(tx, user.id, parentId as number))) {
          throw new DomainError('Parent task not found.', 404, 'PARENT_NOT_FOUND');
        }
      }
      const created = await insertTask(tx, user.id, cleanData);
      if (parentId !== null && parentId !== undefined) {
        const { updateAncestors } = await import('../services/tasks.js');
        await updateAncestors(tx, user.id, user.timezone, now, parentId as number);
      }
      return created;
    });
  });

  app.put('/api/tasks/:taskId', async (request) => {
    const user = requireUser(request);
    const taskId = Number((request.params as { taskId: string }).taskId);
    if (!Number.isInteger(taskId) || taskId <= 0) throw new DomainError('Task not found', 404);
    const data = request.body as Record<string, unknown> | null;
    if (!data || typeof data !== 'object' || Array.isArray(data)) {
      throw new DomainError('Enter task changes as an object.');
    }
    const nextData: Record<string, unknown> = { ...data };
    if ('title' in nextData) {
      if (typeof nextData['title'] !== 'string' || !nextData['title'].trim()) {
        throw new DomainError('Enter a task title.');
      }
      nextData['title'] = nextData['title'].trim();
    }
    if ('completed' in nextData) {
      const c = nextData['completed'];
      if (typeof c !== 'boolean' && c !== 0 && c !== 1) {
        throw new DomainError('Task completion must be true or false.');
      }
      nextData['completed'] = Boolean(c);
    }
    if ('include_subtasks' in nextData && (typeof nextData['include_subtasks'] !== 'boolean' || !('completed' in nextData))) {
      throw new DomainError('Choose a completion state for the task and its steps.');
    }
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);
    return db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      const updated = await changeTask(tx, user.id, user.timezone, now, taskId, nextData, async (task, completed) => {
        const steps = (
          await tx.query<{ title: string }>(`SELECT title FROM tasks WHERE user_id = $1 AND parent_id = $2 ORDER BY id`, [
            user.id,
            Number(task.id),
          ])
        ).rows.map((s) => s.title);
        const details = namedExerciseDetails(task.title, steps);
        const slot = `custom-${task.id}`;
        const prior = await tx.queryOne<{ status: string }>(
          `SELECT status FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`,
          [user.id, todayIso, slot],
        );
        const wasDone = prior?.status === 'completed';
        if (!completed) {
          await tx.query(`DELETE FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`, [
            user.id,
            todayIso,
            slot,
          ]);
        } else {
          await saveTrainingOutcomeTx(
            tx,
            user.id,
            todayIso,
            { slot, title: task.title, kind: 'session', steps: details.steps, muscle_groups: details.muscle_groups },
            'completed',
            now.toISOString(),
            details,
          );
        }
        const delta = (completed ? 1 : 0) - (wasDone ? 1 : 0);
        if (delta !== 0) await adjustWorkoutCountsTx(tx, user.id, delta);
      });
      if (!updated) throw new DomainError('Task not found', 404, 'TASK_NOT_FOUND');
      return updated;
    });
  });

  app.delete('/api/tasks/:taskId', async (request) => {
    const user = requireUser(request);
    const taskId = Number((request.params as { taskId: string }).taskId);
    if (!Number.isInteger(taskId) || taskId <= 0) throw new DomainError('Task not found', 404);
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);
    await db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      await deleteTaskTx(tx, user.id, user.timezone, now, taskId);
    });
    return { success: true };
  });

  app.post('/api/tasks/:taskId/steps', async (request) => {
    const user = requireUser(request);
    const taskId = Number((request.params as { taskId: string }).taskId);
    const body = request.body as Record<string, unknown> | null;
    if (!body || typeof body !== 'object') throw new DomainError('Review the proposed steps first.');
    const requestId = typeof body['request_id'] === 'string' && UUID_RE.test(body['request_id']) ? body['request_id'].toLowerCase() : null;
    if (!requestId) throw new DomainError('Refresh the step draft and try again.');
    const stepsRaw = body['steps'];
    if (!Array.isArray(stepsRaw) || stepsRaw.length < 1 || stepsRaw.length > 20) {
      throw new DomainError('Select between 1 and 20 steps.');
    }
    if (stepsRaw.some((s) => typeof s !== 'string' || s.trim().length < 1 || s.trim().length > 180 || s.includes('\n'))) {
      throw new DomainError('Give each selected step a single line of up to 180 characters.');
    }
    const steps = stepsRaw.map((s) => (s as string).trim());
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);
    return db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      return commitStepDraftsTx(tx, user.id, user.timezone, now, taskId, requestId, steps);
    });
  });

  // --- Planner ---
  app.get('/api/planner', async (request) => {
    const user = requireUser(request);
    const todayIso = await ensureDailyRollover(db, user.id, user.timezone);
    return db.transaction((tx) => getPlannerList(tx, user.id, todayIso));
  });

  app.post('/api/planner/example-week', async (request) => {
    const user = requireUser(request);
    const todayIso = localDateIso(new Date(), user.timezone);
    const added = await db.transaction((tx) => installExampleWeekTx(tx, user.id, todayIso));
    return { added };
  });

  app.get('/api/planner/:taskId/history', async (request) => {
    const user = requireUser(request);
    const taskId = Number((request.params as { taskId: string }).taskId);
    const rawOffset = (request.query as { offset?: string }).offset ?? '0';
    const offset = Number(rawOffset);
    if (!Number.isInteger(offset) || offset < 0) throw new DomainError('Choose a valid history page.');
    await ensureDailyRollover(db, user.id, user.timezone);
    const rows = (
      await db.query(
        `SELECT occurrence_key AS key, planned_day AS day, status, completed_at, title
         FROM task_occurrences
         WHERE user_id = $1 AND task_id = $2 AND status != 'open'
         ORDER BY COALESCE(completed_at, planned_day) DESC, occurrence_key DESC
         LIMIT 100 OFFSET $3`,
        [user.id, taskId, offset],
      )
    ).rows;
    return rows;
  });

  app.put('/api/planner/:taskId/occurrence', async (request) => {
    const user = requireUser(request);
    const taskId = Number((request.params as { taskId: string }).taskId);
    const body = request.body as Record<string, unknown> | null;
    if (!body || typeof body !== 'object') throw new DomainError('Choose an occurrence.');
    const key = body['key'];
    const action = body['action'];
    if (typeof key !== 'string' || key.length < 1 || key.length > 32 || typeof action !== 'string') {
      throw new DomainError('Choose a current occurrence.');
    }
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);
    return db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      return changeOccurrenceTx(tx, user.id, user.timezone, now, taskId, key, action, body['day'] as string | undefined);
    });
  });

  // --- Habits ---
  app.get('/api/habits', async (request) => {
    const user = requireUser(request);
    const todayIso = await ensureDailyRollover(db, user.id, user.timezone);
    return db.transaction((tx) => listHabits(tx, user.id, todayIso));
  });

  app.post('/api/habits', async (request) => {
    const user = requireUser(request);
    const parsed = createHabitSchema.safeParse(request.body);
    if (!parsed.success) throw new DomainError('Enter a habit name and choose Build or Quit.');
    const todayIso = localDateIso(new Date(), user.timezone);
    return db.transaction((tx) => createHabit(tx, user.id, parsed.data.title, parsed.data.kind, todayIso));
  });

  app.put('/api/habits/:habitId/check-in', async (request) => {
    const user = requireUser(request);
    const habitId = Number((request.params as { habitId: string }).habitId);
    const parsed = checkInHabitSchema.safeParse(request.body);
    if (!parsed.success) throw new DomainError('Check-in state must be true or false.');
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);
    return db.transaction((tx) => checkInHabit(tx, user.id, user.timezone, now, habitId, parsed.data.checked, todayIso));
  });

  const handleFumble = async (request: any) => {
    const user = requireUser(request);
    const habitId = Number((request.params as { habitId: string }).habitId);
    const todayIso = localDateIso(new Date(), user.timezone);
    return db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      return fumbleHabit(tx, user.id, habitId, todayIso);
    });
  };
  app.post('/api/habits/:habitId/fumble', handleFumble);
  app.put('/api/habits/:habitId/fumble', handleFumble);

  app.delete('/api/habits/:habitId', async (request) => {
    const user = requireUser(request);
    const habitId = Number((request.params as { habitId: string }).habitId);
    await db.query(`DELETE FROM habits WHERE user_id = $1 AND id = $2`, [user.id, habitId]);
    return { success: true };
  });

  app.put('/api/health/quit/:goal', async (request) => {
    const user = requireUser(request);
    const goal = (request.params as { goal: string }).goal;
    if (!(goal in HEALTH_GOALS)) throw new DomainError('Choose alcohol or cannabis.', 404, 'INVALID_GOAL');
    const todayIso = localDateIso(new Date(), user.timezone);
    return db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      return startHealthGoal(tx, user.id, goal as HealthGoalKey, todayIso);
    });
  });

  // --- Water ---
  app.get('/api/water/today', async (request) => {
    const user = requireUser(request);
    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, new Date());
      return readWater(tx, user.id, ctx.todayIso);
    });
  });

  app.post('/api/water/tap', async (request) => {
    const user = requireUser(request);
    const now = new Date();
    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, now);
      return logWaterTx(tx, user.id, ctx.tz, now, ctx.todayIso, TAP_ML, true);
    });
  });

  app.post('/api/water/drink', async (request) => {
    const user = requireUser(request);
    const now = new Date();
    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, now);
      return logWaterTx(tx, user.id, ctx.tz, now, ctx.todayIso, BOTTLE_ML, false);
    });
  });

  // --- Races ---
  app.get('/api/race', async (request) => {
    const user = requireUser(request);
    const now = new Date();
    const todayIso = await ensureDailyRollover(db, user.id, user.timezone, now);
    const requested = (request.query as { week?: string }).week;
    let week = mondayOfIso(todayIso);
    if (requested !== undefined) {
      if (!isValidIsoDate(requested) || weekdayIndex(requested) !== 0 || requested > todayIso) {
        throw new DomainError('Choose a Monday in the current or an earlier week.');
      }
      week = requested;
    }
    return db.transaction((tx) => getRaceSummary(tx, user.id, user.timezone, now, week));
  });

  app.post('/api/race/start', async (request) => {
    const user = requireUser(request);
    const parsed = raceStartSchema.safeParse(request.body ?? {});
    if (!parsed.success || parsed.data.target === undefined) {
      throw new DomainError('Choose a weekly target between 1 and 1,000.');
    }
    const now = new Date();
    return db.transaction((tx) =>
      startRaceTx(tx, user.id, user.timezone, now, parsed.data.target!, parsed.data.include_health ?? false),
    );
  });

  app.post('/api/race/pause', async (request) => {
    const user = requireUser(request);
    void racePauseSchema;
    const now = new Date();
    return db.transaction((tx) => pauseRaceTx(tx, user.id, user.timezone, now));
  });

  // --- Reflection & Weekly Review ---
  app.get('/api/reflection', async (request) => {
    const user = requireUser(request);
    const todayIso = localDateIso(new Date(), user.timezone);
    const row = await db.queryOne<{ note: string }>(
      `SELECT note FROM daily_reflections WHERE user_id = $1 AND date = $2`,
      [user.id, todayIso],
    );
    return { date: todayIso, note: row?.note || '' };
  });

  app.put('/api/reflection', async (request) => {
    const user = requireUser(request);
    const parsed = noteSchema.safeParse(request.body);
    if (!parsed.success) throw new DomainError('Keep the reflection to 2,000 characters.');
    const todayIso = localDateIso(new Date(), user.timezone);
    const clean = parsed.data.note.trim();
    await db.query(
      `INSERT INTO daily_reflections (user_id, date, note) VALUES ($1, $2, $3)
       ON CONFLICT (user_id, date) DO UPDATE SET note = EXCLUDED.note`,
      [user.id, todayIso, clean],
    );
    return { date: todayIso, note: clean };
  });

  app.route({
    method: ['GET', 'PUT'],
    url: '/api/weekly-review',
    handler: async (request) => {
      const user = requireUser(request);
      const now = new Date();
      const todayIso = localDateIso(now, user.timezone);
      const currentWeek = mondayOfIso(todayIso);
      const requested = (request.query as { week?: string }).week;
      let week = currentWeek;
      if (requested !== undefined || request.method === 'PUT') {
        if (!requested || !isValidIsoDate(requested) || weekdayIndex(requested) !== 0 || requested > currentWeek) {
          throw new DomainError('Choose the current week or an earlier week starting on a Monday.');
        }
        week = requested;
      }
      let noteUpdate: string | undefined;
      if (request.method === 'PUT') {
        const parsed = noteSchema.safeParse(request.body);
        if (!parsed.success) throw new DomainError('Keep the review note to 2,000 characters.');
        noteUpdate = parsed.data.note;
      }
      return db.transaction((tx) => getWeeklyReview(tx, user.id, user.timezone, now, week, noteUpdate));
    },
  });

  // --- Shopping ---
  app.get('/api/shopping', async (request) => {
    const user = requireUser(request);
    return db.transaction((tx) => listShoppingItems(tx, user.id));
  });

  app.post('/api/shopping', async (request) => {
    const user = requireUser(request);
    const parsed = shoppingCreateSchema.safeParse(request.body);
    if (!parsed.success) throw new DomainError('Choose a shopping level from 1 to 10.');
    await db.query(
      `INSERT INTO shopping_items (user_id, name, level, points_required, progress)
       VALUES ($1, $2, $3, $4, 0)`,
      [user.id, parsed.data.name, parsed.data.level, parsed.data.level * 2],
    );
    return { success: true };
  });

  app.delete('/api/shopping/:itemId', async (request) => {
    const user = requireUser(request);
    const itemId = Number((request.params as { itemId: string }).itemId);
    await db.query(`DELETE FROM shopping_items WHERE user_id = $1 AND id = $2`, [user.id, itemId]);
    return { success: true };
  });

  app.post('/api/shopping/:itemId/complete', async (request, reply) => {
    const user = requireUser(request);
    const itemId = Number((request.params as { itemId: string }).itemId);
    const todayIso = localDateIso(new Date(), user.timezone);
    try {
      await db.transaction(async (tx) => {
        await refreshDailyStateTx(tx, user.id, todayIso);
        await completeShoppingItemTx(tx, user.id, itemId);
      });
    } catch (error) {
      if (error instanceof DomainError && error.code === 'INSUFFICIENT_POINTS') {
        return reply.code(400).send(JSON.parse(error.message));
      }
      throw error;
    }
    return { success: true };
  });

  app.post('/api/shopping/:itemId/restore', async (request) => {
    const user = requireUser(request);
    const itemId = Number((request.params as { itemId: string }).itemId);
    await db.transaction((tx) => restoreShoppingItemTx(tx, user.id, itemId));
    return { success: true };
  });

  void addDaysIso;
}
