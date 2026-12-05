import type { FastifyInstance } from 'fastify';
import {
  addDaysIso,
  DomainError,
  EIGHT_WEEK_KEYS,
  EIGHT_WEEK_LENGTH,
  EIGHT_WEEK_START,
  EXERCISES,
  isValidIsoDate,
  localIsoTimestamp,
  namedExerciseDetails,
  validateCheckinDetails,
  validateNumber,
  weekdayIndex,
} from '@goofy/core';
import { decryptSecret, encryptSecret, type Database } from '@goofy/db';
import type { AppConfig } from '../config.js';
import { requireUser } from '../middleware/auth.js';
import { readStats } from '../services/balances.js';
import { recordTrainingInRace } from '../services/progression.js';
import { ensureDailyRollover, refreshDailyStateTx } from '../services/rollover.js';
import {
  adjustWorkoutCountsTx,
  blocksForDay,
  changeTrainingSlotTx,
  getBriefingData,
  healthContextForUser,
  readBodyweight,
  saveTrainingOutcomeTx,
  trainingPayload,
  upsertExerciseWeightTx,
  writeManualWorkoutTx,
} from '../services/training.js';
import { listTasks } from '../services/tasks.js';

const GUIDED_SLOTS = new Set(['athlete-lift-a', 'athlete-lift-b']);
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function registerTrainingRoutes(app: FastifyInstance, db: Database, config: AppConfig) {
  app.get('/api/todo_workouts', async (request) => {
    const user = requireUser(request);
    await ensureDailyRollover(db, user.id, user.timezone);
    return (
      await db.query(
        `SELECT * FROM todo_workouts WHERE user_id = $1 AND completed = FALSE
         AND lower(trim(exercise_name)) NOT IN ('drink power', 'creatine', 'morning: water with salt')
         ORDER BY id`,
        [user.id],
      )
    ).rows;
  });

  app.put('/api/todo_workouts/:todoId/complete', async (request) => {
    const user = requireUser(request);
    const todoId = Number((request.params as { todoId: string }).todoId);
    const now = new Date();
    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, now);
      await refreshDailyStateTx(tx, user.id, ctx.todayIso);
      const item = await tx.queryOne<{ exercise_name: string; completed: boolean }>(
        `SELECT exercise_name, completed FROM todo_workouts WHERE user_id = $1 AND id = $2`,
        [user.id, todoId],
      );
      if (item && !item.completed) {
        await tx.query(`UPDATE todo_workouts SET completed = TRUE WHERE user_id = $1 AND id = $2`, [user.id, todoId]);
        const title = item.exercise_name || 'Carry-over exercise';
        const details = { ...namedExerciseDetails(title), source: 'carryover' };
        await saveTrainingOutcomeTx(
          tx,
          user.id,
          ctx.todayIso,
          { slot: `carryover-${todoId}`, title, kind: 'movement', steps: details.steps, muscle_groups: details.muscle_groups },
          'completed',
          localIsoTimestamp(now, ctx.tz),
          details,
        );
      }
      return {
        success: true,
        training: await trainingPayload(tx, user.id, ctx.todayIso),
        stats: await readStats(tx, user.id),
      };
    });
  });

  app.put('/api/health/bodyweight/:day', async (request) => {
    const user = requireUser(request);
    const day = (request.params as { day: string }).day;
    const body = request.body as Record<string, unknown> | null;
    if (!body || typeof body !== 'object' || !('kg' in body)) {
      throw new DomainError('Provide a weight in kg or null to clear the measurement.');
    }
    if (!isValidIsoDate(day)) throw new DomainError('Use a date in YYYY-MM-DD format.');

    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, new Date());
      if (day < addDaysIso(ctx.todayIso, -27) || day > ctx.todayIso) {
        throw new DomainError('Choose a date within the last 28 days, including today.');
      }
      const kg = body['kg'];
      if (kg === null) {
        await tx.query(`DELETE FROM bodyweight_logs WHERE user_id = $1 AND day = $2`, [user.id, day]);
        return { day, kg: null };
      }
      if (typeof kg !== 'number' || !Number.isFinite(kg) || kg < 0.01 || kg > 1000 || Math.round(kg * 100) !== kg * 100) {
        throw new DomainError('Enter a weight from 0.01 to 1000 kg with up to two decimal places.');
      }
      const hasContext = 'condition' in body || 'measured_time' in body;
      let condition: string | null = null;
      let measuredTime: string | null = null;
      if (hasContext) {
        const existing = await tx.queryOne<{ condition: string | null; measured_time: string | null }>(
          `SELECT condition, measured_time FROM bodyweight_logs WHERE user_id = $1 AND day = $2`,
          [user.id, day],
        );
        condition = 'condition' in body ? (body['condition'] as string) : existing?.condition || 'unknown';
        measuredTime = 'measured_time' in body ? (body['measured_time'] as string | null) : existing?.measured_time ?? null;
        if (!['morning', 'other', 'unknown'].includes(condition)) {
          throw new DomainError('Choose comparable morning, other conditions, or unknown.');
        }
        if (measuredTime !== null && (typeof measuredTime !== 'string' || !/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(measuredTime))) {
          throw new DomainError('Enter a local time in HH:MM format or leave the time empty.');
        }
      }
      await tx.query(
        `INSERT INTO bodyweight_logs (user_id, day, kg, condition, measured_time)
         VALUES ($1, $2, $3, $4, $5)
         ON CONFLICT (user_id, day) DO UPDATE SET
           kg = EXCLUDED.kg,
           condition = COALESCE(EXCLUDED.condition, bodyweight_logs.condition),
           measured_time = COALESCE(EXCLUDED.measured_time, bodyweight_logs.measured_time)`,
        [user.id, day, kg, condition, measuredTime],
      );
      const rows = await readBodyweight(tx, user.id, day, day);
      return rows[0] ?? { day, kg };
    });
  });

  app.put('/api/health/athlete-plan', async (request) => {
    const user = requireUser(request);
    const data = request.body as Record<string, unknown> | null;
    if (!data || typeof data !== 'object') throw new DomainError('Choose when to start or which week to use.');
    const now = new Date();
    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, now);
      const [startKey, weekKey] = EIGHT_WEEK_KEYS;

      if (data['start'] === EIGHT_WEEK_START) {
        await tx.query(
          `INSERT INTO user_settings (user_id, key, value) VALUES ($1, $2, $3), ($1, $4, '1')
           ON CONFLICT (user_id, key) DO NOTHING`,
          [user.id, startKey, EIGHT_WEEK_START, weekKey],
        );
        const nextCtx = await healthContextForUser(tx, user.id, user.timezone, now);
        return { training: await trainingPayload(tx, user.id, nextCtx.todayIso) };
      }

      const hasEight = await tx.queryOne(
        `SELECT 1 FROM user_settings WHERE user_id = $1 AND key = $2 AND value = $3`,
        [user.id, startKey, EIGHT_WEEK_START],
      );
      if (hasEight) {
        const week = data['week'];
        if (typeof week !== 'number' || !Number.isInteger(week) || week < 1 || week > EIGHT_WEEK_LENGTH) {
          throw new DomainError('Choose an available prescription week.');
        }
        await tx.query(
          `INSERT INTO user_settings (user_id, key, value) VALUES ($1, $2, $3)
           ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
          [user.id, weekKey, String(week)],
        );
        return { training: await trainingPayload(tx, user.id, ctx.todayIso) };
      }

      const active = await tx.queryOne<{ value: string }>(
        `SELECT value FROM user_settings WHERE user_id = $1 AND key = 'athlete_plan_start'`,
        [user.id],
      );
      if (!active) {
        const start = data['start'];
        if (typeof start !== 'string' || !isValidIsoDate(start)) {
          throw new DomainError('Choose a Monday for the first week.');
        }
        if (weekdayIndex(start) !== 0) throw new DomainError('The block starts on a Monday.');
        await tx.query(
          `INSERT INTO user_settings (user_id, key, value) VALUES ($1, 'athlete_plan_start', $2), ($1, 'athlete_plan_week', '1')
           ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
          [user.id, start],
        );
      } else {
        const week = data['week'];
        if (typeof week !== 'number' || !Number.isInteger(week) || week < 1 || week > 4) {
          throw new DomainError('Choose an available prescription week.');
        }
        await tx.query(
          `INSERT INTO user_settings (user_id, key, value) VALUES ($1, 'athlete_plan_week', $2)
           ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
          [user.id, String(week)],
        );
      }
      const nextCtx = await healthContextForUser(tx, user.id, user.timezone, now);
      return { training: await trainingPayload(tx, user.id, nextCtx.todayIso) };
    });
  });

  app.put('/api/health/recovery/:day', async (request) => {
    const user = requireUser(request);
    const day = (request.params as { day: string }).day;
    if (!isValidIsoDate(day)) throw new DomainError('Choose a date within the last 28 days.');
    const record = validateCheckinDetails(request.body);
    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, new Date());
      if (day < addDaysIso(ctx.todayIso, -27) || day > ctx.todayIso) {
        throw new DomainError('Choose a date within the last 28 days.');
      }
      if (Object.keys(record).length > 0) {
        await tx.query(
          `INSERT INTO recovery_checkins (user_id, day, record) VALUES ($1, $2, $3::jsonb)
           ON CONFLICT (user_id, day) DO UPDATE SET record = EXCLUDED.record`,
          [user.id, day, JSON.stringify(record)],
        );
      } else {
        await tx.query(`DELETE FROM recovery_checkins WHERE user_id = $1 AND day = $2`, [user.id, day]);
      }
      return { day, record };
    });
  });

  app.put('/api/training/:day/boxing/freshness', async (request) => {
    const user = requireUser(request);
    const day = (request.params as { day: string }).day;
    const body = request.body as Record<string, unknown> | null;
    if (!body || typeof body !== 'object' || !('leg_freshness' in body)) {
      throw new DomainError('Choose a Friday leg freshness rating.');
    }
    if (!isValidIsoDate(day) || weekdayIndex(day) !== 4) {
      throw new DomainError('Choose a Friday within the last 28 days.');
    }
    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, new Date());
      if (day < addDaysIso(ctx.todayIso, -27) || day > ctx.todayIso) {
        throw new DomainError('Choose a Friday within the last 28 days.');
      }
      const score = validateNumber(body['leg_freshness'], 'leg freshness', 1, 5, true);
      if (score === null) {
        await tx.query(`DELETE FROM friday_freshness WHERE user_id = $1 AND day = $2`, [user.id, day]);
      } else {
        await tx.query(
          `INSERT INTO friday_freshness (user_id, day, score) VALUES ($1, $2, $3)
           ON CONFLICT (user_id, day) DO UPDATE SET score = EXCLUDED.score`,
          [user.id, day, score],
        );
      }
      return { training: await trainingPayload(tx, user.id, ctx.todayIso), stats: await readStats(tx, user.id) };
    });
  });

  app.put('/api/training/:day/:slot/:action', async (request) => {
    const user = requireUser(request);
    const { day, slot, action } = request.params as { day: string; slot: string; action: string };
    const data = (request.body as Record<string, any> | undefined) ?? {};
    const now = new Date();
    return db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, user.id, user.timezone, now);
      await refreshDailyStateTx(tx, user.id, ctx.todayIso);
      if (slot.startsWith('custom-')) {
        const taskId = Number(slot.slice('custom-'.length));
        const completed = action === 'complete';
        const { changeTask } = await import('../services/tasks.js');
        await changeTask(tx, user.id, ctx.tz, now, taskId, {
          completed,
          progress: completed ? 100 : 0,
          include_subtasks: true,
        });
        return {
          training: await trainingPayload(tx, user.id, ctx.todayIso),
          stats: await readStats(tx, user.id),
          tasks: await listTasks(tx, user.id, ctx.todayIso),
        };
      }
      return changeTrainingSlotTx(tx, user.id, user.timezone, now, day, slot, action, data);
    });
  });

  app.route({
    method: ['PUT', 'DELETE'],
    url: '/api/training/:day/workouts/:entryId',
    handler: async (request) => {
      const user = requireUser(request);
      const { day, entryId } = request.params as { day: string; entryId: string };
      if (!UUID_RE.test(entryId)) throw new DomainError('Invalid workout identifier.', 404);
      if (!isValidIsoDate(day)) throw new DomainError('Invalid workout date.');

      const now = new Date();
      return db.transaction(async (tx) => {
        const ctx = await healthContextForUser(tx, user.id, user.timezone, now);
        await refreshDailyStateTx(tx, user.id, ctx.todayIso);
        const prior = await tx.queryOne<{ status: string; completed_at: string }>(
          `SELECT status, completed_at FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`,
          [user.id, day, entryId],
        );
        if (day !== ctx.todayIso && (!prior || day < addDaysIso(ctx.todayIso, -27) || day > ctx.todayIso)) {
          throw new DomainError('Reopen the training log to select today.', 409);
        }
        const wasComplete = prior?.status === 'completed';
        let completed = false;
        if (request.method === 'DELETE') {
          await tx.query(`DELETE FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`, [
            user.id,
            day,
            entryId,
          ]);
        } else {
          const data = request.body as Record<string, any> | null;
          if (!data || (data['status'] !== 'completed' && data['status'] !== 'skipped')) {
            throw new DomainError('Choose completed or skipped.');
          }
          if (typeof data['exercise_id'] !== 'string' || !EXERCISES[data['exercise_id']]) {
            throw new DomainError('Choose an exercise from the list.');
          }
          await writeManualWorkoutTx(tx, user.id, day, entryId, data, localIsoTimestamp(now, ctx.tz), prior);
          completed = data['status'] === 'completed';
        }
        if (completed !== wasComplete) {
          await adjustWorkoutCountsTx(tx, user.id, (completed ? 1 : 0) - (wasComplete ? 1 : 0), day, ctx.todayIso);
          await recordTrainingInRace(tx, user.id, ctx.tz, now, day);
        }
        return { training: await trainingPayload(tx, user.id, ctx.todayIso), stats: await readStats(tx, user.id) };
      });
    },
  });

  app.route({
    method: ['GET', 'PUT', 'DELETE'],
    url: '/api/health/guided-lift/:day/:slot',
    handler: async (request) => {
      const user = requireUser(request);
      const { day, slot } = request.params as { day: string; slot: string };
      if (!isValidIsoDate(day)) throw new DomainError('Choose a lift date.');
      if (!GUIDED_SLOTS.has(slot)) throw new DomainError('Choose a scheduled lift.', 404);

      return db.transaction(async (tx) => {
        const saved = await tx.queryOne<{
          revision: string;
          previous_revision: string;
          block: unknown;
          draft: unknown;
        }>(`SELECT revision::text, previous_revision::text, block, draft FROM guided_lift_drafts WHERE user_id = $1 AND day = $2 AND slot = $3`, [
          user.id,
          day,
          slot,
        ]);

        if (request.method === 'DELETE') {
          const body = request.body as Record<string, unknown> | null;
          if (!body || typeof body['revision'] !== 'number' || !Number.isInteger(body['revision'])) {
            throw new DomainError('Supply the saved lift revision.');
          }
          if (saved && body['revision'] !== Number(saved.revision)) {
            throw new DomainError('This lift changed. Reopen it before discarding.', 409);
          }
          await tx.query(`DELETE FROM guided_lift_drafts WHERE user_id = $1 AND day = $2 AND slot = $3`, [
            user.id,
            day,
            slot,
          ]);
          return { revision: 0, draft: null };
        }

        const existingDone = await tx.queryOne(
          `SELECT 1 FROM training_completions WHERE user_id = $1 AND day = $2 AND slot = $3`,
          [user.id, day, slot],
        );
        if (existingDone) throw new DomainError('This session already has a journal entry.', 409);

        let block: unknown;
        if (saved) {
          block = typeof saved.block === 'string' ? JSON.parse(saved.block) : saved.block;
        } else {
          const ctx = await healthContextForUser(tx, user.id, user.timezone, new Date());
          if (day !== ctx.todayIso) throw new DomainError('There is no saved lift on this date.', 404);
          const planned = (await blocksForDay(tx, user.id, day)).find((b) => b.slot === slot && b.prescription);
          if (!planned) throw new DomainError("Choose a lift from today's training plan.", 404);
          block = planned;
        }

        const revision = saved ? Number(saved.revision) : 0;
        const draftObj = saved ? (typeof saved.draft === 'string' ? JSON.parse(saved.draft) : saved.draft) : null;
        if (request.method === 'GET') {
          return { revision, draft: draftObj, block };
        }

        const body = request.body as Record<string, unknown> | null;
        if (
          !body ||
          typeof body['revision'] !== 'number' ||
          !Number.isInteger(body['revision']) ||
          !body['draft'] ||
          typeof body['draft'] !== 'object'
        ) {
          throw new DomainError('Supply the current revision and lift draft.');
        }
        if (body['revision'] !== revision) {
          if (
            saved &&
            body['revision'] === Number(saved.previous_revision) &&
            JSON.stringify(body['draft']) === JSON.stringify(draftObj)
          ) {
            return { revision, draft: draftObj };
          }
          throw new DomainError('This lift was updated in another window. Reopen the saved draft.', 409);
        }
        const nextRevision = Math.max(revision + 1, Date.now());
        await tx.query(
          `INSERT INTO guided_lift_drafts (user_id, day, slot, revision, previous_revision, block, draft, updated_at)
           VALUES ($1, $2, $3, $4, $5, $6::jsonb, $7::jsonb, NOW())
           ON CONFLICT (user_id, day, slot) DO UPDATE SET
             revision = EXCLUDED.revision,
             previous_revision = EXCLUDED.previous_revision,
             block = EXCLUDED.block,
             draft = EXCLUDED.draft,
             updated_at = NOW()`,
          [user.id, day, slot, nextRevision, revision, JSON.stringify(block), JSON.stringify(body['draft'])],
        );
        return { revision: nextRevision, draft: body['draft'] };
      });
    },
  });

  app.put('/api/training/weights', async (request) => {
    const user = requireUser(request);
    const body = request.body as Record<string, unknown> | null;
    if (!body || typeof body !== 'object') {
      throw new DomainError('Provide an exercise weight update.');
    }
    const rawKey = typeof body['exercise_key'] === 'string' ? body['exercise_key'].trim().toLowerCase() : '';
    if (!rawKey || rawKey.length > 80) {
      throw new DomainError('Invalid exercise key.');
    }
    const rawWeight = body['weight_kg'];
    let weightKg: number | null = null;
    if (rawWeight !== null && rawWeight !== undefined) {
      if (typeof rawWeight !== 'number' || !Number.isFinite(rawWeight) || rawWeight < 0 || rawWeight > 500) {
        throw new DomainError('Enter a working weight between 0 and 500 kg.');
      }
      weightKg = Math.round(rawWeight * 100) / 100;
    }
    const rawFeel = body['feel'];
    let feel: 'easy' | 'solid' | 'hard' | undefined;
    if (rawFeel !== undefined && rawFeel !== null) {
      if (rawFeel !== 'easy' && rawFeel !== 'solid' && rawFeel !== 'hard') {
        throw new DomainError('Feel must be easy, solid, or hard.');
      }
      feel = rawFeel;
    }
    const rawStep = body['step_kg'];
    let stepKg: number | undefined;
    if (rawStep !== undefined && rawStep !== null) {
      if (typeof rawStep !== 'number' || !Number.isFinite(rawStep) || rawStep < 0.25 || rawStep > 25) {
        throw new DomainError('Step increment must be between 0.25 and 25 kg.');
      }
      stepKg = Math.round(rawStep * 100) / 100;
    }

    return db.transaction(async (tx) => {
      const entry = {
        weight_kg: weightKg,
        ...(feel ? { feel } : {}),
        ...(stepKg ? { step_kg: stepKg } : {}),
      };
      const weights = await upsertExerciseWeightTx(tx, user.id, rawKey, entry);
      return { exercise_weights: weights };
    });
  });

  app.get('/api/health/briefing', async (request) => {
    const user = requireUser(request);
    const voice = (request.query as { voice?: string }).voice || 'archivist';
    const now = new Date();
    await ensureDailyRollover(db, user.id, user.timezone, now);
    return db.transaction((tx) => getBriefingData(tx, user.id, user.timezone, now, voice));
  });

  app.route({
    method: ['GET', 'PUT', 'DELETE'],
    url: '/api/health/set-voice/key',
    handler: async (request) => {
      const user = requireUser(request);
      if (request.method === 'PUT') {
        const body = request.body as { key?: string } | null;
        const key = body?.key?.trim();
        if (!key || !/^sk-[A-Za-z0-9_-]{8,250}$/.test(key)) {
          throw new DomainError('Enter a DeepSeek API key.');
        }
        const enc = encryptSecret(JSON.stringify({ key }), config.encryptionKey);
        await db.query(
          `INSERT INTO integrations (id, user_id, provider, encrypted_credentials, status, updated_at)
           VALUES (gen_random_uuid(), $1, 'deepseek', $2, 'connected', NOW())
           ON CONFLICT (user_id, provider) DO UPDATE SET
             encrypted_credentials = EXCLUDED.encrypted_credentials, status = 'connected', updated_at = NOW()`,
          [user.id, enc],
        ).catch(async () => {
          // PGlite-safe UUID generation in JS if gen_random_uuid isn't preferred
          const { randomUUID } = await import('node:crypto');
          await db.query(
            `INSERT INTO integrations (id, user_id, provider, encrypted_credentials, status, updated_at)
             VALUES ($1, $2, 'deepseek', $3, 'connected', NOW())
             ON CONFLICT (user_id, provider) DO UPDATE SET
               encrypted_credentials = EXCLUDED.encrypted_credentials, status = 'connected', updated_at = NOW()`,
            [randomUUID(), user.id, enc],
          );
        });
      } else if (request.method === 'DELETE') {
        await db.query(`DELETE FROM integrations WHERE user_id = $1 AND provider = 'deepseek'`, [user.id]);
      }
      const row = await db.queryOne<{ encrypted_credentials: string | null }>(
        `SELECT encrypted_credentials FROM integrations WHERE user_id = $1 AND provider = 'deepseek'`,
        [user.id],
      );
      let configured = Boolean(config.deepseekApiKey);
      if (row?.encrypted_credentials) {
        try {
          const parsed = JSON.parse(decryptSecret(row.encrypted_credentials, config.encryptionKey)) as { key?: string };
          configured = Boolean(parsed.key);
        } catch {
          configured = false;
        }
      }
      return { configured, model: 'deepseek-chat' };
    },
  });
}
