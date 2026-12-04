import { randomUUID } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import {
  addDaysIso,
  agentChatMessageSchema,
  agentThreadCreateSchema,
  assistantProviderPutSchema,
  DomainError,
  EXERCISES,
  isValidIsoDate,
  localDateIso,
  validateWorkoutTracking,
} from '@goofy/core';
import {
  AgentRuntime,
  callStructuredCaptureModel,
  listPublicTools,
  PROVIDER_SPECS,
  type AssistantProviderName,
  type ImageAttachment,
} from '@goofy/agent';
import { encryptSecret, type Database } from '@goofy/db';
import type { AppConfig } from '../config.js';
import { requireUser } from '../middleware/auth.js';
import {
  createDraftExecutor,
  createReadToolRunner,
  readProviderKey,
  resolvePreferredProvider,
} from '../services/agent-actions.js';

function cleanSteps(rows: unknown): string[] {
  if (!Array.isArray(rows) || rows.length > 12) {
    throw new DomainError('Review up to 12 suggested steps.');
  }
  const unique = new Set<string>();
  for (const row of rows) {
    if (typeof row !== 'string') throw new DomainError('Enter a single line for each step.');
    const trimmed = row.trim();
    if (!trimmed || trimmed.length > 180 || trimmed.includes('\n')) {
      throw new DomainError('Enter a single line for each step.');
    }
    unique.add(trimmed);
  }
  return Array.from(unique);
}

export function registerAgentRoutes(app: FastifyInstance, db: Database, config: AppConfig, runtime: AgentRuntime) {
  const executeDraft = createDraftExecutor();

  // --- Legacy Assistant Endpoints ---
  app.route({
    method: ['GET', 'PUT', 'DELETE'],
    url: '/api/assistant/providers',
    handler: async (request) => {
      const user = requireUser(request);
      if (request.method !== 'GET') {
        const parsed = assistantProviderPutSchema.safeParse(request.body);
        if (request.method === 'PUT') {
          if (!parsed.success) throw new DomainError('Choose an AI provider and enter a valid API key.');
          const spec = PROVIDER_SPECS[parsed.data.provider];
          if (!spec.keyPattern.test(parsed.data.key)) {
            throw new DomainError(`Enter a valid ${spec.label} API key.`);
          }
          const enc = encryptSecret(JSON.stringify({ key: parsed.data.key }), config.encryptionKey);
          await db.query(
            `INSERT INTO integrations (id, user_id, provider, encrypted_credentials, status, updated_at)
             VALUES ($1, $2, $3, $4, 'connected', NOW())
             ON CONFLICT (user_id, provider) DO UPDATE SET
               encrypted_credentials = EXCLUDED.encrypted_credentials, status = 'connected', updated_at = NOW()`,
            [randomUUID(), user.id, parsed.data.provider, enc],
          );
        } else {
          const body = request.body as { provider?: string } | null;
          if (!body?.provider || !(body.provider in PROVIDER_SPECS)) {
            throw new DomainError('Choose an AI provider.');
          }
          await db.query(`DELETE FROM integrations WHERE user_id = $1 AND provider = $2`, [user.id, body.provider]);
        }
      }

      const entries = await Promise.all(
        (Object.entries(PROVIDER_SPECS) as Array<[AssistantProviderName, (typeof PROVIDER_SPECS)['deepseek']]>).map(
          async ([id, spec]) =>
            [
              id,
              {
                id,
                label: spec.label,
                configured: Boolean(await readProviderKey(db, config, user.id, id)),
              },
            ] as const,
        ),
      );
      return { providers: Object.fromEntries(entries) };
    },
  });

  app.post(
    '/api/assistant/preview',
    { config: { rateLimit: { max: config.mode === 'cloud' ? 20 : 200, timeWindow: '1 minute' } } },
    async (request) => {
    const user = requireUser(request);
    let providerRaw = '';
    let modeRaw = '';
    let taskIdRaw = '';
    let textRaw = '';
    let image: ImageAttachment | null = null;

    if (request.isMultipart()) {
      const parts = request.parts();
      for await (const part of parts) {
        if (part.type === 'file' && part.fieldname === 'image') {
          const buf = await part.toBuffer();
          if (buf.length > 4 * 1024 * 1024) throw new DomainError('Choose a screenshot or photo under 4 MB.');
          if (buf.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) {
            image = { mimeType: 'image/png', base64: buf.toString('base64') };
          } else if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) {
            image = { mimeType: 'image/jpeg', base64: buf.toString('base64') };
          } else {
            throw new DomainError('Choose a PNG or JPEG screenshot or photo.');
          }
        } else if (part.type === 'field') {
          const val = String(part.value ?? '');
          if (part.fieldname === 'provider') providerRaw = val;
          else if (part.fieldname === 'mode') modeRaw = val;
          else if (part.fieldname === 'task_id') taskIdRaw = val;
          else if (part.fieldname === 'prompt' || part.fieldname === 'text') textRaw = val;
        }
      }
    } else {
      const body = (request.body as Record<string, unknown> | null) || {};
      providerRaw = String(body['provider'] ?? '');
      modeRaw = String(body['mode'] ?? '');
      taskIdRaw = body['task_id'] !== undefined && body['task_id'] !== null ? String(body['task_id']) : '';
      textRaw = String(body['prompt'] ?? body['text'] ?? '');
    }

    if (!(providerRaw in PROVIDER_SPECS)) throw new DomainError('Choose DeepSeek or Claude.');
    const provider = providerRaw as AssistantProviderName;
    if (!['', 'any', 'auto', 'create', 'steps', 'workout'].includes(modeRaw)) {
      throw new DomainError('Choose a valid Assistant mode.');
    }
    const normalizedMode = !modeRaw || modeRaw === 'any' ? 'auto' : modeRaw;

    const cleanText = textRaw.trim();
    const allowEmptySteps = normalizedMode === 'steps' && Boolean(taskIdRaw);
    if ((!cleanText && !image && !allowEmptySteps) || cleanText.length > 2000) {
      throw new DomainError(image ? 'Keep notes under 2,000 characters.' : 'Enter a short request up to 2,000 characters.');
    }

    const apiKey = await readProviderKey(db, config, user.id, provider);
    if (!apiKey) {
      throw new DomainError(`Add your ${PROVIDER_SPECS[provider].label} API key in Assistant settings.`, 409);
    }

    let task: { id: number; title: string; completed: boolean } | null = null;
    if (taskIdRaw) {
      const tid = Number(taskIdRaw);
      if (!Number.isInteger(tid) || tid <= 0) throw new DomainError('Task not found.', 404);
      task = await db.queryOne<{ id: number; title: string; completed: boolean }>(
        `SELECT id, title, completed FROM tasks WHERE user_id = $1 AND id = $2 AND parent_id IS NULL`,
        [user.id, tid],
      );
      if (!task || task.completed) throw new DomainError('Open an incomplete top-level task before adding steps.', 404);
    }

    const openTasks = (
      await db.query<{ title: string }>(
        `SELECT title FROM tasks WHERE user_id = $1 AND parent_id IS NULL AND completed = FALSE ORDER BY id DESC LIMIT 40`,
        [user.id],
      )
    ).rows.map((r) => r.title);

    const todayIso = localDateIso(new Date(), user.timezone);
    const context: Record<string, unknown> = {
      mode: normalizedMode,
      today: todayIso,
      request: cleanText,
      open_tasks: openTasks,
      exercises: Object.values(EXERCISES).map((e) => ({ id: e.id, title: e.title })),
    };
    if (task) context['task'] = task.title;

    const modelOverride = provider === 'claude' ? config.anthropicModel : config.deepseekModel;
    const rawAction = await callStructuredCaptureModel({ provider, apiKey, model: modelOverride, context, image });
    const action = rawAction['action'];
    if (action === 'clarify') {
      const msg = typeof rawAction['message'] === 'string' && rawAction['message'].trim()
        ? rawAction['message'].trim().slice(0, 300)
        : 'Add a little more detail to the request.';
      return { message: msg };
    }

    if (
      (image && action !== 'log_workout') ||
      (normalizedMode === 'steps' && action !== 'append_steps') ||
      (normalizedMode === 'create' && action !== 'create_task')
    ) {
      throw new DomainError('Ask for the action shown in this view.');
    }

    let preview: Record<string, unknown>;
    if (action === 'log_workout') {
      const exerciseId = typeof rawAction['exercise_id'] === 'string' ? rawAction['exercise_id'] : '';
      if (!EXERCISES[exerciseId]) {
        throw new DomainError('The activity could not be matched to an exercise. Specify what you did.');
      }
      const day = typeof rawAction['day'] === 'string' && rawAction['day'] ? rawAction['day'] : todayIso;
      if (!isValidIsoDate(day) || day < addDaysIso(todayIso, -27) || day > todayIso) {
        throw new DomainError('Choose today or a date in the last four weeks.');
      }
      const tracking = validateWorkoutTracking(rawAction['tracking'] ?? {});
      preview = {
        action: 'log_workout',
        exercise_id: exerciseId,
        title: EXERCISES[exerciseId]!.title,
        day,
        tracking,
      };
    } else if (action === 'create_task') {
      const title = task ? task.title : String(rawAction['title'] ?? '').trim();
      if (!title || title.length > 500 || title.includes('\n')) {
        throw new DomainError('Enter a single line for the task title.');
      }
      preview = {
        action: 'create_task',
        title,
        steps: cleanSteps(rawAction['steps'] ?? []),
        priority: rawAction['priority'] === true,
      };
    } else if (action === 'priority' || action === 'append_steps') {
      const title = task ? task.title : String(rawAction['title'] ?? '').trim();
      let resolvedId: number;
      let resolvedTitle: string;
      if (task) {
        resolvedId = Number(task.id);
        resolvedTitle = task.title;
      } else {
        const eligible = (
          await db.query<{ id: number; title: string }>(
            `SELECT id, title FROM tasks WHERE user_id = $1 AND parent_id IS NULL AND completed = FALSE`,
            [user.id],
          )
        ).rows;
        const norm = (s: string) => s.toLowerCase().trim().split(/\s+/).join(' ');
        const ref = norm(title);
        const exact = eligible.filter((r) => norm(r.title) === ref);
        const matches = exact.length > 0 ? exact : eligible.filter((r) => norm(r.title).includes(ref));
        if (matches.length !== 1) {
          throw new DomainError(
            matches.length > 1
              ? 'Multiple tasks match. Use the exact title or open the task first.'
              : 'No open task matches that name. Copy its title from the task list.',
          );
        }
        resolvedId = Number(matches[0]!.id);
        resolvedTitle = matches[0]!.title;
      }
      preview = { action, title: resolvedTitle, task_id: resolvedId };
      if (action === 'append_steps') {
        const steps = cleanSteps(rawAction['steps'] ?? []);
        if (steps.length === 0) throw new DomainError('No steps were suggested. Add a little more detail and try again.');
        preview['steps'] = steps;
      }
    } else {
      throw new DomainError('This assistant can add tasks or steps, move a task to Priority, and log activities.');
    }

    const draft = await runtime.createPreviewDraft({
      userId: user.id,
      actionType: String(preview['action']),
      payload: preview,
    });
    return { id: draft.id, draft_id: draft.id, draft: preview, preview };
  });

  app.post('/api/assistant/apply', async (request) => {
    const user = requireUser(request);
    const body = request.body as {
      id?: string;
      draft_id?: string;
      edits?: Record<string, unknown> | null;
      idempotency_key?: string;
    } | null;
    const draftId = body?.draft_id || body?.id;
    if (!draftId || typeof draftId !== 'string') {
      throw new DomainError('Prepare this preview again before applying it.');
    }
    const edits = body?.edits && typeof body.edits === 'object' && !Array.isArray(body.edits) ? body.edits : null;
    const todayIso = localDateIso(new Date(), user.timezone);
    const result = await runtime.applyDraft({
      userId: user.id,
      draftId,
      idempotencyKey: body?.idempotency_key,
      executor: executeDraft,
      transformPayload: edits
        ? (payload, actionType) => {
            const next = { ...payload };
            if (actionType === 'create_task') {
              if ('title' in edits) {
                const title = String(edits['title'] ?? '').trim();
                if (!title || title.length > 500 || title.includes('\n')) {
                  throw new DomainError('Enter a single line for the task title.');
                }
                next['title'] = title;
              }
              if ('priority' in edits) {
                next['priority'] = Boolean(edits['priority']);
              }
              if ('steps' in edits) {
                next['steps'] = cleanSteps(edits['steps']);
              }
            } else if (actionType === 'append_steps') {
              if ('steps' in edits) {
                const steps = cleanSteps(edits['steps']);
                if (steps.length === 0) {
                  throw new DomainError('Keep at least one step before saving.');
                }
                next['steps'] = steps;
              }
            } else if (actionType === 'log_workout') {
              if ('day' in edits) {
                const day = String(edits['day'] ?? '');
                if (!isValidIsoDate(day) || day < addDaysIso(todayIso, -27) || day > todayIso) {
                  throw new DomainError('Choose today or a date in the last four weeks.');
                }
                next['day'] = day;
              }
              if ('tracking' in edits) {
                next['tracking'] = validateWorkoutTracking(edits['tracking'] ?? {});
              }
            }
            return next;
          }
        : undefined,
    });
    return { message: result.message, already_applied: result.alreadyApplied };
  });

  // --- Next-gen Stateful Agent API (/v1/agent/*) ---
  app.get('/v1/agent/tools', async (request) => {
    requireUser(request);
    return { tools: listPublicTools() };
  });

  app.get('/v1/agent/threads', async (request) => {
    const user = requireUser(request);
    return { threads: await runtime.listThreads(user.id) };
  });

  app.post('/v1/agent/threads', async (request, reply) => {
    const user = requireUser(request);
    const body = agentThreadCreateSchema.parse(request.body ?? {});
    const thread = await runtime.createThread(user.id, body.channel, body.title);
    return reply.code(201).send({ thread });
  });

  app.get('/v1/agent/threads/:threadId/messages', async (request) => {
    const user = requireUser(request);
    const { threadId } = request.params as { threadId: string };
    return { messages: await runtime.getThreadMessages(user.id, threadId) };
  });

  app.post(
    '/v1/agent/threads/:threadId/messages',
    { config: { rateLimit: { max: config.mode === 'cloud' ? 20 : 200, timeWindow: '1 minute' } } },
    async (request) => {
      const user = requireUser(request);
      const { threadId } = request.params as { threadId: string };
      const body = agentChatMessageSchema.parse(request.body);
      const resolved = await resolvePreferredProvider(db, config, user.id, body.provider);
      const modelOverride =
        resolved?.provider === 'claude'
          ? config.anthropicModel
          : resolved?.provider === 'deepseek'
            ? config.deepseekModel
            : undefined;

      return runtime.chat({
        userId: user.id,
        threadId,
        userMessage: body.content,
        provider: resolved?.provider,
        apiKey: resolved?.apiKey,
        model: modelOverride,
        readToolRunner: createReadToolRunner(db, user.timezone),
      });
    },
  );

  app.get('/v1/agent/drafts', async (request) => {
    const user = requireUser(request);
    const status = (request.query as { status?: string }).status;
    return { drafts: await runtime.listDrafts(user.id, status) };
  });

  app.post('/v1/agent/drafts/:draftId/approve', async (request) => {
    const user = requireUser(request);
    const { draftId } = request.params as { draftId: string };
    const body = (request.body as { idempotency_key?: string } | null) ?? {};
    return runtime.applyDraft({
      userId: user.id,
      draftId,
      idempotencyKey: body.idempotency_key,
      executor: executeDraft,
    });
  });

  app.post('/v1/agent/drafts/:draftId/reject', async (request) => {
    const user = requireUser(request);
    const { draftId } = request.params as { draftId: string };
    const rejected = await runtime.rejectDraft(user.id, draftId);
    if (!rejected) throw new DomainError('Draft not found or already resolved.', 404);
    return { success: true };
  });
}
