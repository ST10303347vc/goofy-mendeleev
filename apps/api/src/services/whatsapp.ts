import { randomInt, randomUUID } from 'node:crypto';
import { DomainError, localDateIso, TAP_ML } from '@goofy/core';
import {
  AgentRuntime,
  isServiceWindowOpen,
  maskPhoneE164,
  normalizeE164,
  WHATSAPP_TASK_SCOPED_SYSTEM_PROMPT,
  type WhatsAppCloudClient,
  type WhatsAppInboundMessage,
} from '@goofy/agent';
import { hashToken, type Database, type QueryClient } from '@goofy/db';
import type { AppConfig } from '../config.js';
import { createDraftExecutor, createReadToolRunner, resolvePreferredProvider } from './agent-actions.js';
import { readStats } from './balances.js';
import { logWaterTx, readWater } from './hydration.js';
import { getRaceTotals } from './progression.js';
import { ensureDailyRollover } from './rollover.js';
import { listTasks } from './tasks.js';
import { healthContextForUser } from './training.js';

const PAIRING_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const PAIRING_TTL_MS = 60 * 60 * 1000;
const MAX_PENDING_PAIRING_CODES = 3;

interface LinkRow {
  user_id: string;
  phone_e164: string;
  wa_id: string | null;
  linked_at: string;
  last_inbound_at: string | null;
  outbound_count_today: number;
  outbound_count_date: string | null;
  daily_limit: number;
  status: 'active' | 'paused' | 'revoked';
}

function makePairingCode(): string {
  let code = '';
  for (let i = 0; i < 8; i++) {
    code += PAIRING_ALPHABET[randomInt(0, PAIRING_ALPHABET.length)]!;
  }
  return code;
}

export async function generatePairingCode(db: Database, userId: string) {
  const now = new Date();
  await db.query(`DELETE FROM whatsapp_pairing_codes WHERE user_id = $1 AND (expires_at <= $2 OR used_at IS NOT NULL)`, [
    userId,
    now.toISOString(),
  ]);

  const activeCountRow = await db.queryOne<{ count: string }>(
    `SELECT COUNT(*)::text AS count FROM whatsapp_pairing_codes
     WHERE user_id = $1 AND used_at IS NULL AND expires_at > $2`,
    [userId, now.toISOString()],
  );
  if (Number(activeCountRow?.count ?? 0) >= MAX_PENDING_PAIRING_CODES) {
    throw new DomainError(
      'You already have 3 active WhatsApp pairing codes. Use or wait for one to expire before creating another.',
      429,
      'PAIRING_LIMIT',
    );
  }

  const code = makePairingCode();
  const expiresAt = new Date(now.getTime() + PAIRING_TTL_MS).toISOString();
  await db.query(
    `INSERT INTO whatsapp_pairing_codes (code_hash, user_id, expires_at) VALUES ($1, $2, $3)`,
    [hashToken(code), userId, expiresAt],
  );
  return { code, expires_at: expiresAt, command: `LINK ${code}` };
}

export async function getWhatsAppStatus(db: Database, config: AppConfig, userId: string) {
  const link = await db.queryOne<LinkRow>(`SELECT * FROM whatsapp_links WHERE user_id = $1`, [userId]);
  const userRow = await db.queryOne<{ timezone: string }>(`SELECT timezone FROM users WHERE id = $1`, [userId]);
  const tz = userRow?.timezone || 'UTC';
  const todayIso = localDateIso(new Date(), tz);
  const pendingRow = await db.queryOne<{ count: string }>(
    `SELECT COUNT(*)::text AS count FROM whatsapp_pairing_codes
     WHERE user_id = $1 AND used_at IS NULL AND expires_at > NOW()`,
    [userId],
  );

  const configured = Boolean(
    config.whatsappEnabled && config.whatsappAccessToken && config.whatsappPhoneNumberId && config.whatsappAppSecret,
  );

  return {
    enabled: config.whatsappEnabled,
    configured,
    linked: Boolean(link && link.status !== 'revoked'),
    status: link?.status ?? 'unlinked',
    phone_masked: link && link.status !== 'revoked' ? maskPhoneE164(link.phone_e164) : null,
    last_inbound_at: link?.last_inbound_at ?? null,
    service_window_open: link ? isServiceWindowOpen(link.last_inbound_at) : false,
    outbound_today: link && link.outbound_count_date === todayIso ? Number(link.outbound_count_today) : 0,
    daily_limit: link ? Number(link.daily_limit) : 30,
    pending_codes: Number(pendingRow?.count ?? 0),
  };
}

export async function unlinkWhatsApp(db: Database, userId: string) {
  await db.transaction(async (tx) => {
    await tx.query(`DELETE FROM whatsapp_links WHERE user_id = $1`, [userId]);
    await tx.query(`DELETE FROM whatsapp_pairing_codes WHERE user_id = $1`, [userId]);
  });
}

export async function updateWhatsAppSettings(
  db: Database,
  userId: string,
  updates: { status?: 'active' | 'paused'; daily_limit?: number },
) {
  const link = await db.queryOne<LinkRow>(`SELECT * FROM whatsapp_links WHERE user_id = $1`, [userId]);
  if (!link) throw new DomainError('Link your WhatsApp number first.', 404, 'WHATSAPP_NOT_LINKED');

  const nextStatus = updates.status ?? link.status;
  const nextLimit = updates.daily_limit ?? Number(link.daily_limit);
  await db.query(`UPDATE whatsapp_links SET status = $2, daily_limit = $3 WHERE user_id = $1`, [
    userId,
    nextStatus,
    nextLimit,
  ]);
  return { status: nextStatus, daily_limit: nextLimit };
}

export async function queueProactiveBriefingTemplate(
  db: Database,
  config: AppConfig,
  userId: string,
  templateName = 'daily_briefing_utility',
) {
  const link = await db.queryOne<LinkRow>(
    `SELECT * FROM whatsapp_links WHERE user_id = $1 AND status = 'active'`,
    [userId],
  );
  if (!link) throw new DomainError('Active WhatsApp link required.', 404, 'WHATSAPP_NOT_LINKED');
  if (!config.whatsappEnabled) {
    throw new DomainError('WhatsApp Cloud API is currently disabled.', 503, 'WHATSAPP_DISABLED');
  }
  const todayIso = localDateIso(new Date(), 'UTC');
  const key = `wa_proactive:${userId}:${templateName}:${todayIso}:${randomUUID().slice(0, 8)}`;
  await db.query(
    `INSERT INTO jobs (user_id, queue, payload, status, idempotency_key)
     VALUES ($1, 'whatsapp_proactive_template', $2::jsonb, 'queued', $3)`,
    [userId, JSON.stringify({ templateName }), key],
  );
  return { queued: true, template: templateName };
}

async function sendGuardedOutbound(options: {
  db: Database;
  waClient: WhatsAppCloudClient;
  userId: string;
  phoneE164: string;
  timezone: string;
  kind: 'text' | 'interactive' | 'template';
  body: string;
  draftId?: string;
  templateName?: string;
  templateParams?: string[];
  replyToMessageId?: string;
}) {
  if (!options.waClient.configured) return { sent: false, reason: 'unconfigured' };

  const now = new Date();
  const todayIso = localDateIso(now, options.timezone);

  const gate = await options.db.transaction(async (tx) => {
    const link = await tx.queryOne<LinkRow>(
      `SELECT * FROM whatsapp_links WHERE user_id = $1 FOR UPDATE`,
      [options.userId],
    );
    if (!link || link.status !== 'active') return { allowed: false, reason: 'inactive' };
    if (options.kind !== 'template' && !isServiceWindowOpen(link.last_inbound_at, now)) {
      return { allowed: false, reason: 'window_closed' };
    }
    const countToday = link.outbound_count_date === todayIso ? Number(link.outbound_count_today) : 0;
    if (countToday >= Number(link.daily_limit)) {
      return { allowed: false, reason: 'daily_limit' };
    }
    await tx.query(
      `UPDATE whatsapp_links
       SET outbound_count_today = $2, outbound_count_date = $3
       WHERE user_id = $1`,
      [options.userId, countToday + 1, todayIso],
    );
    return { allowed: true as const };
  });

  if (!gate.allowed) {
    await options.db.query(
      `INSERT INTO whatsapp_messages (user_id, direction, phone_e164, message_type, body, template_name, status, error)
       VALUES ($1, 'outbound', $2, $3, $4, $5, 'blocked', $6)`,
      [options.userId, options.phoneE164, options.kind, options.body, options.templateName ?? null, gate.reason],
    );
    return { sent: false, reason: gate.reason };
  }

  try {
    let sentId: string | undefined;
    if (options.kind === 'interactive' && options.draftId) {
      const res = await options.waClient.sendInteractiveConfirm({
        to: options.phoneE164,
        bodyText: options.body,
        draftId: options.draftId,
      });
      sentId = res.messageId;
    } else if (options.kind === 'template' && options.templateName) {
      const res = await options.waClient.sendTemplate({
        to: options.phoneE164,
        templateName: options.templateName,
        bodyParameters: options.templateParams,
      });
      sentId = res.messageId;
    } else {
      const res = await options.waClient.sendText({
        to: options.phoneE164,
        text: options.body,
        replyToMessageId: options.replyToMessageId,
      });
      sentId = res.messageId;
    }
    await options.db.query(
      `INSERT INTO whatsapp_messages (user_id, wa_message_id, direction, phone_e164, message_type, body, template_name, status)
       VALUES ($1, $2, 'outbound', $3, $4, $5, $6, 'sent')`,
      [
        options.userId,
        sentId ?? null,
        options.phoneE164,
        options.kind,
        options.body,
        options.templateName ?? null,
      ],
    );
    return { sent: true, messageId: sentId };
  } catch (error) {
    const errMsg = error instanceof Error ? error.message : String(error);
    await options.db.query(
      `INSERT INTO whatsapp_messages (user_id, direction, phone_e164, message_type, body, template_name, status, error)
       VALUES ($1, 'outbound', $2, $3, $4, $5, 'failed', $6)`,
      [options.userId, options.phoneE164, options.kind, options.body, options.templateName ?? null, errMsg],
    );
    throw error;
  }
}

export async function processInboundWhatsAppMessage(
  deps: { db: Database; config: AppConfig; runtime: AgentRuntime; waClient: WhatsAppCloudClient },
  message: WhatsAppInboundMessage,
) {
  const { db, config, runtime, waClient } = deps;
  const phoneE164 = normalizeE164(message.from);
  const waMsgId = message.messageId || `anon:${randomUUID()}`;

  // 1. Idempotent deduplication by wa_message_id
  const inserted = await db.queryOne<{ id: number }>(
    `INSERT INTO whatsapp_messages (wa_message_id, direction, phone_e164, message_type, body, status)
     VALUES ($1, 'inbound', $2, $3, $4, 'received')
     ON CONFLICT (wa_message_id) DO NOTHING
     RETURNING id`,
    [waMsgId, phoneE164, message.type, message.text],
  );
  if (!inserted) {
    return { status: 'duplicate' as const };
  }

  const trimmed = message.text.trim();
  const linkMatch = /^LINK\s+([A-Za-z0-9]{6,16})$/i.exec(trimmed);

  // 2. Pairing code handshake (zero LLM cost)
  if (linkMatch) {
    const code = linkMatch[1]!.toUpperCase();
    const codeHash = hashToken(code);
    const pairedUser = await db.transaction(async (tx: QueryClient) => {
      const pairing = await tx.queryOne<{ user_id: string; expires_at: string; used_at: string | null }>(
        `SELECT user_id, expires_at, used_at FROM whatsapp_pairing_codes WHERE code_hash = $1 FOR UPDATE`,
        [codeHash],
      );
      if (!pairing || pairing.used_at || Date.parse(pairing.expires_at) <= Date.now()) {
        return null;
      }
      await tx.query(`UPDATE whatsapp_pairing_codes SET used_at = NOW() WHERE code_hash = $1`, [codeHash]);
      await tx.query(
        `DELETE FROM whatsapp_links
         WHERE user_id <> $1 AND (phone_e164 = $2 OR ($3::text IS NOT NULL AND wa_id = $3))`,
        [pairing.user_id, phoneE164, message.waId ?? null],
      );
      await tx.query(
        `INSERT INTO whatsapp_links (user_id, phone_e164, wa_id, linked_at, last_inbound_at, status)
         VALUES ($1, $2, $3, NOW(), NOW(), 'active')
         ON CONFLICT (user_id) DO UPDATE SET
           phone_e164 = EXCLUDED.phone_e164,
           wa_id = EXCLUDED.wa_id,
           linked_at = NOW(),
           last_inbound_at = NOW(),
           status = 'active'`,
        [pairing.user_id, phoneE164, message.waId],
      );
      await tx.query(`UPDATE whatsapp_messages SET user_id = $2, status = 'processed' WHERE id = $1`, [
        inserted.id,
        pairing.user_id,
      ]);
      const userRow = await tx.queryOne<{ timezone: string; display_name: string }>(
        `SELECT timezone, display_name FROM users WHERE id = $1`,
        [pairing.user_id],
      );
      return { userId: pairing.user_id, timezone: userRow?.timezone || 'UTC', displayName: userRow?.display_name || 'Athlete' };
    });

    if (!pairedUser) {
      await db.query(`UPDATE whatsapp_messages SET status = 'ignored', error = 'invalid_pairing_code' WHERE id = $1`, [
        inserted.id,
      ]);
      return { status: 'invalid_pairing_code' as const };
    }

    await sendGuardedOutbound({
      db,
      waClient,
      userId: pairedUser.userId,
      phoneE164,
      timezone: pairedUser.timezone,
      kind: 'text',
      body: `Linked to Goofy Mendeleev (${pairedUser.displayName}). Reply STATUS, WATER, HELP, or send a tracker request.`,
      replyToMessageId: message.messageId || undefined,
    });
    return { status: 'linked' as const, userId: pairedUser.userId };
  }

  // 3. Require existing active link; silent drop for unlinked numbers
  const link = await db.queryOne<LinkRow>(`SELECT * FROM whatsapp_links WHERE phone_e164 = $1`, [phoneE164]);
  if (!link || link.status !== 'active') {
    await db.query(`UPDATE whatsapp_messages SET status = 'ignored', error = 'unlinked' WHERE id = $1`, [inserted.id]);
    return { status: 'ignored_unlinked' as const };
  }

  const userRow = await db.queryOne<{ id: string; timezone: string }>(`SELECT id, timezone FROM users WHERE id = $1`, [
    link.user_id,
  ]);
  if (!userRow) {
    return { status: 'ignored_unlinked' as const };
  }

  await db.query(`UPDATE whatsapp_links SET last_inbound_at = NOW() WHERE user_id = $1`, [userRow.id]);
  await db.query(`UPDATE whatsapp_messages SET user_id = $2, status = 'processed' WHERE id = $1`, [
    inserted.id,
    userRow.id,
  ]);

  const sendTextReply = (text: string) =>
    sendGuardedOutbound({
      db,
      waClient,
      userId: userRow.id,
      phoneE164,
      timezone: userRow.timezone,
      kind: 'text',
      body: text,
      replyToMessageId: message.messageId || undefined,
    });

  // 4. Interactive button replies (approve:<draftId> / reject:<draftId>)
  const buttonId = message.interactiveId || '';
  const confirmCmd = /^CONFIRM\s+([0-9a-f-]{36})$/i.exec(trimmed);
  const cancelCmd = /^CANCEL\s+([0-9a-f-]{36})$/i.exec(trimmed);

  const approveId = buttonId.startsWith('approve:')
    ? buttonId.slice('approve:'.length)
    : confirmCmd
      ? confirmCmd[1]!
      : null;
  if (approveId) {
    const res = await runtime.applyDraft({
      userId: userRow.id,
      draftId: approveId,
      idempotencyKey: `wa_approve:${approveId}`,
      executor: createDraftExecutor(),
    });
    await sendTextReply(res.message);
    return { status: 'draft_applied' as const, message: res.message };
  }

  const rejectId = buttonId.startsWith('reject:')
    ? buttonId.slice('reject:'.length)
    : cancelCmd
      ? cancelCmd[1]!
      : null;
  if (rejectId) {
    const ok = await runtime.rejectDraft(userRow.id, rejectId);
    await sendTextReply(ok ? 'Cancelled that draft.' : 'That draft was already resolved or expired.');
    return { status: 'draft_rejected' as const };
  }

  // 5. Deterministic zero-LLM commands
  const upper = trimmed.toUpperCase();
  if (upper === 'HELP' || upper === 'MENU') {
    await sendTextReply(
      [
        'Goofy Mendeleev commands:',
        '- STATUS: tasks, water, points & weekly race',
        '- WATER: log 150 ml water',
        '- SUPPORT: contact human support',
        '- UNLINK: disconnect this WhatsApp number',
        'Or text a task/workout update (e.g. "Add task Call physio").',
      ].join('\n'),
    );
    return { status: 'command_help' as const };
  }

  if (upper === 'SUPPORT' || upper === 'HUMAN') {
    await sendTextReply(
      `Human support is available at ${config.whatsappSupportContact}. Include your account email so we can help right away.`,
    );
    return { status: 'command_support' as const };
  }

  if (upper === 'UNLINK') {
    try {
      await sendTextReply('Disconnected this WhatsApp number from your Goofy Mendeleev workspace.');
    } finally {
      await unlinkWhatsApp(db, userRow.id);
    }
    return { status: 'unlinked' as const };
  }

  if (upper === 'WATER') {
    const now = new Date();
    const water = await db.transaction(async (tx) => {
      const ctx = await healthContextForUser(tx, userRow.id, userRow.timezone, now);
      return logWaterTx(tx, userRow.id, ctx.tz, now, ctx.todayIso, TAP_ML, true);
    });
    await sendTextReply(
      `Logged ${TAP_ML} ml water. Today: ${water.total_ml} ml (${water.count} bottles${water.tier ? `, ${water.tier} tier` : ''}).`,
    );
    return { status: 'command_water' as const };
  }

  if (upper === 'STATUS' || upper === 'SUMMARY') {
    const now = new Date();
    const todayIso = await ensureDailyRollover(db, userRow.id, userRow.timezone, now);
    const summary = await db.transaction(async (tx) => {
      const tasks = await listTasks(tx, userRow.id, todayIso);
      const openTasks = tasks.filter((t) => !t.completed).length;
      const water = await readWater(tx, userRow.id, todayIso);
      const stats = await readStats(tx, userRow.id);
      const race = await getRaceTotals(tx, userRow.id, userRow.timezone, now);
      return { openTasks, water, stats, race };
    });
    const raceLine =
      summary.race.status === 'active'
        ? `Race: ${summary.race.earned}/${summary.race.target} pts`
        : `Race: ${summary.race.status}`;
    await sendTextReply(
      `Open tasks: ${summary.openTasks}\nWater: ${summary.water.total_ml} ml\nDesktop points: ${summary.stats.task_points}\n${raceLine}`,
    );
    return { status: 'command_status' as const };
  }

  // 6. Task-scoped Meta-compliant AI chat
  let thread = await db.queryOne<{ id: string }>(
    `SELECT id FROM agent_threads WHERE user_id = $1 AND channel = 'whatsapp' AND external_thread_id = $2`,
    [userRow.id, phoneE164],
  );
  if (!thread) {
    const created = await runtime.createThread(userRow.id, 'whatsapp', `WhatsApp ${maskPhoneE164(phoneE164)}`, phoneE164);
    thread = { id: created.id };
  }

  const resolved = await resolvePreferredProvider(db, config, userRow.id);
  const chatRes = await runtime.chat({
    userId: userRow.id,
    threadId: thread.id,
    userMessage: trimmed,
    provider: resolved?.provider,
    apiKey: resolved?.apiKey,
    systemPromptOverride: WHATSAPP_TASK_SCOPED_SYSTEM_PROMPT,
    readToolRunner: createReadToolRunner(db, userRow.timezone),
  });

  if (chatRes.createdDrafts.length > 0) {
    const first = chatRes.createdDrafts[0]!;
    await sendGuardedOutbound({
      db,
      waClient,
      userId: userRow.id,
      phoneE164,
      timezone: userRow.timezone,
      kind: 'interactive',
      body: `${chatRes.assistantMessage.content}\n\n(Or reply CONFIRM ${first.id})`,
      draftId: first.id,
    });
  } else {
    await sendTextReply(chatRes.assistantMessage.content);
  }
  return { status: 'agent_replied' as const };
}

export async function processProactiveWhatsAppTemplate(
  deps: { db: Database; waClient: WhatsAppCloudClient },
  userId: string,
  templateName: string,
) {
  const link = await deps.db.queryOne<LinkRow>(`SELECT * FROM whatsapp_links WHERE user_id = $1`, [userId]);
  if (!link || link.status !== 'active') return { sent: false, reason: 'not_linked' };
  const userRow = await deps.db.queryOne<{ timezone: string; display_name: string }>(
    `SELECT timezone, display_name FROM users WHERE id = $1`,
    [userId],
  );
  const tz = userRow?.timezone || 'UTC';
  const todayIso = localDateIso(new Date(), tz);
  const stats = await deps.db.transaction((tx) => readStats(tx, userId));
  return sendGuardedOutbound({
    db: deps.db,
    waClient: deps.waClient,
    userId,
    phoneE164: link.phone_e164,
    timezone: tz,
    kind: 'template',
    body: `Template ${templateName} for ${todayIso}`,
    templateName,
    templateParams: [userRow?.display_name || 'Athlete', String(stats.task_points)],
  });
}
