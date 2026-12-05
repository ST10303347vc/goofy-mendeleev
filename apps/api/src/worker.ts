import { randomUUID } from 'node:crypto';
import { pathToFileURL } from 'node:url';
import { localDateIso } from '@goofy/core';
import { AgentRuntime, WhatsAppCloudClient, type WhatsAppInboundMessage } from '@goofy/agent';
import { createDatabase, runMigrations, type Database } from '@goofy/db';
import { loadConfig, type AppConfig } from './config.js';
import { ensureDailyRollover } from './services/rollover.js';
import { processInboundWhatsAppMessage, processProactiveWhatsAppTemplate } from './services/whatsapp.js';

export interface ClaimedJob {
  id: number;
  user_id: string | null;
  queue: string;
  payload: unknown;
  attempts: number;
  max_attempts: number;
}

export interface WorkerDeps {
  config?: AppConfig;
  runtime?: AgentRuntime;
  waClient?: WhatsAppCloudClient;
}

function parsePayload<T>(raw: unknown): T {
  if (typeof raw === 'string') return JSON.parse(raw) as T;
  return (raw ?? {}) as T;
}

export async function reclaimStaleJobs(db: Database, staleMinutes = 10, now = new Date()): Promise<number> {
  const cutoffIso = new Date(now.getTime() - staleMinutes * 60_000).toISOString();
  const requeued = await db.query(
    `UPDATE jobs
     SET status = 'queued', run_at = NOW(), locked_at = NULL, last_error = 'worker_lock_timeout_requeued'
     WHERE status = 'running' AND locked_at < $1 AND attempts < max_attempts`,
    [cutoffIso],
  );
  const failed = await db.query(
    `UPDATE jobs
     SET status = 'failed', locked_at = NULL, last_error = 'worker_lock_timeout'
     WHERE status = 'running' AND locked_at < $1 AND attempts >= max_attempts`,
    [cutoffIso],
  );
  return requeued.rowCount + failed.rowCount;
}

export async function enqueueScheduledRollovers(db: Database, now = new Date()): Promise<number> {
  const users = (
    await db.query<{ id: string; timezone: string; daily_refresh_date: string | null }>(
      `SELECT u.id, u.timezone, b.daily_refresh_date
       FROM users u
       LEFT JOIN user_balances b ON b.user_id = u.id`,
    )
  ).rows;
  let queued = 0;
  for (const user of users) {
    const todayIso = localDateIso(now, user.timezone || 'UTC');
    if (!user.daily_refresh_date || user.daily_refresh_date < todayIso) {
      const res = await db.query(
        `INSERT INTO jobs (user_id, queue, payload, status, idempotency_key)
         VALUES ($1, 'daily_rollover', '{}'::jsonb, 'queued', $2)
         ON CONFLICT (idempotency_key) DO NOTHING`,
        [user.id, `rollover:${user.id}:${todayIso}`],
      );
      queued += res.rowCount;
    }
  }
  return queued;
}

export async function processNextJob(db: Database, deps: WorkerDeps = {}): Promise<boolean> {
  const claimed = await db.transaction(async (tx) => {
    const job = await tx.queryOne<ClaimedJob>(
      `SELECT id, user_id, queue, payload, attempts, max_attempts
       FROM jobs
       WHERE status = 'queued' AND run_at <= NOW()
       ORDER BY run_at ASC, id ASC
       LIMIT 1
       FOR UPDATE SKIP LOCKED`,
    );
    if (!job) return null;
    await tx.query(
      `UPDATE jobs SET status = 'running', attempts = attempts + 1, locked_at = NOW() WHERE id = $1`,
      [job.id],
    );
    return job;
  });

  if (!claimed) return false;

  const config =
    deps.config ??
    loadConfig(
      db.driver === 'pglite' && !process.env['GOOFY_DATA_DIR'] && !process.env['DATABASE_URL']
        ? { dataDir: 'memory://' }
        : {},
    );
  const runtime = deps.runtime ?? new AgentRuntime(db);
  const waClient =
    deps.waClient ??
    new WhatsAppCloudClient({
      accessToken: config.whatsappAccessToken,
      phoneNumberId: config.whatsappPhoneNumberId,
      apiVersion: config.whatsappApiVersion,
    });

  try {
    if (claimed.queue === 'daily_rollover' && claimed.user_id) {
      const user = await db.queryOne<{ timezone: string }>(`SELECT timezone FROM users WHERE id = $1`, [
        claimed.user_id,
      ]);
      if (user) {
        await ensureDailyRollover(db, claimed.user_id, user.timezone, new Date());
      }
    } else if (claimed.queue === 'whatsapp_inbound') {
      const msg = parsePayload<WhatsAppInboundMessage>(claimed.payload);
      await processInboundWhatsAppMessage({ db, config, runtime, waClient }, msg);
    } else if (claimed.queue === 'whatsapp_proactive_template' && claimed.user_id) {
      const payload = parsePayload<{ templateName?: string }>(claimed.payload);
      await processProactiveWhatsAppTemplate(
        { db, waClient },
        claimed.user_id,
        payload.templateName || 'daily_briefing_utility',
      );
    } else if (claimed.queue === 'nango_sync' && claimed.user_id) {
      const payload = parsePayload<{
        providerConfigKey?: string;
        connectionId?: string;
        model?: string;
        syncName?: string;
        modifiedAfter?: string;
      }>(claimed.payload);
      const provider = payload.providerConfigKey;
      if (provider) {
        await db.query(
          `INSERT INTO integrations (id, user_id, provider, nango_connection_id, status, metadata, last_sync_at, updated_at)
           VALUES ($1, $2, $3, $4, 'connected', $5::jsonb, NOW(), NOW())
           ON CONFLICT (user_id, provider) DO UPDATE SET
             nango_connection_id = COALESCE(EXCLUDED.nango_connection_id, integrations.nango_connection_id),
             status = 'connected',
             metadata = integrations.metadata || EXCLUDED.metadata,
             last_sync_at = NOW(),
             updated_at = NOW()`,
          [
            randomUUID(),
            claimed.user_id,
            provider,
            payload.connectionId ?? null,
            JSON.stringify({
              lastWebhookSync: {
                model: payload.model ?? null,
                syncName: payload.syncName ?? null,
                modifiedAfter: payload.modifiedAfter ?? null,
              },
            }),
          ],
        );
      }
    }

    await db.query(`UPDATE jobs SET status = 'completed', locked_at = NULL WHERE id = $1`, [claimed.id]);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    const nextAttemptCount = Number(claimed.attempts) + 1;
    const maxAttempts = Number(claimed.max_attempts || 5);
    if (nextAttemptCount >= maxAttempts) {
      await db.query(`UPDATE jobs SET status = 'failed', locked_at = NULL, last_error = $2 WHERE id = $1`, [
        claimed.id,
        message,
      ]);
    } else {
      const backoffSec = Math.min(3600, 15 * 2 ** nextAttemptCount);
      const nextRun = new Date(Date.now() + backoffSec * 1000).toISOString();
      await db.query(
        `UPDATE jobs SET status = 'queued', run_at = $2, locked_at = NULL, last_error = $3 WHERE id = $1`,
        [claimed.id, nextRun, message],
      );
    }
  }
  return true;
}

async function main() {
  const config = loadConfig();
  const db = await createDatabase({ connectionString: config.databaseUrl, dataDir: config.dataDir });
  await runMigrations(db);
  const runtime = new AgentRuntime(db);
  const waClient = new WhatsAppCloudClient({
    accessToken: config.whatsappAccessToken,
    phoneNumberId: config.whatsappPhoneNumberId,
    apiVersion: config.whatsappApiVersion,
  });
  console.log(`Worker started [${config.mode}/${db.driver}]`);

  await reclaimStaleJobs(db);
  await enqueueScheduledRollovers(db);
  let lastHousekeepingMs = Date.now();

  let stopping = false;
  process.on('SIGINT', () => {
    stopping = true;
  });
  process.on('SIGTERM', () => {
    stopping = true;
  });

  while (!stopping) {
    const nowMs = Date.now();
    if (nowMs - lastHousekeepingMs >= 60_000) {
      lastHousekeepingMs = nowMs;
      await reclaimStaleJobs(db).catch((err) => console.error('Worker reclaim error:', err));
      await enqueueScheduledRollovers(db).catch((err) => console.error('Worker rollover schedule error:', err));
    }
    const didWork = await processNextJob(db, { config, runtime, waClient });
    if (!didWork) {
      await new Promise((r) => setTimeout(r, 1500));
    }
  }
  await db.close();
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((error) => {
    console.error('Worker error:', error);
    process.exit(1);
  });
}
