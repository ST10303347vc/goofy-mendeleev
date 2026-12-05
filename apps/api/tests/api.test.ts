import { createHmac } from 'node:crypto';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { createDatabase, runMigrations } from '@goofy/db';
import { loadConfig } from '../src/config.js';
import { buildApp, type AppInstance } from '../src/app.js';
import { enqueueScheduledRollovers, processNextJob, reclaimStaleJobs } from '../src/worker.js';

describe('@goofy/api production integration tests', () => {
  const cleanups: Array<() => Promise<void>> = [];

  afterEach(async () => {
    while (cleanups.length > 0) {
      await cleanups.pop()!();
    }
  });

  async function makeCloudApp(): Promise<AppInstance> {
    const inst = await buildApp({
      mode: 'cloud',
      port: 0,
      databaseUrl: undefined,
      dataDir: 'memory://',
      authSecret: 'test-cloud-auth-secret-32-chars-min',
      encryptionKey: 'test-cloud-enc-key-32-chars-minimum',
      logLevel: 'silent',
    });
    cleanups.push(() => inst.close());
    return inst;
  }

  it('serves healthz, readyz, request IDs, and static legacy frontend', async () => {
    const inst = await buildApp({
      mode: 'local',
      dataDir: 'memory://',
      logLevel: 'silent',
    });
    cleanups.push(() => inst.close());

    const health = await inst.app.inject({ method: 'GET', url: '/healthz' });
    expect(health.statusCode).toBe(200);
    expect(health.json().status).toBe('ok');
    expect(health.headers['x-request-id']).toBeTruthy();

    const ready = await inst.app.inject({ method: 'GET', url: '/readyz' });
    expect(ready.statusCode).toBe(200);
    expect(ready.json().status).toBe('ready');

    const root = await inst.app.inject({ method: 'GET', url: '/' });
    expect(root.statusCode).toBe(200);
    expect(root.body).toContain('Goofy Mendeleev');
  });

  it('enforces strict cloud auth and full multi-tenant isolation', async () => {
    const { app } = await makeCloudApp();

    const unauth = await app.inject({ method: 'GET', url: '/api/tasks' });
    expect(unauth.statusCode).toBe(401);

    const regA = await app.inject({
      method: 'POST',
      url: '/api/auth/register',
      payload: { email: 'alice@example.com', password: 'Password123!', timezone: 'America/New_York' },
    });
    expect(regA.statusCode).toBe(201);
    const tokenA = regA.json().token as string;

    const regB = await app.inject({
      method: 'POST',
      url: '/api/auth/register',
      payload: { email: 'bob@example.com', password: 'Password123!', timezone: 'Asia/Tokyo' },
    });
    expect(regB.statusCode).toBe(201);
    const tokenB = regB.json().token as string;

    const createA = await app.inject({
      method: 'POST',
      url: '/api/tasks',
      headers: { authorization: `Bearer ${tokenA}` },
      payload: { title: 'Alice secret task', is_priority: true },
    });
    expect(createA.statusCode).toBe(200);
    const taskAId = createA.json().id as number;

    const listB = await app.inject({
      method: 'GET',
      url: '/api/tasks',
      headers: { authorization: `Bearer ${tokenB}` },
    });
    expect(listB.statusCode).toBe(200);
    expect(listB.json()).toHaveLength(0);

    const tamperB = await app.inject({
      method: 'PUT',
      url: `/api/tasks/${taskAId}`,
      headers: { authorization: `Bearer ${tokenB}` },
      payload: { completed: true },
    });
    expect(tamperB.statusCode).toBe(404);
  });

  it('matches Goofy Mendeleev task, subtask, hydration, habit, race, shopping, and training rules', async () => {
    const inst = await buildApp({ mode: 'local', dataDir: 'memory://', logLevel: 'silent' });
    cleanups.push(() => inst.close());
    const { app } = inst;

    // Start a weekly race with health included
    const raceStart = await app.inject({
      method: 'POST',
      url: '/api/race/start',
      payload: { target: 10, include_health: true },
    });
    expect(raceStart.statusCode).toBe(200);
    expect(raceStart.json().status).toBe('active');
    expect(raceStart.json().target).toBe(10);

    // Standalone task earns 2 desktop points; reopening reverses 2 points
    const t1 = await app.inject({
      method: 'POST',
      url: '/api/tasks',
      payload: { title: 'Standalone', race_points: 3 },
    });
    const t1Id = t1.json().id as number;
    await app.inject({ method: 'PUT', url: `/api/tasks/${t1Id}`, payload: { completed: true } });

    let stats = (await app.inject({ method: 'GET', url: '/api/stats' })).json();
    expect(stats.task_points).toBe(2);

    let race = (await app.inject({ method: 'GET', url: '/api/race' })).json();
    expect(race.earned).toBe(3);

    await app.inject({ method: 'PUT', url: `/api/tasks/${t1Id}`, payload: { completed: false } });
    stats = (await app.inject({ method: 'GET', url: '/api/stats' })).json();
    expect(stats.task_points).toBe(0);
    race = (await app.inject({ method: 'GET', url: '/api/race' })).json();
    expect(race.earned).toBe(0);

    // Subtask scoring: step earns 1, completing parent via last step earns 1
    const parent = (await app.inject({ method: 'POST', url: '/api/tasks', payload: { title: 'Parent' } })).json();
    const step = (
      await app.inject({
        method: 'POST',
        url: '/api/tasks',
        payload: { title: 'Step 1', parent_id: parent.id },
      })
    ).json();
    await app.inject({ method: 'PUT', url: `/api/tasks/${step.id}`, payload: { completed: true } });
    stats = (await app.inject({ method: 'GET', url: '/api/stats' })).json();
    expect(stats.task_points).toBe(2); // 1 for step + 1 for completed parent

    // Step drafts idempotency
    const reqId = '11111111-1111-4111-8111-111111111111';
    const sd1 = await app.inject({
      method: 'POST',
      url: `/api/tasks/${parent.id}/steps`,
      payload: { request_id: reqId, steps: ['Extra step'] },
    });
    expect(sd1.statusCode).toBe(200);
    expect(sd1.json()).toEqual({ added: 1, existing: 0 });
    const sd2 = await app.inject({
      method: 'POST',
      url: `/api/tasks/${parent.id}/steps`,
      payload: { request_id: reqId, steps: ['Extra step'] },
    });
    expect(sd2.statusCode).toBe(200);
    expect(sd2.json()).toEqual({ added: 1, existing: 0 });

    // Water 150ml taps -> 10 taps = 1 bottle = +1 point + 1 race point
    for (let i = 0; i < 10; i++) {
      await app.inject({ method: 'POST', url: '/api/water/tap' });
    }
    const water = (await app.inject({ method: 'GET', url: '/api/water/today' })).json();
    expect(water.total_ml).toBe(1500);
    expect(water.count).toBe(1);
    expect(water.tier).toBe('Minimum');

    // Habits: Build check-in & Quit lapse
    const buildHabit = (
      await app.inject({ method: 'POST', url: '/api/habits', payload: { title: 'Stretch', kind: 'build' } })
    ).json();
    const checked = (
      await app.inject({ method: 'PUT', url: `/api/habits/${buildHabit.id}/check-in`, payload: { checked: true } })
    ).json();
    expect(checked.streak).toBe(1);
    expect(checked.checked_today).toBe(true);

    const quitHabit = (
      await app.inject({ method: 'POST', url: '/api/habits', payload: { title: 'Alcohol-free', kind: 'quit' } })
    ).json();
    const lapsed = (await app.inject({ method: 'POST', url: `/api/habits/${quitHabit.id}/fumble` })).json();
    expect(lapsed.lapsed_today).toBe(true);
    expect(lapsed.streak).toBe(0);

    // Shopping spend & restore
    // Adding 'Extra step' reopened parent (reversing 2 pts -> 0) and 10 water taps added 1 pt -> balance is 1
    await app.inject({ method: 'POST', url: '/api/shopping', payload: { name: 'Coffee', level: 1 } });
    const items = (await app.inject({ method: 'GET', url: '/api/shopping' })).json();
    const itemId = items[0].id as number;
    const tooExpensive = await app.inject({ method: 'POST', url: `/api/shopping/${itemId}/complete` });
    expect(tooExpensive.statusCode).toBe(400);
    expect(tooExpensive.json().error).toBe('Not enough points');

    // Complete 'Extra step' -> re-completes parent (+1 step +1 parent -> balance = 3)
    const tasksAfterStep = (await app.inject({ method: 'GET', url: '/api/tasks' })).json();
    const parentRow = tasksAfterStep.find((t: any) => t.id === parent.id);
    const extraStep = parentRow.sub_tasks.find((s: any) => s.title === 'Extra step');
    await app.inject({ method: 'PUT', url: `/api/tasks/${extraStep.id}`, payload: { completed: true } });
    stats = (await app.inject({ method: 'GET', url: '/api/stats' })).json();
    expect(stats.task_points).toBe(3);

    const bought = await app.inject({ method: 'POST', url: `/api/shopping/${itemId}/complete` });
    expect(bought.statusCode).toBe(200);
    stats = (await app.inject({ method: 'GET', url: '/api/stats' })).json();
    expect(stats.task_points).toBe(1);

    const restored = await app.inject({ method: 'POST', url: `/api/shopping/${itemId}/restore` });
    expect(restored.statusCode).toBe(200);
    stats = (await app.inject({ method: 'GET', url: '/api/stats' })).json();
    expect(stats.task_points).toBe(3);

    // Bodyweight + workout log + briefing + ICS import
    const dash = (await app.inject({ method: 'GET', url: '/api/dashboard' })).json();
    const todayIso = dash.training.day as string;
    const bw = await app.inject({
      method: 'PUT',
      url: `/api/health/bodyweight/${todayIso}`,
      payload: { kg: 64.2, condition: 'morning', measured_time: '07:00' },
    });
    expect(bw.statusCode).toBe(200);

    const workoutId = '22222222-2222-4222-8222-222222222222';
    const wLog = await app.inject({
      method: 'PUT',
      url: `/api/training/${todayIso}/workouts/${workoutId}`,
      payload: { status: 'completed', exercise_id: 'easy-run', minutes: 20, tracking: { distance_km: 3.2 } },
    });
    expect(wLog.statusCode).toBe(200);

    const brief = await app.inject({ method: 'GET', url: '/api/health/briefing?voice=archivist' });
    expect(brief.statusCode).toBe(200);
    expect(brief.json().transcript).toContain('Easy run');

    const ics = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'BEGIN:VEVENT',
      `DTSTART:${todayIso.replace(/-/g, '')}T100000`,
      `DTEND:${todayIso.replace(/-/g, '')}T110000`,
      'SUMMARY:Meeting',
      'END:VEVENT',
      'END:VCALENDAR',
    ].join('\r\n');
    const cal = await app.inject({
      method: 'POST',
      url: '/api/imports/calendar',
      payload: { calendar: ics },
    });
    expect(cal.statusCode).toBe(200);
    expect(Array.isArray(cal.json().slots)).toBe(true);
  });

  it('persists agent drafts across simulated server restarts and processes queued worker jobs', async () => {
    const db = await createDatabase({ dataDir: 'memory://' });
    cleanups.push(() => db.close());
    await runMigrations(db);

    const inst1 = await buildApp({ mode: 'local', dataDir: 'memory://', logLevel: 'silent' }, db);
    const userRes = await inst1.app.inject({ method: 'GET', url: '/api/auth/me' });
    const userId = userRes.json().user.id as string;

    const draft = await inst1.runtime.createPreviewDraft({
      userId,
      actionType: 'create_task',
      payload: { action: 'create_task', title: 'Survives restart', steps: ['Step A'], priority: true },
    });
    await inst1.app.close();

    // Start fresh App instance 2 pointing at same DB
    const inst2 = await buildApp({ mode: 'local', dataDir: 'memory://', logLevel: 'silent' }, db);
    const applyRes = await inst2.app.inject({
      method: 'POST',
      url: '/api/assistant/apply',
      payload: { draft_id: draft.id, idempotency_key: 'idem-restart-1' },
    });
    expect(applyRes.statusCode).toBe(200);
    expect(applyRes.json().message).toBe('Added Survives restart with 1 step.');

    const tasks = (await inst2.app.inject({ method: 'GET', url: '/api/tasks' })).json();
    expect(tasks.some((t: any) => t.title === 'Survives restart' && t.is_priority === 1)).toBe(true);

    // Queue and process a background job
    await db.query(
      `INSERT INTO jobs (user_id, queue, payload, status, idempotency_key)
       VALUES ($1, 'daily_rollover', '{}'::jsonb, 'queued', 'test-job-1')`,
      [userId],
    );
    const worked = await processNextJob(db, { config: inst2.config });
    expect(worked).toBe(true);
    const job = await db.queryOne<{ status: string }>(`SELECT status FROM jobs WHERE idempotency_key = 'test-job-1'`);
    expect(job?.status).toBe('completed');

    await inst2.app.close();
  });

  it('enforces cloud config guard, CSRF protection, desktop boot cookie, Assistant UI contracts, Nango raw HMAC + worker recovery, and local backup/restore', async () => {
    const prevDbUrl = process.env['DATABASE_URL'];
    delete process.env['DATABASE_URL'];
    try {
      expect(() =>
        loadConfig({
          mode: 'cloud',
          databaseUrl: undefined,
          authSecret: 'cloud-auth-secret-32-chars-minimum!',
          encryptionKey: 'cloud-enc-secret-32-chars-minimum!!',
        }),
      ).toThrow(/requires DATABASE_URL/i);
    } finally {
      if (prevDbUrl !== undefined) process.env['DATABASE_URL'] = prevDbUrl;
    }

    // 1. Cloud CSRF + /api/auth/session + cookieSecure=false test
    const cloud = await buildApp({
      mode: 'cloud',
      port: 0,
      databaseUrl: undefined,
      dataDir: 'memory://',
      cookieSecure: false,
      authSecret: 'test-cloud-auth-secret-32-chars-min',
      encryptionKey: 'test-cloud-enc-key-32-chars-minimum',
      corsOrigins: ['http://127.0.0.1:8080'],
      logLevel: 'silent',
    });
    cleanups.push(() => cloud.close());

    const sessBefore = await cloud.app.inject({ method: 'GET', url: '/api/auth/session' });
    expect(sessBefore.statusCode).toBe(200);
    expect(sessBefore.json()).toEqual({ mode: 'cloud', authenticated: false, user: null });

    const reg = await cloud.app.inject({
      method: 'POST',
      url: '/api/auth/register',
      payload: { email: 'sec@example.com', password: 'Password123!' },
    });
    expect(reg.statusCode).toBe(201);
    const cookieHeader = `goofy_session=${reg.cookies.find((c) => c.name === 'goofy_session')!.value}`;

    const csrfBlocked = await cloud.app.inject({
      method: 'POST',
      url: '/api/tasks',
      headers: { cookie: cookieHeader, origin: 'https://evil.example', 'sec-fetch-site': 'cross-site' },
      payload: { title: 'Blocked' },
    });
    expect(csrfBlocked.statusCode).toBe(403);

    const sameOriginOk = await cloud.app.inject({
      method: 'POST',
      url: '/api/tasks',
      headers: { cookie: cookieHeader, host: '127.0.0.1:8080', origin: 'http://127.0.0.1:8080', 'sec-fetch-site': 'same-origin' },
      payload: { title: 'Allowed' },
    });
    expect(sameOriginOk.statusCode).toBe(200);

    // 2. Desktop token + /desktop/boot cookie bootstrap
    const desktopInst = await buildApp({
      mode: 'local',
      dataDir: 'memory://',
      desktopAccessToken: 'desk-secret-token-value',
      cookieSecure: false,
      logLevel: 'silent',
    });
    cleanups.push(() => desktopInst.close());

    expect((await desktopInst.app.inject({ method: 'GET', url: '/readyz' })).statusCode).toBe(200);
    expect((await desktopInst.app.inject({ method: 'GET', url: '/api/tasks' })).statusCode).toBe(403);
    expect((await desktopInst.app.inject({ method: 'GET', url: '/desktop/boot?token=wrong' })).statusCode).toBe(403);

    const bootOk = await desktopInst.app.inject({ method: 'GET', url: '/desktop/boot?token=desk-secret-token-value' });
    expect(bootOk.statusCode).toBe(302);
    const deskCookie = bootOk.cookies.find((c) => c.name === 'goofy_desktop')!.value;
    expect(
      (await desktopInst.app.inject({ method: 'GET', url: '/api/tasks', headers: { cookie: `goofy_desktop=${deskCookie}` } })).statusCode,
    ).toBe(200);

    // 3. Assistant UI contract (object providers map, mode:'any' + prompt, edits on apply) + Nango raw HMAC + Worker recovery
    const nangoSecret = 'nango-webhook-secret';
    const localTemp = mkdtempSync(join(tmpdir(), 'goofy-backup-test-'));
    cleanups.push(async () => {
      rmSync(localTemp, { recursive: true, force: true });
    });

    const appInst = await buildApp({
      mode: 'local',
      dataDir: join(localTemp, 'pgdata'),
      nangoSecretKey: nangoSecret,
      logLevel: 'silent',
    });
    cleanups.push(() => appInst.close());

    const provPut = await appInst.app.inject({
      method: 'PUT',
      url: '/api/assistant/providers',
      payload: { provider: 'deepseek', key: 'sk-test-valid-12345678' },
    });
    expect(provPut.statusCode).toBe(200);
    expect(Array.isArray(provPut.json().providers)).toBe(false);
    expect(provPut.json().providers.deepseek.configured).toBe(true);
    expect(provPut.json().providers.claude.configured).toBe(false);

    const origFetch = globalThis.fetch;
    vi.stubGlobal('fetch', async () =>
      new Response(
        JSON.stringify({
          choices: [
            {
              finish_reason: 'stop',
              message: {
                content: JSON.stringify({
                  action: 'create_task',
                  title: 'AI draft title',
                  steps: ['Draft step'],
                  priority: false,
                }),
              },
            },
          ],
        }),
        { status: 200 },
      ),
    );
    try {
      const prevRes = await appInst.app.inject({
        method: 'POST',
        url: '/api/assistant/preview',
        payload: { provider: 'deepseek', mode: 'any', prompt: 'Add task AI draft title' },
      });
      expect(prevRes.statusCode).toBe(200);
      const prevJson = prevRes.json();
      expect(prevJson.id).toBeTruthy();
      expect(prevJson.draft.action).toBe('create_task');

      const applyRes = await appInst.app.inject({
        method: 'POST',
        url: '/api/assistant/apply',
        payload: { id: prevJson.id, edits: { title: 'User Edited Title', priority: true, steps: ['Edited step'] } },
      });
      expect(applyRes.statusCode).toBe(200);
      expect(applyRes.json().message).toContain('User Edited Title');
      const tasks = (await appInst.app.inject({ method: 'GET', url: '/api/tasks' })).json();
      expect(tasks.some((t: any) => t.title === 'User Edited Title' && t.is_priority === 1)).toBe(true);
    } finally {
      vi.stubGlobal('fetch', origFetch);
    }

    // Backup & restore round-trip
    const backupRes = await appInst.app.inject({ method: 'POST', url: '/api/workspace/backups', payload: {} });
    expect(backupRes.statusCode).toBe(201);
    const backupName = backupRes.json().name as string;
    const wsRes = await appInst.app.inject({ method: 'GET', url: '/api/workspace' });
    expect(wsRes.json().backups).toContain(backupName);

    const addedExtra = await appInst.app.inject({ method: 'POST', url: '/api/tasks', payload: { title: 'After backup' } });
    expect(addedExtra.statusCode).toBe(200);
    const restoreRes = await appInst.app.inject({
      method: 'POST',
      url: '/api/workspace/restore',
      payload: { name: backupName, confirm: true },
    });
    expect(restoreRes.statusCode).toBe(200);
    const restoredTasks = (await appInst.app.inject({ method: 'GET', url: '/api/tasks' })).json();
    expect(restoredTasks.some((t: any) => t.title === 'User Edited Title')).toBe(true);
    expect(restoredTasks.some((t: any) => t.title === 'After backup')).toBe(false);

    // Nango non-canonical JSON raw-body HMAC + worker sync + stale job recovery + scheduled rollovers
    const me = (await appInst.app.inject({ method: 'GET', url: '/api/auth/me' })).json().user;
    const rawNango = `{  "providerConfigKey": "todoist", "connectionId": "conn-1", "endUser": { "endUserId": "${me.id}" } }`;
    const nangoSig = createHmac('sha256', nangoSecret).update(rawNango, 'utf8').digest('hex');
    const hookRes = await appInst.app.inject({
      method: 'POST',
      url: '/v1/webhooks/nango',
      headers: { 'content-type': 'application/json', 'x-nango-signature': nangoSig },
      payload: rawNango,
    });
    expect(hookRes.statusCode).toBe(200);
    expect(await processNextJob(appInst.db, { config: appInst.config })).toBe(true);
    const integ = await appInst.db.queryOne<{ status: string; nango_connection_id: string }>(
      `SELECT status, nango_connection_id FROM integrations WHERE user_id = $1 AND provider = 'todoist'`,
      [me.id],
    );
    expect(integ).toEqual({ status: 'connected', nango_connection_id: 'conn-1' });

    await appInst.db.query(
      `INSERT INTO jobs (user_id, queue, payload, status, attempts, locked_at, idempotency_key)
       VALUES ($1, 'daily_rollover', '{}'::jsonb, 'running', 1, NOW() - INTERVAL '20 minutes', 'stale-1')`,
      [me.id],
    );
    expect(await reclaimStaleJobs(appInst.db, 10)).toBe(1);
    const staleJob = await appInst.db.queryOne<{ status: string }>(`SELECT status FROM jobs WHERE idempotency_key = 'stale-1'`);
    expect(staleJob?.status).toBe('queued');
    expect(await enqueueScheduledRollovers(appInst.db, new Date(Date.now() + 2 * 86_400_000))).toBeGreaterThanOrEqual(1);
  });

  it('serves muscle atlas assets, sets blob media CSP, reports normalized diagnostics, and syncs locked-progress.json', async () => {
    const localTemp = mkdtempSync(join(tmpdir(), 'goofy-mac-parity-test-'));
    cleanups.push(async () => {
      rmSync(localTemp, { recursive: true, force: true });
    });

    const appInst = await buildApp({
      mode: 'local',
      port: 0,
      dataDir: join(localTemp, 'pgdata'),
      logLevel: 'silent',
    });
    cleanups.push(() => appInst.close());

    const indexRes = await appInst.app.inject({ method: 'GET', url: '/' });
    expect(indexRes.statusCode).toBe(200);
    expect(indexRes.headers['content-security-policy']).toContain("media-src 'self' blob:");
    expect(indexRes.headers['content-security-policy']).not.toContain('upgrade-insecure-requests');
    expect(indexRes.headers['strict-transport-security']).toBeUndefined();
    expect(indexRes.body).toContain('body-map.js');
    expect(indexRes.body).toContain('health-journal.js');

    const cloudInst = await makeCloudApp();
    const cloudHealth = await cloudInst.app.inject({ method: 'GET', url: '/healthz' });
    expect(cloudHealth.statusCode).toBe(200);
    expect(cloudHealth.headers['content-security-policy']).toContain('upgrade-insecure-requests');

    const mapJsRes = await appInst.app.inject({ method: 'GET', url: '/body-map.js' });
    expect(mapJsRes.statusCode).toBe(200);
    expect(mapJsRes.body).toContain('HealthBodyMap');
    expect(mapJsRes.body).toContain("name: 'Front'");
    expect(mapJsRes.body).toContain("name: 'Back'");

    const mapCssRes = await appInst.app.inject({ method: 'GET', url: '/body-map.css' });
    expect(mapCssRes.statusCode).toBe(200);
    expect(mapCssRes.body).toContain('.muscle-atlas');

    const diagRes = await appInst.app.inject({ method: 'GET', url: '/api/workspace/diagnostics' });
    expect(diagRes.statusCode).toBe(200);
    const expectedSystem = process.platform === 'darwin' ? 'macOS' : process.platform === 'win32' ? 'Windows' : process.platform;
    expect(diagRes.json().system).toBe(expectedSystem);

    const addTaskRes = await appInst.app.inject({ method: 'POST', url: '/api/tasks', payload: { title: 'Locked progress task' } });
    expect(addTaskRes.statusCode).toBe(200);
    const taskId = addTaskRes.json().id;
    const doneRes = await appInst.app.inject({
      method: 'PUT',
      url: `/api/tasks/${taskId}`,
      payload: { completed: true, progress: 100, include_subtasks: true },
    });
    expect(doneRes.statusCode).toBe(200);

    await appInst.syncLockedProgress();
    const lockedPath = join(localTemp, 'locked-progress.json');
    expect(existsSync(lockedPath)).toBe(true);
    const lockedJson = JSON.parse(readFileSync(lockedPath, 'utf8'));
    expect(lockedJson.task_points).toBe(2);
    expect(lockedJson.task_points_text).toBe('2');
  });
});
