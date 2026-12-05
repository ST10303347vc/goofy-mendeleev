import { createCipheriv, createHash, createHmac, randomBytes } from 'node:crypto';
import { afterEach, describe, expect, it } from 'vitest';
import { createDatabase, decryptSecret, encryptSecret, hashSessionToken, runMigrations, type Database } from '@goofy/db';
import {
  AGENT_TOOLS,
  AgentRuntime,
  isServiceWindowOpen,
  parseWhatsAppWebhook,
  verifyNangoWebhookSignature,
  verifyWhatsAppSignature,
  WhatsAppCloudClient,
} from '../src/index.js';

const USER_A = '11111111-1111-4111-8111-111111111111';
const USER_B = '22222222-2222-4222-8222-222222222222';

async function setupDb(): Promise<Database> {
  const db = await createDatabase({ dataDir: 'memory://' });
  await runMigrations(db);
  await db.query(
    `INSERT INTO users (id, email, password_hash, display_name, timezone) VALUES
     ($1, 'a@example.com', 'scrypt:a:b', 'User A', 'UTC'),
     ($2, 'b@example.com', 'scrypt:a:b', 'User B', 'UTC')`,
    [USER_A, USER_B],
  );
  return db;
}

describe('@goofy/agent runtime, Cloud API WhatsApp & webhook security', () => {
  const openDbs: Database[] = [];

  afterEach(async () => {
    while (openDbs.length > 0) {
      await openDbs.pop()!.close();
    }
  });

  it('persists drafts in DB across runtime instances and enforces tenant isolation + idempotency', async () => {
    const db = await setupDb();
    openDbs.push(db);

    const runtime1 = new AgentRuntime(db);
    const runtime2 = new AgentRuntime(db);

    const draft = await runtime1.createPreviewDraft({
      userId: USER_A,
      actionType: 'create_task',
      payload: { action: 'create_task', title: 'Ship prod', steps: ['Run tests'], priority: true },
    });

    await expect(
      runtime2.applyDraft({
        userId: USER_B,
        draftId: draft.id,
        executor: async () => 'should not run',
      }),
    ).rejects.toThrow();

    let executions = 0;
    const first = await runtime2.applyDraft({
      userId: USER_A,
      draftId: draft.id,
      idempotencyKey: 'req-123',
      executor: async () => {
        executions += 1;
        return 'Added Ship prod with 1 step.';
      },
    });
    expect(first.alreadyApplied).toBe(false);
    expect(first.message).toBe('Added Ship prod with 1 step.');

    const second = await runtime2.applyDraft({
      userId: USER_A,
      draftId: draft.id,
      idempotencyKey: 'req-123',
      executor: async () => {
        executions += 1;
        return 'Duplicate execution!';
      },
    });
    expect(second.alreadyApplied).toBe(true);
    expect(second.message).toBe('Added Ship prod with 1 step.');
    expect(executions).toBe(1);
  });

  it('rejects expired drafts', async () => {
    const db = await setupDb();
    openDbs.push(db);

    const runtime = new AgentRuntime(db);
    const draft = await runtime.createPreviewDraft({
      userId: USER_A,
      actionType: 'log_water',
      payload: { action: 'log_water' },
      ttlMs: -1000,
    });

    await expect(
      runtime.applyDraft({
        userId: USER_A,
        draftId: draft.id,
        executor: async () => 'ok',
      }),
    ).rejects.toThrow(/Prepare this preview again/);
  });

  it('runs multi-turn agent chat creating confirmation drafts for write tools', async () => {
    const db = await setupDb();
    openDbs.push(db);

    const mockFetch: typeof fetch = async () =>
      new Response(
        JSON.stringify({
          choices: [
            {
              finish_reason: 'stop',
              message: {
                content: JSON.stringify({
                  tool: 'create_task',
                  args: { title: 'Prepare release', steps: ['Verify CI'], priority: true },
                  reply: 'I drafted "Prepare release" for your confirmation.',
                }),
              },
            },
          ],
        }),
        { status: 200, headers: { 'Content-Type': 'application/json' } },
      );

    const runtime = new AgentRuntime(db, mockFetch);
    const thread = await runtime.createThread(USER_A, 'web', 'Release prep');
    const result = await runtime.chat({
      userId: USER_A,
      threadId: thread.id,
      userMessage: 'Add priority task Prepare release with step Verify CI',
      provider: 'deepseek',
      apiKey: 'sk-test12345678',
      readToolRunner: async () => ({}),
    });

    expect(result.createdDrafts).toHaveLength(1);
    expect(result.createdDrafts[0]!.actionType).toBe('create_task');
    expect(result.assistantMessage.content).toContain('Prepare release');

    const messages = await runtime.getThreadMessages(USER_A, thread.id);
    expect(messages).toHaveLength(2);
    expect(AGENT_TOOLS.create_task.tier).toBe('write_confirm');
    expect('send_whatsapp_reply' in AGENT_TOOLS).toBe(false);
  });

  it('verifies Nango & raw-body WhatsApp HMAC signatures, parses interactive/status payloads, and sends Cloud API messages', async () => {
    const rawBuf = Buffer.from(
      JSON.stringify({
        entry: [
          {
            changes: [
              {
                value: {
                  messages: [
                    { id: 'wamid.1', from: '27820000000', timestamp: '1796370000', type: 'text', text: { body: 'WATER' } },
                    {
                      id: 'wamid.2',
                      from: '27820000000',
                      timestamp: '1796370005',
                      type: 'interactive',
                      interactive: { type: 'button_reply', button_reply: { id: 'approve:draft-1', title: 'Confirm' } },
                    },
                  ],
                  statuses: [{ id: 'wamid.out.1', status: 'delivered', recipient_id: '27820000000' }],
                },
              },
            ],
          },
        ],
      }),
      'utf8',
    );
    const secret = 'super-webhook-secret';
    const digest = createHmac('sha256', secret).update(rawBuf).digest('hex');

    expect(verifyNangoWebhookSignature(rawBuf, digest, secret)).toBe(true);
    expect(verifyNangoWebhookSignature(rawBuf, 'bad', secret)).toBe(false);

    expect(verifyWhatsAppSignature(rawBuf, `sha256=${digest}`, secret)).toBe(true);
    expect(verifyWhatsAppSignature(rawBuf, digest, secret)).toBe(false);

    const parsed = parseWhatsAppWebhook(JSON.parse(rawBuf.toString('utf8')));
    expect(parsed.messages).toHaveLength(2);
    expect(parsed.messages[0]!.from).toBe('+27820000000');
    expect(parsed.messages[1]!.interactiveId).toBe('approve:draft-1');
    expect(parsed.statuses).toEqual([{ messageId: 'wamid.out.1', status: 'delivered', recipientId: '27820000000', error: undefined }]);

    const now = new Date('2026-12-04T12:00:00Z');
    expect(isServiceWindowOpen('2026-12-04T10:00:00Z', now)).toBe(true);
    expect(isServiceWindowOpen('2026-12-03T11:59:00Z', now)).toBe(false);

    const unconfigured = new WhatsAppCloudClient({});
    expect(unconfigured.configured).toBe(false);
    await expect(unconfigured.sendText({ to: '+27820000000', text: 'hi' })).rejects.toThrow(/not configured/i);

    const sentRequests: Array<{ url: string; body: any }> = [];
    const client = new WhatsAppCloudClient(
      { accessToken: 'wa-token', phoneNumberId: '123456789' },
      async (url, init) => {
        sentRequests.push({ url: String(url), body: JSON.parse(String(init?.body)) });
        return new Response(JSON.stringify({ messages: [{ id: 'wamid.sent.1' }] }), { status: 200 });
      },
    );
    const res = await client.sendInteractiveConfirm({ to: '+27820000000', bodyText: 'Confirm?', draftId: 'd-1' });
    expect(res.messageId).toBe('wamid.sent.1');
    expect(sentRequests[0]!.url).toBe('https://graph.facebook.com/v22.0/123456789/messages');
    expect(sentRequests[0]!.body.type).toBe('interactive');
    expect(sentRequests[0]!.body.interactive.action.buttons[0].reply.id).toBe('approve:d-1');
  });

  it('feeds read-tool results back to the LLM to synthesize grounded replies and encrypts secrets with HKDF v1 + legacy compat', async () => {
    const db = await setupDb();
    openDbs.push(db);

    const secretKey = 'strong-encryption-key-for-hkdf-test';
    const v1Cipher = encryptSecret('sk-live-secret', secretKey);
    expect(v1Cipher.startsWith('v1.')).toBe(true);
    expect(decryptSecret(v1Cipher, secretKey)).toBe('sk-live-secret');

    // Simulate legacy 3-part SHA-256 derived ciphertext
    const legacyKey = createHash('sha256').update(secretKey, 'utf8').digest();
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', legacyKey, iv);
    const enc = Buffer.concat([cipher.update('sk-legacy', 'utf8'), cipher.final()]);
    const legacyCipher = `${iv.toString('base64url')}.${cipher.getAuthTag().toString('base64url')}.${enc.toString('base64url')}`;
    expect(decryptSecret(legacyCipher, secretKey)).toBe('sk-legacy');
    expect(hashSessionToken('tok', 'pepper-a')).not.toBe(hashSessionToken('tok', 'pepper-b'));

    let llmCalls = 0;
    const mockFetch: typeof fetch = async (_url, init) => {
      llmCalls += 1;
      const body = JSON.parse(String(init?.body)) as { messages: Array<{ role: string; content: string }> };
      if (llmCalls === 1) {
        return new Response(
          JSON.stringify({
            choices: [
              {
                message: {
                  content: JSON.stringify({ tool: 'get_water_today', args: {}, reply: 'Checking water...' }),
                },
              },
            ],
          }),
          { status: 200 },
        );
      }
      const toolResultMsg = body.messages[body.messages.length - 1]!.content;
      expect(toolResultMsg).toContain('900');
      return new Response(
        JSON.stringify({
          choices: [{ message: { content: JSON.stringify({ reply: 'You have logged 900 ml today.' }) } }],
        }),
        { status: 200 },
      );
    };

    const runtime = new AgentRuntime(db, mockFetch);
    const thread = await runtime.createThread(USER_A, 'web', 'Water check');
    const result = await runtime.chat({
      userId: USER_A,
      threadId: thread.id,
      userMessage: 'How much water did I drink today?',
      provider: 'deepseek',
      apiKey: 'sk-test12345678',
      readToolRunner: async () => ({ total_ml: 900, count: 0 }),
    });

    expect(llmCalls).toBe(2);
    expect(result.assistantMessage.content).toBe('You have logged 900 ml today.');
    const msgs = await runtime.getThreadMessages(USER_A, thread.id);
    expect(msgs.map((m) => m.role)).toEqual(['user', 'tool', 'assistant']);
  });
});
