import { randomUUID } from 'node:crypto';
import { DomainError } from '@goofy/core';
import type { Database, QueryClient } from '@goofy/db';
import { AGENT_TOOLS, listPublicTools, type AgentToolName } from './tools.js';
import { callAgentChatModel, type AssistantProviderName, type FetchLike } from './providers.js';

export const DRAFT_TTL_MS = 20 * 60 * 1000;

export interface AgentDraftRow {
  id: string;
  user_id: string;
  thread_id: string | null;
  action_type: string;
  payload: Record<string, unknown>;
  status: 'pending' | 'applied' | 'rejected' | 'expired';
  idempotency_key: string | null;
  result_message: string | null;
  expires_at: string;
  applied_at: string | null;
  created_at: string;
}

export interface AgentThreadRow {
  id: string;
  user_id: string;
  channel: string;
  external_thread_id: string | null;
  title: string | null;
  created_at: string;
  updated_at: string;
}

export interface AgentMessageRow {
  id: string;
  thread_id: string;
  user_id: string;
  role: 'user' | 'assistant' | 'tool';
  content: string;
  tool_calls: unknown;
  token_usage: unknown;
  created_at: string;
}

export type DraftExecutor = (
  tx: QueryClient,
  userId: string,
  actionType: string,
  payload: Record<string, unknown>,
) => Promise<string>;

export type ReadToolRunner = (
  userId: string,
  toolName: AgentToolName,
  args: Record<string, unknown>,
) => Promise<unknown>;

function parseJsonColumn<T>(val: unknown): T {
  if (typeof val === 'string') return JSON.parse(val) as T;
  return val as T;
}

export class AgentRuntime {
  private readonly db: Database;
  private readonly fetchImpl: FetchLike;

  constructor(db: Database, fetchImpl: FetchLike = fetch) {
    this.db = db;
    this.fetchImpl = fetchImpl;
  }

  async createPreviewDraft(options: {
    userId: string;
    actionType: string;
    payload: Record<string, unknown>;
    threadId?: string | null;
    ttlMs?: number;
  }): Promise<{ id: string; expiresAt: string }> {
    const id = randomUUID();
    const expiresAt = new Date(Date.now() + (options.ttlMs ?? DRAFT_TTL_MS)).toISOString();
    await this.db.query(
      `INSERT INTO agent_action_drafts (id, user_id, thread_id, action_type, payload, status, expires_at)
       VALUES ($1, $2, $3, $4, $5::jsonb, 'pending', $6)`,
      [id, options.userId, options.threadId ?? null, options.actionType, JSON.stringify(options.payload), expiresAt],
    );
    return { id, expiresAt };
  }

  async listDrafts(userId: string, status?: string): Promise<AgentDraftRow[]> {
    const rows = status
      ? await this.db.query<AgentDraftRow>(
          `SELECT * FROM agent_action_drafts WHERE user_id = $1 AND status = $2 ORDER BY created_at DESC LIMIT 50`,
          [userId, status],
        )
      : await this.db.query<AgentDraftRow>(
          `SELECT * FROM agent_action_drafts WHERE user_id = $1 ORDER BY created_at DESC LIMIT 50`,
          [userId],
        );
    return rows.rows.map((r) => ({ ...r, payload: parseJsonColumn<Record<string, unknown>>(r.payload) }));
  }

  async applyDraft(options: {
    userId: string;
    draftId: string;
    executor: DraftExecutor;
    transformPayload?: (payload: Record<string, unknown>, actionType: string) => Record<string, unknown>;
    idempotencyKey?: string;
    now?: Date;
  }): Promise<{ message: string; alreadyApplied: boolean; draft: AgentDraftRow }> {
    const now = options.now ?? new Date();
    return this.db.transaction(async (tx) => {
      if (options.idempotencyKey) {
        const byKey = await tx.queryOne<AgentDraftRow>(
          `SELECT * FROM agent_action_drafts WHERE user_id = $1 AND idempotency_key = $2`,
          [options.userId, options.idempotencyKey],
        );
        if (byKey && byKey.status === 'applied') {
          return {
            message: byKey.result_message || 'Applied.',
            alreadyApplied: true,
            draft: { ...byKey, payload: parseJsonColumn(byKey.payload) },
          };
        }
      }

      const row = await tx.queryOne<AgentDraftRow>(
        `SELECT * FROM agent_action_drafts WHERE id = $1 AND user_id = $2 FOR UPDATE`,
        [options.draftId, options.userId],
      );
      if (!row) {
        throw new DomainError('Prepare this preview again before applying it.', 404, 'DRAFT_NOT_FOUND');
      }

      const payload = parseJsonColumn<Record<string, unknown>>(row.payload);

      if (row.status === 'applied') {
        return {
          message: row.result_message || 'Applied.',
          alreadyApplied: true,
          draft: { ...row, payload },
        };
      }
      if (row.status === 'rejected') {
        throw new DomainError('This draft was cancelled. Prepare a new request.', 409, 'DRAFT_REJECTED');
      }
      if (row.status === 'expired' || Date.parse(row.expires_at) <= now.getTime()) {
        await tx.query(`UPDATE agent_action_drafts SET status = 'expired' WHERE id = $1`, [row.id]);
        throw new DomainError('Prepare this preview again before applying it.', 410, 'DRAFT_EXPIRED');
      }

      const effectivePayload = options.transformPayload
        ? options.transformPayload(payload, row.action_type)
        : payload;
      const message = await options.executor(tx, options.userId, row.action_type, { ...effectivePayload, id: row.id });
      const appliedAt = now.toISOString();
      await tx.query(
        `UPDATE agent_action_drafts
         SET status = 'applied', payload = $5::jsonb, result_message = $1, applied_at = $2, idempotency_key = COALESCE($3, idempotency_key)
         WHERE id = $4`,
        [message, appliedAt, options.idempotencyKey ?? null, row.id, JSON.stringify(effectivePayload)],
      );
      return {
        message,
        alreadyApplied: false,
        draft: {
          ...row,
          payload: effectivePayload,
          status: 'applied',
          result_message: message,
          applied_at: appliedAt,
          idempotency_key: options.idempotencyKey ?? row.idempotency_key,
        },
      };
    });
  }

  async rejectDraft(userId: string, draftId: string): Promise<boolean> {
    const res = await this.db.query(
      `UPDATE agent_action_drafts SET status = 'rejected' WHERE id = $1 AND user_id = $2 AND status = 'pending'`,
      [draftId, userId],
    );
    return res.rowCount > 0;
  }

  async createThread(userId: string, channel = 'web', title?: string, externalThreadId?: string): Promise<AgentThreadRow> {
    const id = randomUUID();
    const row = await this.db.queryOne<AgentThreadRow>(
      `INSERT INTO agent_threads (id, user_id, channel, external_thread_id, title)
       VALUES ($1, $2, $3, $4, $5)
       RETURNING *`,
      [id, userId, channel, externalThreadId ?? null, title ?? null],
    );
    return row!;
  }

  async listThreads(userId: string): Promise<AgentThreadRow[]> {
    const res = await this.db.query<AgentThreadRow>(
      `SELECT * FROM agent_threads WHERE user_id = $1 ORDER BY updated_at DESC LIMIT 50`,
      [userId],
    );
    return res.rows;
  }

  async getThreadMessages(userId: string, threadId: string): Promise<AgentMessageRow[]> {
    const thread = await this.db.queryOne<AgentThreadRow>(
      `SELECT * FROM agent_threads WHERE id = $1 AND user_id = $2`,
      [threadId, userId],
    );
    if (!thread) {
      throw new DomainError('Conversation thread not found.', 404, 'THREAD_NOT_FOUND');
    }
    const res = await this.db.query<AgentMessageRow>(
      `SELECT * FROM agent_messages WHERE thread_id = $1 AND user_id = $2 ORDER BY created_at ASC`,
      [threadId, userId],
    );
    return res.rows;
  }

  async chat(options: {
    userId: string;
    threadId: string;
    userMessage: string;
    provider?: AssistantProviderName;
    apiKey?: string;
    model?: string;
    systemPromptOverride?: string;
    readToolRunner: ReadToolRunner;
  }): Promise<{
    assistantMessage: AgentMessageRow;
    createdDrafts: Array<{ id: string; actionType: string; payload: Record<string, unknown>; expiresAt: string }>;
  }> {
    const history = await this.getThreadMessages(options.userId, options.threadId);

    await this.db.query(
      `INSERT INTO agent_messages (id, thread_id, user_id, role, content) VALUES ($1, $2, $3, 'user', $4)`,
      [randomUUID(), options.threadId, options.userId, options.userMessage],
    );

    const createdDrafts: Array<{ id: string; actionType: string; payload: Record<string, unknown>; expiresAt: string }> = [];
    let finalReply = '';

    if (options.provider && options.apiKey) {
      const toolDescriptions = listPublicTools()
        .map((t) => `- ${t.name} (${t.tier}): ${t.description}`)
        .join('\n');
      const basePrompt =
        options.systemPromptOverride ||
        'You are the Goofy Mendeleev personal productivity and training agent.';
      const systemPrompt = `${basePrompt}
Respond strictly in JSON: either {"reply":"..."} or {"tool":"<tool_name>","args":{...},"reply":"..."}.
Available tools:\n${toolDescriptions}`;

      const workingMessages: Array<{ role: 'user' | 'assistant'; content: string }> = [
        ...history
          .filter((m) => m.role === 'user' || m.role === 'assistant')
          .slice(-12)
          .map((m) => ({ role: m.role as 'user' | 'assistant', content: m.content })),
        { role: 'user' as const, content: options.userMessage },
      ];

      const MAX_READ_TOOL_ROUNDS = 3;
      let lastRoundReply = '';
      for (let round = 0; round < MAX_READ_TOOL_ROUNDS; round++) {
        const modelOut = await callAgentChatModel({
          provider: options.provider,
          apiKey: options.apiKey,
          model: options.model,
          systemPrompt,
          messages: workingMessages,
          fetchImpl: this.fetchImpl,
        });
        lastRoundReply = modelOut.reply;

        if (modelOut.toolCall && modelOut.toolCall.tool in AGENT_TOOLS) {
          const toolName = modelOut.toolCall.tool as AgentToolName;
          const tool = AGENT_TOOLS[toolName];
          const parsedArgs = tool.schema.safeParse(modelOut.toolCall.args);
          if (!parsedArgs.success) {
            finalReply = modelOut.reply || `Invalid arguments for ${toolName}: ${parsedArgs.error.message}`;
            break;
          }
          if (tool.tier === 'read') {
            const data = await options.readToolRunner(
              options.userId,
              toolName,
              parsedArgs.data as Record<string, unknown>,
            );
            const rawSerialized = JSON.stringify(data);
            await this.db.query(
              `INSERT INTO agent_messages (id, thread_id, user_id, role, content, tool_calls)
               VALUES ($1, $2, $3, 'tool', $4, $5::jsonb)`,
              [
                randomUUID(),
                options.threadId,
                options.userId,
                rawSerialized,
                JSON.stringify({ tool: toolName, args: parsedArgs.data }),
              ],
            );
            const truncated =
              rawSerialized.length > 12_000
                ? `${rawSerialized.slice(0, 12_000)}...(truncated)`
                : rawSerialized;
            workingMessages.push(
              {
                role: 'assistant',
                content: JSON.stringify({ tool: toolName, args: parsedArgs.data, reply: modelOut.reply || '' }),
              },
              {
                role: 'user',
                content: `Tool result (${toolName}): ${truncated}\nUse this data to respond directly to the user in JSON: {"reply":"..."} or propose one write tool if requested.`,
              },
            );
            continue;
          }

          const payload = { ...(parsedArgs.data as Record<string, unknown>), action: toolName };
          const draft = await this.createPreviewDraft({
            userId: options.userId,
            actionType: toolName,
            payload,
            threadId: options.threadId,
          });
          createdDrafts.push({ id: draft.id, actionType: toolName, payload, expiresAt: draft.expiresAt });
          finalReply = modelOut.reply || `Prepared ${toolName} draft for your confirmation.`;
          break;
        }

        finalReply = modelOut.reply;
        break;
      }

      if (!finalReply) {
        finalReply = lastRoundReply || 'Checked your workspace data.';
      }
    } else {
      const summary = await options.readToolRunner(options.userId, 'get_dashboard_summary', {});
      const s = summary as { tasks?: unknown[]; water?: { total_ml?: number }; stats?: { task_points?: number } };
      finalReply = `No external AI provider key configured yet. Current snapshot: ${s.tasks?.length ?? 0} top-level tasks, ${s.water?.total_ml ?? 0} ml water today, ${s.stats?.task_points ?? 0} desktop points.`;
    }

    const assistantId = randomUUID();
    const inserted = await this.db.queryOne<AgentMessageRow>(
      `INSERT INTO agent_messages (id, thread_id, user_id, role, content, tool_calls)
       VALUES ($1, $2, $3, 'assistant', $4, $5::jsonb)
       RETURNING *`,
      [
        assistantId,
        options.threadId,
        options.userId,
        finalReply,
        createdDrafts.length ? JSON.stringify(createdDrafts) : null,
      ],
    );
    await this.db.query(`UPDATE agent_threads SET updated_at = NOW() WHERE id = $1`, [options.threadId]);
    return { assistantMessage: inserted!, createdDrafts };
  }
}
