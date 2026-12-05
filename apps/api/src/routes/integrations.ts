import { createHash, randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import type { FastifyInstance, FastifyRequest } from 'fastify';
import { DomainError, localDateIso } from '@goofy/core';
import { NangoAdapter, verifyNangoWebhookSignature } from '@goofy/agent';
import type { Database } from '@goofy/db';
import type { AppConfig } from '../config.js';
import { requireUser } from '../middleware/auth.js';
import { refreshDailyStateTx } from '../services/rollover.js';
import { changeTask } from '../services/tasks.js';
import {
  exportUserSnapshot,
  parseIcsOpenSlots,
  restoreUserSnapshot,
  verifyUserSnapshot,
} from '../services/workspace.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SAFE_BACKUP_NAME_RE = /^[A-Za-z0-9._-]+\.json$/;

function localBackupsDir(config: AppConfig): string | null {
  if (config.mode !== 'local' || !config.dataDir || config.dataDir === 'memory://') {
    return null;
  }
  return join(dirname(resolve(config.dataDir)), 'backups');
}

function listBackupFiles(dir: string | null): string[] {
  if (!dir || !existsSync(dir)) return [];
  return readdirSync(dir)
    .filter((f) => SAFE_BACKUP_NAME_RE.test(f))
    .sort((a, b) => b.localeCompare(a));
}

export function registerIntegrationRoutes(app: FastifyInstance, db: Database, config: AppConfig) {
  const nango = new NangoAdapter({ secretKey: config.nangoSecretKey, baseUrl: config.nangoBaseUrl });

  // --- Legacy System & Hello endpoints ---
  app.get('/api/windows-health', async () => ({
    available: false,
    disk: null,
    memory: null,
    cpu: null,
  }));

  app.get('/api/hello/status', async () => ({
    supported: false,
    enrolled: false,
    enabled: false,
    unlocked: true,
    local_origin: null,
  }));

  // --- Legacy Accounts (Nango-ready status) ---
  app.get('/api/accounts', async (request) => {
    const user = requireUser(request);
    const rows = (
      await db.query<{ provider: string; status: string; metadata: unknown; last_sync_at: string | null }>(
        `SELECT provider, status, metadata, last_sync_at FROM integrations WHERE user_id = $1`,
        [user.id],
      )
    ).rows;
    const byProv = new Map(rows.map((r) => [r.provider, r]));
    const buildInfo = (name: string) => {
      const row = byProv.get(name);
      const meta = (typeof row?.metadata === 'string' ? JSON.parse(row.metadata) : row?.metadata) as
        | Record<string, unknown>
        | undefined;
      return {
        configured: nango.configured,
        connected: row?.status === 'connected',
        pending: false,
        project: meta?.['project'] ?? null,
        last_sync: row?.last_sync_at ?? null,
        error: null,
      };
    };
    return { todoist: buildInfo('todoist'), google: buildInfo('google') };
  });

  app.post('/api/accounts/:name/:action', async (request) => {
    const user = requireUser(request);
    const { name, action } = request.params as { name: string; action: string };
    if (action === 'disconnect') {
      await db.query(`DELETE FROM integrations WHERE user_id = $1 AND provider = $2`, [user.id, name]);
      return { disconnected: true };
    }
    if (!nango.configured) {
      throw new DomainError('Configure NANGO_SECRET_KEY on the server to connect external accounts.', 503);
    }
    const session = await nango.createConnectSession({
      endUserId: user.id,
      endUserEmail: user.email,
      allowedIntegrations: [name],
    });
    return { connect_session_token: session.token, expires_at: session.expires_at };
  });

  // --- Local Imports (ICS + Todoist JSON) ---
  app.post('/api/imports/calendar', async (request) => {
    const user = requireUser(request);
    const body = request.body as { calendar?: string } | null;
    if (!body || typeof body.calendar !== 'string') {
      throw new DomainError('Choose an .ics calendar file.');
    }
    try {
      return { slots: parseIcsOpenSlots(body.calendar, user.timezone, new Date()) };
    } catch {
      throw new DomainError('This calendar could not be read. Choose a valid .ics file.');
    }
  });

  app.post('/api/imports/todoist/forget', async (request) => {
    const user = requireUser(request);
    const body = request.body as { confirm?: boolean } | null;
    if (body?.confirm !== true) throw new DomainError('Confirm removal of imported source details.');
    return db.transaction(async (tx) => {
      const linked = (
        await tx.query<{ external_id: string; completed_at: string }>(
          `SELECT external_id, completed_at FROM imported_completions WHERE user_id = $1`,
          [user.id],
        )
      ).rows;
      for (const row of linked) {
        const fp = createHash('sha256').update(JSON.stringify([row.external_id, row.completed_at])).digest('hex');
        await tx.query(`INSERT INTO forgotten_imports (user_id, fingerprint) VALUES ($1, $2) ON CONFLICT DO NOTHING`, [
          user.id,
          fp,
        ]);
      }
      const del = await tx.query(`DELETE FROM imported_completions WHERE user_id = $1`, [user.id]);
      return { removed: del.rowCount };
    });
  });

  app.post('/api/imports/todoist/preview', async (request) => {
    const user = requireUser(request);
    const body = request.body as { items?: Array<Record<string, unknown>> } | null;
    if (!body || !Array.isArray(body.items)) {
      throw new DomainError('Choose a Todoist completed-tasks API JSON file containing items.');
    }
    const todayIso = localDateIso(new Date(), user.timezone);
    const used = new Set(
      (
        await db.query<{ external_id: string; completed_at: string }>(
          `SELECT external_id, completed_at FROM imported_completions WHERE user_id = $1`,
          [user.id],
        )
      ).rows.map((r) => `${r.external_id}|${r.completed_at}`),
    );
    const forgotten = new Set(
      (
        await db.query<{ fingerprint: string }>(`SELECT fingerprint FROM forgotten_imports WHERE user_id = $1`, [user.id])
      ).rows.map((r) => r.fingerprint),
    );
    const items = body.items.map((item) => {
      const id = String(item['id'] || '');
      const stamp = String(item['completed_at'] || '');
      const content = String(item['content'] || '');
      if (!id || !stamp || !content) throw new DomainError('Each completion needs a Todoist id, completed_at, and content.');
      const utc = new Date(stamp).toISOString();
      const fp = createHash('sha256').update(JSON.stringify([id, utc])).digest('hex');
      return {
        id,
        content,
        completed_at: utc,
        day: localDateIso(new Date(utc), user.timezone),
        project: String(item['project_id'] || ''),
        linked: used.has(`${id}|${utc}`) || forgotten.has(fp),
      };
    });
    return { items, today: todayIso };
  });

  app.post('/api/imports/todoist/link', async (request) => {
    const user = requireUser(request);
    const body = request.body as { task_id?: number; occurrence?: string; item?: Record<string, unknown> } | null;
    if (!body || typeof body.task_id !== 'number' || typeof body.occurrence !== 'string' || !body.item) {
      throw new DomainError('Select a local task occurrence.');
    }
    const taskId = body.task_id;
    const occurrence = body.occurrence;
    const id = String(body.item['id'] || '');
    const stamp = String(body.item['completed_at'] || '');
    if (!id || !stamp) throw new DomainError('Invalid Todoist completion record.');
    const utc = new Date(stamp).toISOString();
    const fp = createHash('sha256').update(JSON.stringify([id, utc])).digest('hex');
    const now = new Date();
    const todayIso = localDateIso(now, user.timezone);

    await db.transaction(async (tx) => {
      const fg = await tx.queryOne(
        `SELECT 1 FROM forgotten_imports WHERE user_id = $1 AND fingerprint = $2`,
        [user.id, fp],
      );
      if (fg) throw new DomainError('This completion was already used and its source details were removed.', 409);

      const prior = await tx.queryOne<{ task_id: number; occurrence: string }>(
        `SELECT task_id, occurrence FROM imported_completions WHERE user_id = $1 AND external_id = $2 AND completed_at = $3`,
        [user.id, id, utc],
      );
      if (prior) {
        if (Number(prior.task_id) === taskId && prior.occurrence === occurrence) return;
        throw new DomainError('This completion is already linked to another occurrence.', 409);
      }

      await refreshDailyStateTx(tx, user.id, todayIso);
      const updated = await changeTask(tx, user.id, user.timezone, now, taskId, {
        completed: true,
        progress: 100,
        include_subtasks: true,
        expected_occurrence: occurrence,
      });
      if (!updated) throw new DomainError('Choose an existing top-level task.', 404);
      await tx.query(
        `INSERT INTO imported_completions (user_id, external_id, completed_at, task_id, occurrence)
         VALUES ($1, $2, $3, $4, $5)`,
        [user.id, id, utc, taskId, occurrence],
      );
    });
    return { linked: true };
  });

  // --- Workspace & Backups ---
  app.get('/api/workspace/diagnostics', async () => ({
    version: '2.0.0-prod',
    system: process.platform === 'darwin' ? 'macOS' : process.platform === 'win32' ? 'Windows' : process.platform,
    sqlite: db.driver,
    database: db.driver,
    integrity: 'ok',
  }));

  app.get('/api/workspace', async (request) => {
    const user = requireUser(request);
    const importRow = await db.queryOne<{ count: string }>(
      `SELECT COUNT(*)::text AS count FROM imported_completions WHERE user_id = $1`,
      [user.id],
    );
    const exRow = await db.queryOne<{ value: string }>(
      `SELECT value FROM user_settings WHERE user_id = $1 AND key = 'example_training_plan'`,
      [user.id],
    );
    const dir = localBackupsDir(config);
    return {
      data_path: config.mode === 'local' ? config.dataDir || 'postgresql' : 'postgresql-cloud',
      backup_folder: dir ?? 'cloud-snapshot',
      backups: listBackupFiles(dir),
      example_training_plan: exRow?.value === '1',
      import_count: Number(importRow?.count ?? 0),
    };
  });

  app.put('/api/workspace/example-plan', async (request) => {
    const user = requireUser(request);
    const body = request.body as { enabled?: boolean } | null;
    if (!body || typeof body.enabled !== 'boolean') {
      throw new DomainError('Choose whether to show the example routine.');
    }
    await db.query(
      `INSERT INTO user_settings (user_id, key, value) VALUES ($1, 'example_training_plan', $2)
       ON CONFLICT (user_id, key) DO UPDATE SET value = EXCLUDED.value, updated_at = NOW()`,
      [user.id, body.enabled ? '1' : '0'],
    );
    return { enabled: body.enabled };
  });

  app.post('/api/workspace/backups', async (request, reply) => {
    const user = requireUser(request);
    const snapshot = await db.transaction((tx) => exportUserSnapshot(tx, user.id));
    const dir = localBackupsDir(config);
    if (dir) {
      mkdirSync(dir, { recursive: true });
      const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\..+/, '').replace('T', '-');
      const name = `goofy-backup-${stamp}.json`;
      const fullPath = join(dir, name);
      writeFileSync(fullPath, JSON.stringify(snapshot, null, 2), 'utf8');
      return reply.code(201).send({ name, path: fullPath, snapshot });
    }
    return reply.code(201).send({ name: 'goofy-snapshot.json', path: 'cloud-snapshot', snapshot });
  });

  app.post('/api/workspace/restore', async (request) => {
    const user = requireUser(request);
    const dir = localBackupsDir(config);
    if (config.mode !== 'local' || !dir) {
      throw new DomainError(
        'Direct workspace replacement is disabled in hosted/multi-tenant API; use the CLI importer for SQLite restoration.',
        400,
      );
    }
    const body = request.body as { confirm?: boolean; backup?: unknown; name?: string } | null;
    if (body?.confirm !== true) {
      throw new DomainError('Confirm workspace restore before proceeding.');
    }

    let rawSnapshot = body.backup;
    if (rawSnapshot === undefined) {
      const name = typeof body.name === 'string' ? body.name.trim() : '';
      if (!SAFE_BACKUP_NAME_RE.test(name)) {
        throw new DomainError('Choose a saved backup file.');
      }
      const target = join(dir, name);
      if (!existsSync(target)) {
        throw new DomainError('Backup file not found.', 404);
      }
      rawSnapshot = JSON.parse(readFileSync(target, 'utf8'));
    }

    let verified: ReturnType<typeof verifyUserSnapshot>;
    try {
      verified = verifyUserSnapshot(rawSnapshot);
    } catch (err) {
      throw new DomainError(err instanceof Error ? err.message : 'Invalid backup file.');
    }

    const recovery = await db.transaction((tx) => exportUserSnapshot(tx, user.id));
    mkdirSync(dir, { recursive: true });
    const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\..+/, '').replace('T', '-');
    writeFileSync(join(dir, `goofy-recovery-${stamp}.json`), JSON.stringify(recovery, null, 2), 'utf8');

    await db.transaction((tx) => restoreUserSnapshot(tx, user.id, verified));
    return { restored: true };
  });

  // --- Nango & WhatsApp Cloud API Ready Hooks ---
  app.post('/v1/integrations/nango/session', async (request) => {
    const user = requireUser(request);
    const body = (request.body as { integrations?: string[] } | null) ?? {};
    const allowed = Array.isArray(body.integrations) && body.integrations.length > 0
      ? body.integrations
      : ['google-calendar', 'todoist'];
    return nango.createConnectSession({
      endUserId: user.id,
      endUserEmail: user.email,
      allowedIntegrations: allowed,
    });
  });

  // Encapsulated webhook plugin preserves exact wire Buffer for Nango HMAC verification.
  app.register(async function nangoWebhookPlugin(scoped) {
    scoped.addContentTypeParser('application/json', { parseAs: 'buffer' }, (req: FastifyRequest, body: Buffer, done) => {
      req.rawBody = body;
      try {
        done(null, body.length > 0 ? JSON.parse(body.toString('utf8')) : {});
      } catch (err) {
        done(err as Error, undefined);
      }
    });

    scoped.post('/v1/webhooks/nango', async (request, reply) => {
      if (!config.nangoSecretKey) {
        return reply.code(503).send({ error: 'Nango is not configured.' });
      }
      const sig = request.headers['x-nango-signature'] as string | undefined;
      const raw = request.rawBody ?? Buffer.from(JSON.stringify(request.body ?? {}), 'utf8');
      if (!verifyNangoWebhookSignature(raw, sig, config.nangoSecretKey)) {
        return reply.code(401).send({ error: 'Invalid Nango webhook signature.' });
      }
      const payload = (request.body ?? {}) as {
        endUser?: { endUserId?: string };
        connectionId?: string;
        providerConfigKey?: string;
      };
      const rawUserId = payload.endUser?.endUserId;
      const userId = typeof rawUserId === 'string' && UUID_RE.test(rawUserId) ? rawUserId : null;
      await db.query(
        `INSERT INTO jobs (user_id, queue, payload, status, idempotency_key)
         VALUES ($1, 'nango_sync', $2::jsonb, 'queued', $3)
         ON CONFLICT (idempotency_key) DO NOTHING`,
        [
          userId,
          JSON.stringify(payload),
          `nango:${payload.providerConfigKey || ''}:${payload.connectionId || randomUUID()}`,
        ],
      );
      return { accepted: true };
    });
  });
}
