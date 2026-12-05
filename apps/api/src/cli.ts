import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { localDateIso } from '@goofy/core';
import { createDatabase, runMigrations } from '@goofy/db';
import { defaultLocalDataDir } from './config.js';
import { ensureLocalUser } from './middleware/auth.js';
import { writeLockedProgressFile } from './services/balances.js';
import { ensureDailyRollover, refreshDailyStateTx } from './services/rollover.js';
import { changeTask, insertTask, listTasks } from './services/tasks.js';
import { syncCustomWorkoutCompletionTx } from './services/training.js';

interface TaskOutput {
  id: number;
  title: string;
  completed: number | boolean;
  repeat_interval: string | null;
  is_priority: number | boolean;
  sub_tasks?: TaskOutput[];
}

type ParsedCommand =
  | {
      action: 'list';
      json: boolean;
      all: boolean;
    }
  | {
      action: 'add';
      json: boolean;
      title: string;
      notes: string;
      repeat: 'daily' | 'weekly' | null;
      priority: boolean;
    }
  | {
      action: 'done';
      json: boolean;
      id: number;
    };

function usageError(message: string): never {
  console.error(`Goofy Mendeleev: ${message}`);
  process.exit(2);
}

function parseArgs(argv: string[]): ParsedCommand {
  let json = false;
  const positional: string[] = [];
  const rawArgs = [...argv];

  // Extract --json anywhere
  const filtered: string[] = [];
  for (const arg of rawArgs) {
    if (arg === '--json') {
      json = true;
    } else {
      filtered.push(arg);
    }
  }

  if (filtered[0] !== 'tasks' || !filtered[1]) {
    usageError('Usage: goofy tasks <list|add|done> ...');
  }
  const action = filtered[1];
  const rest = filtered.slice(2);

  if (action === 'list') {
    let all = false;
    for (const arg of rest) {
      if (arg === '--all') all = true;
      else usageError(`Unknown option for tasks list: ${arg}`);
    }
    return { action: 'list', json, all };
  }

  if (action === 'add') {
    let notes = '';
    let repeat: 'daily' | 'weekly' | null = null;
    let priority = false;
    for (let i = 0; i < rest.length; i++) {
      const arg = rest[i]!;
      if (arg === '--notes') {
        if (i + 1 >= rest.length) usageError('Missing value for --notes.');
        notes = rest[++i]!;
      } else if (arg.startsWith('--notes=')) {
        notes = arg.slice('--notes='.length);
      } else if (arg === '--repeat') {
        if (i + 1 >= rest.length) usageError('Missing value for --repeat.');
        const val = rest[++i]!;
        if (val !== 'daily' && val !== 'weekly') usageError('--repeat must be daily or weekly.');
        repeat = val;
      } else if (arg.startsWith('--repeat=')) {
        const val = arg.slice('--repeat='.length);
        if (val !== 'daily' && val !== 'weekly') usageError('--repeat must be daily or weekly.');
        repeat = val;
      } else if (arg === '--priority') {
        priority = true;
      } else if (arg.startsWith('-')) {
        usageError(`Unknown option for tasks add: ${arg}`);
      } else {
        positional.push(arg);
      }
    }
    const title = (positional[0] ?? '').trim();
    if (!title || positional.length > 1) {
      usageError('Provide a task title.');
    }
    return { action: 'add', json, title, notes, repeat, priority };
  }

  if (action === 'done') {
    if (rest.length !== 1) usageError('Provide a single numeric task ID.');
    const id = Number(rest[0]);
    if (!Number.isInteger(id) || id <= 0) usageError('Provide a valid task ID.');
    return { action: 'done', json, id };
  }

  usageError(`Unsupported tasks action: ${action}`);
}

interface RuntimeInfo {
  port: number;
  token?: string | null;
}

async function detectRunningServer(stateDir: string): Promise<RuntimeInfo | null> {
  const runtimePath = join(stateDir, '.runtime.json');
  if (!existsSync(runtimePath)) return null;
  let parsed: RuntimeInfo;
  try {
    parsed = JSON.parse(readFileSync(runtimePath, 'utf8')) as RuntimeInfo;
  } catch {
    return null;
  }
  if (!Number.isInteger(parsed.port) || parsed.port < 1 || parsed.port > 65535) {
    return null;
  }
  try {
    const res = await fetch(`http://127.0.0.1:${parsed.port}/healthz`, {
      signal: AbortSignal.timeout(800),
    });
    if (!res.ok) return null;
    return parsed;
  } catch {
    return null;
  }
}

async function runViaHttp(cmd: ParsedCommand, runtime: RuntimeInfo) {
  const base = `http://127.0.0.1:${runtime.port}`;
  const headers: Record<string, string> = {};
  if (runtime.token) headers['x-goofy-desktop'] = runtime.token;

  if (cmd.action === 'list') {
    const res = await fetch(`${base}/api/tasks`, { headers });
    const data = (await res.json()) as TaskOutput[] | { error?: string };
    if (!res.ok) throw new Error((data as { error?: string }).error || `Request failed (${res.status})`);
    const tasks = data as TaskOutput[];
    return cmd.all ? tasks : tasks.filter((t) => !t.completed);
  }

  if (cmd.action === 'add') {
    const res = await fetch(`${base}/api/tasks`, {
      method: 'POST',
      headers: { ...headers, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        title: cmd.title,
        description: cmd.notes,
        repeat_interval: cmd.repeat,
        is_priority: cmd.priority,
      }),
    });
    const data = (await res.json()) as TaskOutput | { error?: string };
    if (!res.ok) throw new Error((data as { error?: string }).error || `Request failed (${res.status})`);
    return data as TaskOutput;
  }

  const res = await fetch(`${base}/api/tasks/${cmd.id}`, {
    method: 'PUT',
    headers: { ...headers, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      completed: true,
      progress: 100,
      include_subtasks: true,
    }),
  });
  if (res.status === 404) {
    console.error(`Task #${cmd.id} was not found.`);
    process.exit(1);
  }
  const data = (await res.json()) as TaskOutput | { error?: string };
  if (!res.ok) throw new Error((data as { error?: string }).error || `Request failed (${res.status})`);
  return data as TaskOutput;
}

async function runDirectly(cmd: ParsedCommand, dataDir: string, stateDir: string) {
  const db = await createDatabase({ dataDir });
  try {
    await runMigrations(db);
    const user = await ensureLocalUser(db);
    const now = new Date();
    if (cmd.action === 'list') {
      const todayIso = await ensureDailyRollover(db, user.id, user.timezone, now);
      const tasks = (await db.transaction((tx) => listTasks(tx, user.id, todayIso))) as TaskOutput[];
      return cmd.all ? tasks : tasks.filter((t) => !t.completed);
    }

    const todayIso = localDateIso(now, user.timezone);
    const result = await db.transaction(async (tx) => {
      await refreshDailyStateTx(tx, user.id, todayIso);
      if (cmd.action === 'add') {
        return insertTask(tx, user.id, {
          title: cmd.title,
          description: cmd.notes,
          repeat_interval: cmd.repeat,
          is_priority: cmd.priority,
        });
      }
      const updated = await changeTask(
        tx,
        user.id,
        user.timezone,
        now,
        cmd.id,
        { completed: true, progress: 100, include_subtasks: true },
        (task, completed) => syncCustomWorkoutCompletionTx(tx, user.id, todayIso, now, task, completed),
      );
      return updated;
    });

    if (cmd.action === 'done' && !result) {
      console.error(`Task #${cmd.id} was not found.`);
      process.exit(1);
    }

    await writeLockedProgressFile(db, user.id, stateDir);
    return result as TaskOutput;
  } finally {
    await db.close();
  }
}

function showTask(task: TaskOutput, indent = '') {
  const markers = [task.completed ? 'done' : 'open'];
  if (task.repeat_interval) markers.push(task.repeat_interval);
  if (task.is_priority) markers.push('priority');
  console.log(`${indent}#${task.id} [${markers.join(', ')}] ${task.title}`);
  for (const child of task.sub_tasks ?? []) {
    showTask(child, `${indent}  `);
  }
}

async function main() {
  const cmd = parseArgs(process.argv.slice(2));
  const dataDir = resolve(process.env['GOOFY_DATA_DIR'] || defaultLocalDataDir());
  const stateDir = dirname(dataDir);

  const running = await detectRunningServer(stateDir);
  const result = running ? await runViaHttp(cmd, running) : await runDirectly(cmd, dataDir, stateDir);

  if (cmd.json) {
    console.log(JSON.stringify(result));
  } else if (cmd.action === 'list') {
    for (const task of result as TaskOutput[]) {
      showTask(task);
    }
  } else {
    const task = result as TaskOutput;
    console.log(`${cmd.action === 'add' ? 'Added' : 'Completed'} #${task.id} ${task.title}`);
  }
}

main().catch((error) => {
  console.error(`Goofy Mendeleev: ${error instanceof Error ? error.message : String(error)}`);
  process.exit(1);
});
