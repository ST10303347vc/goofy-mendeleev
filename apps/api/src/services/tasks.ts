import { createHash } from 'node:crypto';
import {
  addDaysIso,
  computeAncestorProgress,
  computeOccurrence,
  DomainError,
  isCustomWorkoutTitleForDay,
  localDateIso,
  localIsoTimestamp,
  mondayOfIso,
  SUPPORTED_REPEATS,
  taskPointValue,
  validateIsoPlanDate,
  validateSourceUrl,
  type TaskOccurrenceLike,
  type TaskRecordLike,
} from '@goofy/core';
import type { QueryClient } from '@goofy/db';
import { adjustTaskPoints } from './balances.js';
import { exampleWeekAvailable, recordRaceContribution } from './progression.js';

export interface DbTaskRow extends TaskRecordLike {
  description: string | null;
  is_priority: boolean;
  progress: number;
  completion_points: number | null;
  goal: string | null;
  deadline: string | null;
  source_url: string | null;
  duration_minutes: number | null;
  race_points: number;
}

const PLAN_KEYS = new Set([
  'goal',
  'planned_day',
  'deadline',
  'source_url',
  'duration_minutes',
  'race_points',
  'schedule_days',
  'weekly_quota',
  'schedule_paused',
]);

export function parsePlanChanges(data: Record<string, unknown>, existing?: DbTaskRow | null): Record<string, unknown> {
  if (existing && !Object.keys(data).some((k) => PLAN_KEYS.has(k)) && !('repeat_interval' in data)) {
    return {};
  }
  const result: Record<string, unknown> = {};
  for (const key of Object.keys(data)) {
    if (!PLAN_KEYS.has(key)) continue;
    const value = data[key];
    if (key === 'planned_day' || key === 'deadline') {
      result[key] = validateIsoPlanDate(value as string | null | undefined);
    } else if (key === 'goal' || key === 'source_url') {
      if (value !== null && value !== undefined && typeof value !== 'string') {
        throw new DomainError('Enter the goal and link as text.');
      }
      if (key === 'source_url') {
        result[key] = validateSourceUrl(value as string | null | undefined);
      } else {
        const trimmed = ((value as string | null | undefined) || '').trim() || null;
        if (trimmed && trimmed.length > 180) throw new DomainError('Shorten the goal or link.');
        result[key] = trimmed;
      }
    } else if (key === 'schedule_days') {
      if (!Array.isArray(value) || value.some((d) => typeof d !== 'number' || !Number.isInteger(d) || d < 0 || d > 6)) {
        throw new DomainError('Choose valid weekdays.');
      }
      const unique = Array.from(new Set(value as number[])).sort((a, b) => a - b);
      result[key] = unique.join(',') || null;
    } else if (key === 'schedule_paused') {
      if (typeof value !== 'boolean') throw new DomainError('Choose a valid pause setting.');
      result[key] = value;
    } else {
      const bounds: Record<string, [number, number]> = {
        weekly_quota: [1, 7],
        duration_minutes: [1, 1440],
        race_points: [0, 10],
      };
      const [low, high] = bounds[key]!;
      if (!(value === null && key !== 'race_points') && (typeof value !== 'number' || !Number.isInteger(value) || value < low || value > high)) {
        throw new DomainError(`Choose a whole number between ${low} and ${high}.`);
      }
      result[key] = value;
    }
  }

  const repeat = 'repeat_interval' in data ? (data['repeat_interval'] as string | null) : existing?.repeat_interval ?? null;
  if (repeat !== null && (typeof repeat !== 'string' || !SUPPORTED_REPEATS.has(repeat))) {
    throw new DomainError('Choose a supported repeat schedule.');
  }
  const merged = (k: keyof DbTaskRow) => (k in result ? result[k] : existing?.[k] ?? null);
  if (repeat === 'weekdays' && !merged('schedule_days')) {
    throw new DomainError('Choose at least one weekday.');
  }
  if (repeat === 'quota' && !merged('weekly_quota')) {
    throw new DomainError('Choose a weekly count.');
  }
  const hasParent = data['parent_id'] != null || existing?.parent_id != null;
  if (repeat && data['parent_id'] != null && (repeat === 'weekdays' || repeat === 'quota')) {
    throw new DomainError('Set the schedule on the parent task.');
  }
  if (Object.keys(result).length > 0 && hasParent) {
    throw new DomainError('Set the plan on the parent task.');
  }
  return result;
}

function serializeTask(row: DbTaskRow, extra: Record<string, unknown> = {}) {
  return {
    id: Number(row.id),
    title: row.title,
    description: row.description,
    parent_id: row.parent_id !== null ? Number(row.parent_id) : null,
    completed: row.completed ? 1 : 0,
    progress: Number(row.progress ?? 0),
    repeat_interval: row.repeat_interval,
    last_completed_at: row.last_completed_at,
    is_priority: row.is_priority ? 1 : 0,
    goal: row.goal,
    planned_day: row.planned_day,
    deadline: row.deadline,
    source_url: row.source_url,
    duration_minutes: row.duration_minutes !== null ? Number(row.duration_minutes) : null,
    race_points: Number(row.race_points ?? 0),
    schedule_days: row.schedule_days,
    weekly_quota: row.weekly_quota !== null ? Number(row.weekly_quota) : null,
    schedule_paused: row.schedule_paused ? 1 : 0,
    ...extra,
  };
}

export async function listTasks(tx: QueryClient, userId: string, todayIso: string) {
  const rows = (
    await tx.query<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 ORDER BY id`, [userId])
  ).rows;
  const occRows = (
    await tx.query<TaskOccurrenceLike & { task_id: number }>(
      `SELECT task_id, occurrence_key, planned_day, status, completed_at, moved
       FROM task_occurrences WHERE user_id = $1`,
      [userId],
    )
  ).rows;
  const occByTask = new Map<number, TaskOccurrenceLike[]>();
  for (const occ of occRows) {
    const tid = Number(occ.task_id);
    const list = occByTask.get(tid) ?? [];
    list.push(occ);
    occByTask.set(tid, list);
  }

  const map = new Map<number, ReturnType<typeof serializeTask> & { sub_tasks: any[] }>();
  for (const row of rows) {
    const tid = Number(row.id);
    const extra: Record<string, unknown> = { sub_tasks: [] };
    if (row.parent_id === null) {
      extra['occurrence'] = computeOccurrence({ ...row, id: tid }, occByTask.get(tid) ?? [], todayIso);
    }
    map.set(tid, serializeTask(row, extra) as any);
  }

  const roots: any[] = [];
  for (const task of map.values()) {
    if (task.parent_id === null) {
      roots.push(task);
    } else {
      const parent = map.get(task.parent_id);
      if (parent) parent.sub_tasks.push(task);
    }
  }
  return roots;
}

export async function preserveCompletionPoints(tx: QueryClient, userId: string, taskId: number): Promise<boolean> {
  const task = await tx.queryOne<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 AND id = $2`, [userId, taskId]);
  if (!task) return false;
  if (task.completed && task.completion_points === null) {
    const stepRow = await tx.queryOne<{ exists: number }>(
      `SELECT 1 AS exists FROM tasks WHERE user_id = $1 AND parent_id = $2 LIMIT 1`,
      [userId, taskId],
    );
    const pts = taskPointValue(task.parent_id !== null, Boolean(stepRow));
    await tx.query(`UPDATE tasks SET completion_points = $3 WHERE user_id = $1 AND id = $2`, [userId, taskId, pts]);
  }
  return true;
}

export async function insertTask(tx: QueryClient, userId: string, data: Record<string, unknown>) {
  const plan = parsePlanChanges(data);
  const row = await tx.queryOne<DbTaskRow>(
    `INSERT INTO tasks (user_id, title, description, parent_id, repeat_interval, is_priority)
     VALUES ($1, $2, $3, $4, $5, $6) RETURNING *`,
    [
      userId,
      data['title'],
      data['description'] ?? null,
      data['parent_id'] ?? null,
      data['repeat_interval'] ?? null,
      Boolean(data['is_priority']),
    ],
  );
  const newId = Number(row!.id);
  const planKeys = Object.keys(plan);
  if (planKeys.length > 0) {
    const sets = planKeys.map((k, idx) => `${k} = $${idx + 3}`).join(', ');
    await tx.query(`UPDATE tasks SET ${sets} WHERE user_id = $1 AND id = $2`, [
      userId,
      newId,
      ...planKeys.map((k) => plan[k]),
    ]);
  }
  const fresh = await tx.queryOne<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 AND id = $2`, [userId, newId]);
  return serializeTask(fresh!, { sub_tasks: [] });
}

async function storeOccurrence(
  tx: QueryClient,
  userId: string,
  taskId: number,
  title: string,
  key: string,
  dayIso: string | null,
  status: string,
  completedAt: string | null = null,
) {
  await tx.query(
    `INSERT INTO task_occurrences (user_id, task_id, occurrence_key, planned_day, status, completed_at, title, moved)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
     ON CONFLICT (user_id, task_id, occurrence_key) DO UPDATE SET
       planned_day = EXCLUDED.planned_day,
       status = EXCLUDED.status,
       completed_at = EXCLUDED.completed_at,
       title = EXCLUDED.title,
       moved = (task_occurrences.moved OR EXCLUDED.moved)`,
    [userId, taskId, key, dayIso, status, completedAt, title, status === 'moved'],
  );
}

async function recordTaskOccurrenceCompletion(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  task: DbTaskRow,
  completed: boolean,
): Promise<string> {
  const todayIso = localDateIso(now, timezone);
  const occs = (
    await tx.query<TaskOccurrenceLike>(
      `SELECT occurrence_key, planned_day, status, completed_at, moved
       FROM task_occurrences WHERE user_id = $1 AND task_id = $2`,
      [userId, Number(task.id)],
    )
  ).rows;
  const current = computeOccurrence({ ...task, id: Number(task.id) }, occs, todayIso);
  if (completed) {
    if (task.schedule_paused || current.status !== 'open') {
      throw new DomainError('Resume the task or restore its occurrence first.');
    }
    if (current.day && current.day > todayIso) {
      throw new DomainError('This occurrence is scheduled for a future day.');
    }
    await storeOccurrence(
      tx,
      userId,
      Number(task.id),
      task.title,
      current.key,
      current.day,
      'completed',
      localIsoTimestamp(now, timezone),
    );
  } else {
    const prev = await tx.queryOne<{ moved: boolean }>(
      `SELECT moved FROM task_occurrences WHERE user_id = $1 AND task_id = $2 AND occurrence_key = $3`,
      [userId, Number(task.id), current.key],
    );
    await storeOccurrence(
      tx,
      userId,
      Number(task.id),
      task.title,
      current.key,
      current.day,
      prev?.moved ? 'moved' : 'open',
      null,
    );
  }
  return current.key;
}

async function updateTaskFields(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  taskId: number,
  data: Record<string, unknown>,
  score = true,
  onCustomWorkoutChanged?: (task: DbTaskRow, completed: boolean) => Promise<void>,
) {
  const oldTask = await tx.queryOne<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 AND id = $2`, [userId, taskId]);
  if (!oldTask) return null;

  const sets: string[] = [];
  const params: unknown[] = [userId, taskId];
  let idx = 3;

  for (const key of ['title', 'description', 'completed', 'progress', 'repeat_interval', 'is_priority'] as const) {
    if (!(key in data)) continue;
    const rawVal = data[key];
    if (key === 'completed') {
      const completed = Boolean(rawVal);
      if (completed === Boolean(oldTask.completed)) continue;
      let award = oldTask.completion_points !== null ? Number(oldTask.completion_points) : null;
      if (completed) {
        award = oldTask.parent_id === null ? 2 : 0;
      } else if (award === null) {
        const hasSteps = await tx.queryOne<{ exists: number }>(
          `SELECT 1 AS exists FROM tasks WHERE user_id = $1 AND parent_id = $2 LIMIT 1`,
          [userId, taskId],
        );
        award = taskPointValue(oldTask.parent_id !== null, Boolean(hasSteps));
      }

      sets.push(`completed = $${idx++}`, `last_completed_at = $${idx++}`, `completion_points = $${idx++}`);
      params.push(completed, completed ? localIsoTimestamp(now, timezone) : null, completed ? award : null);

      if (score) {
        if (oldTask.parent_id === null) {
          const occKey = await recordTaskOccurrenceCompletion(tx, userId, timezone, now, oldTask, completed);
          await recordRaceContribution(tx, userId, timezone, now, {
            kind: 'task',
            occurrence: `task:${taskId}:${occKey}`,
            title: oldTask.title,
            completed,
            value: Number(oldTask.race_points ?? 0),
            goal: oldTask.goal,
          });
        }
        const delta = completed ? BigInt(award) : -BigInt(award);
        await adjustTaskPoints(tx, userId, delta, 'task', String(taskId));
      }
      if (onCustomWorkoutChanged && oldTask.parent_id === null) {
        const todayIso = localDateIso(now, timezone);
        if (isCustomWorkoutTitleForDay(oldTask.title, todayIso)) {
          await onCustomWorkoutChanged(oldTask, completed);
        }
      }
    } else {
      sets.push(`${key} = $${idx++}`);
      params.push(rawVal);
    }
  }

  if (sets.length > 0) {
    sets.push(`updated_at = NOW()`);
    await tx.query(`UPDATE tasks SET ${sets.join(', ')} WHERE user_id = $1 AND id = $2`, params);
  }

  const updated = await tx.queryOne<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 AND id = $2`, [userId, taskId]);
  const children = (
    await tx.query<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 AND parent_id = $2 ORDER BY id`, [userId, taskId])
  ).rows;
  return serializeTask(updated!, { sub_tasks: children.map((c) => serializeTask(c)) });
}

export async function updateAncestors(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  parentId: number | null,
  score = true,
  onCustomWorkoutChanged?: (task: DbTaskRow, completed: boolean) => Promise<void>,
): Promise<void> {
  const visited = new Set<number>();
  let curr = parentId;
  while (curr !== null && !visited.has(curr)) {
    visited.add(curr);
    const counts = await tx.queryOne<{ done: string; total: string }>(
      `SELECT COUNT(CASE WHEN completed THEN 1 END)::text AS done, COUNT(*)::text AS total
       FROM tasks WHERE user_id = $1 AND parent_id = $2`,
      [userId, curr],
    );
    const total = Number(counts?.total ?? 0);
    const done = Number(counts?.done ?? 0);
    if (!total) return;
    const nextState = computeAncestorProgress(done, total);
    const res = await updateTaskFields(
      tx,
      userId,
      timezone,
      now,
      curr,
      nextState,
      score,
      onCustomWorkoutChanged,
    );
    curr = res ? (res.parent_id as number | null) : null;
  }
}

export async function changeTask(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  taskId: number,
  data: Record<string, unknown>,
  onCustomWorkoutChanged?: (task: DbTaskRow, completed: boolean) => Promise<void>,
) {
  const existing = await tx.queryOne<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 AND id = $2`, [userId, taskId]);
  if (!existing) return null;

  const todayIso = localDateIso(now, timezone);
  if ('expected_occurrence' in data) {
    const occs = (
      await tx.query<TaskOccurrenceLike>(
        `SELECT occurrence_key, planned_day, status, completed_at, moved
         FROM task_occurrences WHERE user_id = $1 AND task_id = $2`,
        [userId, taskId],
      )
    ).rows;
    const current = computeOccurrence({ ...existing, id: Number(existing.id) }, occs, todayIso);
    if (data['expected_occurrence'] !== current.key) {
      throw new DomainError('This occurrence has changed. Reopen the planner.');
    }
  }

  const planChanges = parsePlanChanges(data, existing);
  const planKeys = Object.keys(planChanges);
  if (planKeys.length > 0) {
    const sets = planKeys.map((k, idx) => `${k} = $${idx + 3}`).join(', ');
    await tx.query(`UPDATE tasks SET ${sets}, updated_at = NOW() WHERE user_id = $1 AND id = $2`, [
      userId,
      taskId,
      ...planKeys.map((k) => planChanges[k]),
    ]);
  }

  let result = await updateTaskFields(tx, userId, timezone, now, taskId, data, true, onCustomWorkoutChanged);
  if (!result) return null;

  if (data['include_subtasks'] === true && 'completed' in data) {
    const completed = Boolean(data['completed']);
    const descendants = (
      await tx.query<{ id: number }>(
        `WITH RECURSIVE tree(id) AS (
           SELECT id FROM tasks WHERE user_id = $1 AND parent_id = $2
           UNION
           SELECT t.id FROM tasks t JOIN tree ON t.parent_id = tree.id WHERE t.user_id = $1
         ) SELECT id FROM tree`,
        [userId, taskId],
      )
    ).rows;
    for (const child of descendants) {
      await updateTaskFields(
        tx,
        userId,
        timezone,
        now,
        Number(child.id),
        { completed, progress: completed ? 100 : 0 },
        true,
      );
    }
    result = (await updateTaskFields(tx, userId, timezone, now, taskId, {}, true))!;
  }

  if ('completed' in data) {
    await updateAncestors(
      tx,
      userId,
      timezone,
      now,
      result.parent_id as number | null,
      true,
      onCustomWorkoutChanged,
    );
  }
  return result;
}

export async function deleteTaskTx(tx: QueryClient, userId: string, timezone: string, now: Date, taskId: number) {
  const row = await tx.queryOne<{ parent_id: number | null }>(
    `SELECT parent_id FROM tasks WHERE user_id = $1 AND id = $2`,
    [userId, taskId],
  );
  const parentId = row?.parent_id !== null && row?.parent_id !== undefined ? Number(row.parent_id) : null;
  if (parentId !== null) {
    await preserveCompletionPoints(tx, userId, parentId);
  }
  await tx.query(`DELETE FROM tasks WHERE user_id = $1 AND id = $2`, [userId, taskId]);
  await updateAncestors(tx, userId, timezone, now, parentId);
}

export async function addStepsTx(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  taskId: number,
  steps: string[],
): Promise<number> {
  const rows = (
    await tx.query<{ title: string }>(`SELECT title FROM tasks WHERE user_id = $1 AND parent_id = $2`, [userId, taskId])
  ).rows;
  const existing = new Set(rows.map((r) => r.title.trim().toLowerCase()));
  let added = 0;
  for (const title of steps) {
    const key = title.trim().toLowerCase();
    if (!existing.has(key)) {
      await insertTask(tx, userId, { title: title.trim(), parent_id: taskId });
      existing.add(key);
      added += 1;
    }
  }
  if (added > 0) {
    await updateAncestors(tx, userId, timezone, now, taskId);
  }
  return added;
}

export async function commitStepDraftsTx(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  taskId: number,
  requestId: string,
  steps: string[],
) {
  const fingerprint = createHash('sha256').update(JSON.stringify(steps)).digest('hex');
  const prev = await tx.queryOne<{ fingerprint: string; added: number; existing: number }>(
    `SELECT fingerprint, added, existing FROM task_step_drafts WHERE user_id = $1 AND task_id = $2 AND request_id = $3`,
    [userId, taskId, requestId],
  );
  if (prev) {
    if (prev.fingerprint !== fingerprint) {
      throw new DomainError('This draft was already saved with different steps. Start a new draft.', 409, 'CONFLICT');
    }
    return { added: Number(prev.added), existing: Number(prev.existing) };
  }
  if (!(await preserveCompletionPoints(tx, userId, taskId))) {
    throw new DomainError('Task not found.', 404, 'TASK_NOT_FOUND');
  }
  const added = await addStepsTx(tx, userId, timezone, now, taskId, steps);
  const skipped = steps.length - added;
  await tx.query(
    `INSERT INTO task_step_drafts (user_id, task_id, request_id, fingerprint, added, existing)
     VALUES ($1, $2, $3, $4, $5, $6)`,
    [userId, taskId, requestId, fingerprint, added, skipped],
  );
  return { added, existing: skipped };
}

async function fetchOccurrencesByTaskIds(
  tx: QueryClient,
  userId: string,
  taskIds: number[],
): Promise<Map<number, TaskOccurrenceLike[]>> {
  const byTask = new Map<number, TaskOccurrenceLike[]>();
  if (taskIds.length === 0) return byTask;
  const rows = (
    await tx.query<TaskOccurrenceLike & { task_id: number }>(
      `SELECT task_id, occurrence_key, planned_day, status, completed_at, moved
       FROM task_occurrences WHERE user_id = $1 AND task_id = ANY($2::bigint[])`,
      [userId, taskIds],
    )
  ).rows;
  for (const r of rows) {
    const tid = Number(r.task_id);
    const list = byTask.get(tid) ?? [];
    list.push(r);
    byTask.set(tid, list);
  }
  return byTask;
}

export async function requirePrioritySlot(tx: QueryClient, userId: string, todayIso: string): Promise<void> {
  const rows = (
    await tx.query<DbTaskRow>(
      `SELECT * FROM tasks WHERE user_id = $1 AND parent_id IS NULL AND is_priority = TRUE
       AND completed = FALSE AND schedule_paused = FALSE`,
      [userId],
    )
  ).rows;
  const occByTask = await fetchOccurrencesByTaskIds(
    tx,
    userId,
    rows.map((r) => Number(r.id)),
  );
  let occupied = 0;
  for (const row of rows) {
    const tid = Number(row.id);
    const occs = occByTask.get(tid) ?? [];
    const occ = computeOccurrence({ ...row, id: tid }, occs, todayIso);
    if (occ.status === 'open' && (!occ.day || occ.day <= todayIso)) {
      occupied += 1;
    }
  }
  if (occupied >= 4) {
    throw new DomainError('All four Priority slots are full. Move a task out of Priority first.');
  }
}

export async function describeTaskPlan(
  tx: QueryClient,
  userId: string,
  task: DbTaskRow,
  todayIso: string,
  preloadedOccs?: TaskOccurrenceLike[],
) {
  const tid = Number(task.id);
  const occs =
    preloadedOccs ??
    (
      await tx.query<TaskOccurrenceLike>(
        `SELECT occurrence_key, planned_day, status, completed_at, moved
         FROM task_occurrences WHERE user_id = $1 AND task_id = $2`,
        [userId, tid],
      )
    ).rows;
  const occurrence = computeOccurrence({ ...task, id: tid }, occs, todayIso);
  const hasHistory = Boolean(task.completed || occs.some((o) => o.status !== 'open'));
  const result: Record<string, unknown> = {
    id: tid,
    title: task.title,
    repeat_interval: task.repeat_interval,
    completed: task.completed ? 1 : 0,
    goal: task.goal,
    planned_day: task.planned_day,
    deadline: task.deadline,
    source_url: task.source_url,
    duration_minutes: task.duration_minutes !== null ? Number(task.duration_minutes) : null,
    race_points: Number(task.race_points ?? 0),
    schedule_days: (task.schedule_days || '')
      .split(',')
      .filter(Boolean)
      .map(Number),
    weekly_quota: task.weekly_quota !== null ? Number(task.weekly_quota) : null,
    schedule_paused: task.schedule_paused ? 1 : 0,
    occurrence,
    has_history: hasHistory,
  };
  if (task.repeat_interval === 'quota') {
    const weekStart = mondayOfIso(todayIso);
    const weekEnd = addDaysIso(weekStart, 7);
    const weekCount = new Set(
      occs
        .filter((o) => o.status === 'completed' && o.completed_at && o.completed_at >= weekStart && o.completed_at < weekEnd)
        .map((o) => o.completed_at!.slice(0, 10)),
    ).size;
    const doneToday = occs.some(
      (o) =>
        (o.status === 'completed' || o.status === 'extra') &&
        o.completed_at &&
        o.completed_at.slice(0, 10) === todayIso,
    );
    result['week_count'] = weekCount;
    result['can_log_extra'] =
      !task.schedule_paused && task.weekly_quota !== null && weekCount >= Number(task.weekly_quota) && !doneToday;
  }
  return result;
}

export async function getPlannerList(tx: QueryClient, userId: string, todayIso: string) {
  const tasks = (
    await tx.query<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 AND parent_id IS NULL ORDER BY id`, [userId])
  ).rows;
  const occByTask = await fetchOccurrencesByTaskIds(
    tx,
    userId,
    tasks.map((t) => Number(t.id)),
  );
  const items = [];
  for (const task of tasks) {
    items.push(await describeTaskPlan(tx, userId, task, todayIso, occByTask.get(Number(task.id)) ?? []));
  }
  return { today: todayIso, items };
}

export async function installExampleWeekTx(tx: QueryClient, userId: string, todayIso: string) {
  const row = await tx.queryOne<{ value: string }>(
    `SELECT value FROM user_settings WHERE user_id = $1 AND key = 'example_week_state'`,
    [userId],
  );
  if (row?.value === 'installed') return 0;
  if (!(await exampleWeekAvailable(tx, userId))) {
    throw new DomainError('The example week is available in a new, empty workspace.', 409, 'WORKSPACE_NOT_EMPTY');
  }
  const tomorrow = addDaysIso(todayIso, 1);
  const wd = new Date(`${todayIso}T00:00:00Z`).getUTCDay();
  const pyWd = (wd + 6) % 7;
  const finish = addDaysIso(todayIso, Math.max(2, 6 - pyWd));
  const goal = 'Share a one-page project brief';
  const examples = [
    {
      title: 'Write the purpose of the project in one sentence',
      planned_day: todayIso,
      duration_minutes: 5,
      race_points: 2,
      is_priority: true,
      goal,
    },
    {
      title: 'Spend ten minutes refining the brief',
      planned_day: tomorrow,
      duration_minutes: 10,
      race_points: 1,
      repeat_interval: 'quota',
      weekly_quota: 2,
      goal,
    },
    {
      title: 'Share the brief for feedback',
      planned_day: finish,
      deadline: finish,
      duration_minutes: 5,
      race_points: 3,
      goal,
    },
  ];
  for (const ex of examples) {
    await insertTask(tx, userId, ex);
  }
  await tx.query(
    `INSERT INTO user_settings (user_id, key, value) VALUES ($1, 'example_week_state', 'installed')
     ON CONFLICT (user_id, key) DO UPDATE SET value = 'installed', updated_at = NOW()`,
    [userId],
  );
  return examples.length;
}

export async function changeOccurrenceTx(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  taskId: number,
  key: string,
  action: string,
  dayArg?: string,
) {
  const task = await tx.queryOne<DbTaskRow>(`SELECT * FROM tasks WHERE user_id = $1 AND id = $2 AND parent_id IS NULL`, [
    userId,
    taskId,
  ]);
  if (!task) throw new DomainError('Task not found.', 404, 'TASK_NOT_FOUND');

  const todayIso = localDateIso(now, timezone);

  if (action === 'extra' || action === 'undo-extra') {
    if (key !== `extra:${todayIso}`) {
      throw new DomainError("Choose today's extra check-in.");
    }
    if (action === 'extra') {
      const desc = await describeTaskPlan(tx, userId, task, todayIso);
      if (!desc['can_log_extra']) {
        throw new DomainError('An extra check-in is available on a new day after meeting the weekly count.');
      }
      await storeOccurrence(tx, userId, taskId, task.title, key, todayIso, 'extra', localIsoTimestamp(now, timezone));
    } else {
      await tx.query(
        `DELETE FROM task_occurrences WHERE user_id = $1 AND task_id = $2 AND occurrence_key = $3 AND status = 'extra'`,
        [userId, taskId, key],
      );
    }
    return describeTaskPlan(tx, userId, task, todayIso);
  }

  if (action === 'restore') {
    const saved = await tx.queryOne<{ planned_day: string | null; moved: boolean }>(
      `SELECT planned_day, moved FROM task_occurrences
       WHERE user_id = $1 AND task_id = $2 AND occurrence_key = $3 AND status = 'skipped'`,
      [userId, taskId, key],
    );
    if (saved && (key === 'once' || (saved.planned_day || '') >= todayIso)) {
      await storeOccurrence(
        tx,
        userId,
        taskId,
        task.title,
        key,
        saved.planned_day,
        saved.moved ? 'moved' : 'open',
      );
      return describeTaskPlan(tx, userId, task, todayIso);
    }
    throw new DomainError('Only current or future skipped occurrences can be restored.');
  }

  const occs = (
    await tx.query<TaskOccurrenceLike>(
      `SELECT occurrence_key, planned_day, status, completed_at, moved
       FROM task_occurrences WHERE user_id = $1 AND task_id = $2`,
      [userId, taskId],
    )
  ).rows;
  const current = computeOccurrence({ ...task, id: Number(task.id) }, occs, todayIso);
  if (key !== current.key || current.status !== 'open' || task.schedule_paused) {
    throw new DomainError('This occurrence has changed. Reopen the planner.');
  }
  if (action === 'move') {
    const day = validateIsoPlanDate(dayArg);
    if (!day || day < todayIso) {
      throw new DomainError('Choose today or a future date.');
    }
    await storeOccurrence(tx, userId, taskId, task.title, key, day, 'moved');
  } else if (action === 'skip') {
    await storeOccurrence(tx, userId, taskId, task.title, key, current.day || todayIso, 'skipped');
  } else {
    throw new DomainError('Choose move, skip, or restore.');
  }
  return describeTaskPlan(tx, userId, task, todayIso);
}
