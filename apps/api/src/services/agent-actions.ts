import { randomUUID } from 'node:crypto';
import {
  addDaysIso,
  DomainError,
  isValidIsoDate,
  localDateIso,
  localIsoTimestamp,
  validateWorkoutTracking,
} from '@goofy/core';
import type { AssistantProviderName, DraftExecutor, ReadToolRunner } from '@goofy/agent';
import { decryptSecret, type Database, type QueryClient } from '@goofy/db';
import type { AppConfig } from '../config.js';
import { readStats } from './balances.js';
import { checkInHabit, listHabits } from './habits.js';
import { logWaterTx, readWater } from './hydration.js';
import { getRaceSummary, recordTrainingInRace } from './progression.js';
import { refreshDailyStateTx } from './rollover.js';
import {
  addStepsTx,
  changeTask,
  insertTask,
  listTasks,
  preserveCompletionPoints,
  requirePrioritySlot,
} from './tasks.js';
import { adjustWorkoutCountsTx, healthContextForUser, writeManualWorkoutTx } from './training.js';

export async function readProviderKey(
  db: Database,
  config: AppConfig,
  userId: string,
  provider: AssistantProviderName,
): Promise<string | null> {
  const row = await db.queryOne<{ encrypted_credentials: string | null }>(
    `SELECT encrypted_credentials FROM integrations WHERE user_id = $1 AND provider = $2`,
    [userId, provider],
  );
  if (row?.encrypted_credentials) {
    try {
      const parsed = JSON.parse(decryptSecret(row.encrypted_credentials, config.encryptionKey)) as { key?: string };
      if (parsed.key) return parsed.key;
    } catch {
      // Ignore undecryptable key
    }
  }
  if (provider === 'claude' && config.anthropicApiKey) return config.anthropicApiKey;
  if (provider === 'deepseek' && config.deepseekApiKey) return config.deepseekApiKey;
  return null;
}

export async function resolvePreferredProvider(
  db: Database,
  config: AppConfig,
  userId: string,
  requested?: AssistantProviderName,
): Promise<{ provider: AssistantProviderName; apiKey: string } | null> {
  if (requested) {
    const key = await readProviderKey(db, config, userId, requested);
    return key ? { provider: requested, apiKey: key } : null;
  }
  const claudeKey = await readProviderKey(db, config, userId, 'claude');
  if (claudeKey) return { provider: 'claude', apiKey: claudeKey };
  const deepseekKey = await readProviderKey(db, config, userId, 'deepseek');
  if (deepseekKey) return { provider: 'deepseek', apiKey: deepseekKey };
  return null;
}

export function createDraftExecutor(): DraftExecutor {
  return async (tx: QueryClient, userId: string, actionType: string, payload: Record<string, any>) => {
    const userRow = await tx.queryOne<{ timezone: string }>(`SELECT timezone FROM users WHERE id = $1`, [userId]);
    const timezone = userRow?.timezone || 'UTC';
    const now = new Date();
    const todayIso = localDateIso(now, timezone);
    await refreshDailyStateTx(tx, userId, todayIso);

    if (actionType === 'log_workout') {
      const day = String(payload['day'] || todayIso);
      const ctx = await healthContextForUser(tx, userId, timezone, now);
      if (!isValidIsoDate(day) || day < addDaysIso(ctx.todayIso, -27) || day > ctx.todayIso) {
        throw new DomainError('Choose today or a date in the last four weeks.');
      }
      const tracking = validateWorkoutTracking(payload['tracking'] ?? {});
      const duration = tracking['duration_seconds'] as number | undefined;
      const details: Record<string, any> = {
        status: 'completed',
        exercise_id: payload['exercise_id'],
        tracking,
      };
      if (duration) details['minutes'] = Math.max(1, Math.round(duration / 60));
      await writeManualWorkoutTx(tx, userId, day, String(payload['id'] || randomUUID()), details, localIsoTimestamp(now, ctx.tz));
      await adjustWorkoutCountsTx(tx, userId, 1, day, ctx.todayIso);
      await recordTrainingInRace(tx, userId, ctx.tz, now, day);
      return `Logged ${payload['title'] || payload['exercise_id']} for ${day}.`;
    }

    if (actionType === 'create_task') {
      const priority = Boolean(payload['priority']);
      if (priority) await requirePrioritySlot(tx, userId, todayIso);
      const task = await insertTask(tx, userId, { title: payload['title'], is_priority: priority });
      const steps = Array.isArray(payload['steps']) ? (payload['steps'] as string[]) : [];
      const added = steps.length > 0 ? await addStepsTx(tx, userId, timezone, now, task.id, steps) : 0;
      if (!added) return `Added ${task.title}.`;
      return `Added ${task.title} with ${added} ${added === 1 ? 'step' : 'steps'}.`;
    }

    if (actionType === 'priority' || actionType === 'append_steps') {
      const taskId = Number(payload['task_id']);
      const task = await tx.queryOne<{ id: number; title: string; completed: boolean }>(
        `SELECT id, title, completed FROM tasks WHERE user_id = $1 AND id = $2 AND parent_id IS NULL`,
        [userId, taskId],
      );
      if (!task || task.title !== payload['title'] || task.completed) {
        throw new DomainError('This task changed. Draft the request again with its current title.');
      }
      if (actionType === 'priority') {
        await requirePrioritySlot(tx, userId, todayIso);
        await changeTask(tx, userId, timezone, now, Number(task.id), { is_priority: true });
        return `${task.title} is in Priority.`;
      }
      await preserveCompletionPoints(tx, userId, Number(task.id));
      const added = await addStepsTx(tx, userId, timezone, now, Number(task.id), (payload['steps'] as string[]) || []);
      return `Added ${added} ${added === 1 ? 'step' : 'steps'} to ${task.title}.`;
    }

    if (actionType === 'complete_task') {
      const taskId = Number(payload['task_id']);
      const completed = payload['completed'] !== false;
      const updated = await changeTask(tx, userId, timezone, now, taskId, { completed, include_subtasks: true });
      if (!updated) throw new DomainError('Task not found.', 404);
      return `${completed ? 'Completed' : 'Reopened'} ${updated.title}.`;
    }

    if (actionType === 'log_water') {
      const ctx = await healthContextForUser(tx, userId, timezone, now);
      const res = await logWaterTx(tx, userId, ctx.tz, now, ctx.todayIso, 150, true);
      return `Logged 150 ml water (${res.total_ml} ml today).`;
    }

    if (actionType === 'check_in_habit') {
      const habit = await checkInHabit(
        tx,
        userId,
        timezone,
        now,
        Number(payload['habit_id']),
        payload['checked'] !== false,
        todayIso,
      );
      return `Updated ${habit.title}.`;
    }

    if (actionType === 'nango_sync') {
      const provider = String(payload['provider'] || '').trim();
      if (!provider) {
        throw new DomainError('Choose an integration provider to sync.');
      }
      const integration = await tx.queryOne<{ nango_connection_id: string | null }>(
        `SELECT nango_connection_id FROM integrations WHERE user_id = $1 AND provider = $2`,
        [userId, provider],
      );
      await tx.query(
        `INSERT INTO jobs (user_id, queue, payload, status, idempotency_key)
         VALUES ($1, 'nango_sync', $2::jsonb, 'queued', $3)
         ON CONFLICT (idempotency_key) DO NOTHING`,
        [
          userId,
          JSON.stringify({
            providerConfigKey: provider,
            connectionId: integration?.nango_connection_id ?? null,
            endUser: { endUserId: userId },
          }),
          `nango_manual:${userId}:${provider}:${String(payload['id'] || randomUUID())}`,
        ],
      );
      return `Queued sync for ${provider}.`;
    }

    throw new DomainError('Choose a supported assistant action.');
  };
}

export function createReadToolRunner(db: Database, userTimezone: string): ReadToolRunner {
  return async (uid, toolName) => {
    const now = new Date();
    const todayIso = localDateIso(now, userTimezone);
    return db.transaction(async (tx) => {
      if (toolName === 'list_tasks') return listTasks(tx, uid, todayIso);
      if (toolName === 'list_habits') return listHabits(tx, uid, todayIso);
      if (toolName === 'get_water_today') return readWater(tx, uid, todayIso);
      if (toolName === 'get_race_status') return getRaceSummary(tx, uid, userTimezone, now);
      return {
        tasks: await listTasks(tx, uid, todayIso),
        habits: await listHabits(tx, uid, todayIso),
        water: await readWater(tx, uid, todayIso),
        stats: await readStats(tx, uid),
      };
    });
  };
}
