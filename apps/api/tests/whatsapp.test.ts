import { createHmac } from 'node:crypto';
import { afterEach, describe, expect, it } from 'vitest';
import { WhatsAppCloudClient } from '@goofy/agent';
import { buildApp, type AppInstance } from '../src/app.js';
import { processNextJob } from '../src/worker.js';

describe('@goofy/api direct Meta WhatsApp Business Cloud API integration', () => {
  const cleanups: Array<() => Promise<void>> = [];

  afterEach(async () => {
    while (cleanups.length > 0) {
      await cleanups.pop()!();
    }
  });

  function signBody(raw: string, secret: string): string {
    return 'sha256=' + createHmac('sha256', secret).update(raw, 'utf8').digest('hex');
  }

  it('reports safe disabled/unconfigured status when Meta keys are absent', async () => {
    const inst = await buildApp({ mode: 'local', dataDir: 'memory://', logLevel: 'silent' });
    cleanups.push(() => inst.close());

    const status = await inst.app.inject({ method: 'GET', url: '/v1/whatsapp/status' });
    expect(status.statusCode).toBe(200);
    expect(status.json()).toMatchObject({
      enabled: false,
      configured: false,
      linked: false,
      status: 'unlinked',
      service_window_open: false,
    });

    const hook = await inst.app.inject({
      method: 'GET',
      url: '/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=x&hub.challenge=123',
    });
    expect(hook.statusCode).toBe(404);
  });

  it('handles full pairing, raw-body HMAC, silent unlinked drop, WATER/STATUS/SUPPORT commands, interactive approval, 24h window & daily limit', async () => {
    const appSecret = 'meta-app-secret-32-chars-minimum';
    const verifyToken = 'meta-verify-token';
    const sentMessages: Array<Record<string, any>> = [];

    const inst: AppInstance = await buildApp({
      mode: 'local',
      dataDir: 'memory://',
      logLevel: 'silent',
      whatsappEnabled: true,
      whatsappAppSecret: appSecret,
      whatsappVerifyToken: verifyToken,
      whatsappAccessToken: 'meta-access-token',
      whatsappPhoneNumberId: '999888777',
      whatsappSupportContact: 'help@goofy.test',
    });
    cleanups.push(() => inst.close());

    const waClient = new WhatsAppCloudClient(
      {
        accessToken: inst.config.whatsappAccessToken,
        phoneNumberId: inst.config.whatsappPhoneNumberId,
        apiVersion: inst.config.whatsappApiVersion,
      },
      async (_url, init) => {
        sentMessages.push(JSON.parse(String(init?.body)));
        return new Response(JSON.stringify({ messages: [{ id: `wamid.out.${sentMessages.length}` }] }), { status: 200 });
      },
    );

    // 1. Webhook GET challenge
    const challengeOk = await inst.app.inject({
      method: 'GET',
      url: `/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=${verifyToken}&hub.challenge=CHALLENGE_99`,
    });
    expect(challengeOk.statusCode).toBe(200);
    expect(challengeOk.body).toBe('CHALLENGE_99');

    const challengeBad = await inst.app.inject({
      method: 'GET',
      url: `/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=wrong&hub.challenge=CHALLENGE_99`,
    });
    expect(challengeBad.statusCode).toBe(403);

    // 2. Pairing code generation capped at 3 pending codes
    const p1 = await inst.app.inject({ method: 'POST', url: '/v1/whatsapp/pairing-code' });
    const p2 = await inst.app.inject({ method: 'POST', url: '/v1/whatsapp/pairing-code' });
    const p3 = await inst.app.inject({ method: 'POST', url: '/v1/whatsapp/pairing-code' });
    const p4 = await inst.app.inject({ method: 'POST', url: '/v1/whatsapp/pairing-code' });
    expect(p1.statusCode).toBe(201);
    expect(p2.statusCode).toBe(201);
    expect(p3.statusCode).toBe(201);
    expect(p4.statusCode).toBe(429);
    const code = p1.json().code as string;

    const sendWebhook = async (payloadObj: unknown, rawOverride?: string, badSig = false) => {
      // Use non-canonical whitespace to verify exact rawBuffer HMAC matching
      const raw = rawOverride ?? `{ \n "entry" : ${JSON.stringify((payloadObj as any).entry)} }`;
      return inst.app.inject({
        method: 'POST',
        url: '/v1/webhooks/whatsapp',
        headers: {
          'content-type': 'application/json',
          'x-hub-signature-256': badSig ? 'sha256=deadbeef' : signBody(raw, appSecret),
        },
        payload: raw,
      });
    };

    // 3. Invalid HMAC rejected with 401
    const badHook = await sendWebhook({ entry: [] }, undefined, true);
    expect(badHook.statusCode).toBe(401);

    // 4. Unlinked sender random message -> silently ignored (0 outbound sends)
    const unknownRaw = {
      entry: [
        {
          changes: [
            {
              value: {
                messages: [{ id: 'wamid.unknown.1', from: '27829999999', timestamp: '1796370000', type: 'text', text: { body: 'Hello?' } }],
              },
            },
          ],
        },
      ],
    };
    expect((await sendWebhook(unknownRaw)).statusCode).toBe(200);
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    expect(sentMessages).toHaveLength(0);

    // 5. Unlinked sender sends LINK <CODE> -> binds phone and replies
    const linkPayload = {
      entry: [
        {
          changes: [
            {
              value: {
                messages: [{ id: 'wamid.link.1', from: '27821234567', timestamp: '1796370010', type: 'text', text: { body: `LINK ${code}` } }],
              },
            },
          ],
        },
      ],
    };
    expect((await sendWebhook(linkPayload)).statusCode).toBe(200);
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    expect(sentMessages).toHaveLength(1);
    expect(sentMessages[0]!.text.body).toContain('Linked to Goofy Mendeleev');

    const statusLinked = (await inst.app.inject({ method: 'GET', url: '/v1/whatsapp/status' })).json();
    expect(statusLinked.linked).toBe(true);
    expect(statusLinked.service_window_open).toBe(true);
    expect(statusLinked.phone_masked).toBe('+278***567');

    // 6. WATER command logs 150ml and deduplicates duplicate wa_message_id
    const waterPayload = {
      entry: [
        {
          changes: [
            {
              value: {
                messages: [{ id: 'wamid.water.1', from: '27821234567', timestamp: '1796370020', type: 'text', text: { body: 'WATER' } }],
              },
            },
          ],
        },
      ],
    };
    expect((await sendWebhook(waterPayload)).statusCode).toBe(200);
    expect((await sendWebhook(waterPayload)).statusCode).toBe(200); // duplicate idempotency_key ignored
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    expect(await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient })).toBe(false);
    expect(sentMessages).toHaveLength(2);
    expect(sentMessages[1]!.text.body).toContain('150 ml');

    // 7. STATUS & SUPPORT deterministic commands
    const statusAndSupport = {
      entry: [
        {
          changes: [
            {
              value: {
                messages: [
                  { id: 'wamid.st.1', from: '27821234567', timestamp: '1796370030', type: 'text', text: { body: 'STATUS' } },
                  { id: 'wamid.sup.1', from: '27821234567', timestamp: '1796370031', type: 'text', text: { body: 'SUPPORT' } },
                ],
              },
            },
          ],
        },
      ],
    };
    expect((await sendWebhook(statusAndSupport)).statusCode).toBe(200);
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    expect(sentMessages).toHaveLength(4);
    expect(sentMessages[2]!.text.body).toContain('Water: 150 ml');
    expect(sentMessages[3]!.text.body).toContain('help@goofy.test');

    // 8. Interactive button approval applies pending agent draft
    const userRes = await inst.app.inject({ method: 'GET', url: '/api/auth/me' });
    const userId = userRes.json().user.id as string;
    const draft = await inst.runtime.createPreviewDraft({
      userId,
      actionType: 'create_task',
      payload: { action: 'create_task', title: 'Buy hand wraps', steps: [], priority: false },
    });
    const approvePayload = {
      entry: [
        {
          changes: [
            {
              value: {
                messages: [
                  {
                    id: 'wamid.btn.1',
                    from: '27821234567',
                    timestamp: '1796370040',
                    type: 'interactive',
                    interactive: { type: 'button_reply', button_reply: { id: `approve:${draft.id}`, title: 'Confirm' } },
                  },
                ],
              },
            },
          ],
        },
      ],
    };
    expect((await sendWebhook(approvePayload)).statusCode).toBe(200);
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    expect(sentMessages).toHaveLength(5);
    expect(sentMessages[4]!.text.body).toContain('Added Buy hand wraps.');

    // 9. Stale 24h window blocks free-form outbound, while proactive Utility template still succeeds
    await inst.db.query(`UPDATE whatsapp_links SET last_inbound_at = NOW() - INTERVAL '25 hours' WHERE user_id = $1`, [
      userId,
    ]);
    const proactiveRes = await inst.app.inject({
      method: 'POST',
      url: '/v1/whatsapp/proactive-briefing',
      payload: { template_name: 'daily_briefing_utility' },
    });
    expect(proactiveRes.statusCode).toBe(200);
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    expect(sentMessages).toHaveLength(6);
    expect(sentMessages[5]!.type).toBe('template');
    expect(sentMessages[5]!.template.name).toBe('daily_briefing_utility');

    // 10. Daily outbound limit enforcement blocks extra sends
    await inst.app.inject({
      method: 'PUT',
      url: '/v1/whatsapp/settings',
      payload: { daily_limit: 1 },
    });
    const prevCount = sentMessages.length;
    await inst.app.inject({ method: 'POST', url: '/v1/whatsapp/proactive-briefing' });
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    expect(sentMessages).toHaveLength(prevCount);

    // 11. UNLINK sends confirmation message BEFORE deleting link row, and phone can be re-linked
    await inst.db.query(`UPDATE whatsapp_links SET daily_limit = 30 WHERE user_id = $1`, [userId]);
    const unlinkPayload = {
      entry: [
        {
          changes: [
            {
              value: {
                messages: [{ id: 'wamid.unlink.1', from: '27821234567', timestamp: '1796370050', type: 'text', text: { body: 'UNLINK' } }],
              },
            },
          ],
        },
      ],
    };
    expect((await sendWebhook(unlinkPayload)).statusCode).toBe(200);
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    expect(sentMessages[sentMessages.length - 1]!.text.body).toContain('Disconnected');
    const statusAfterUnlink = (await inst.app.inject({ method: 'GET', url: '/v1/whatsapp/status' })).json();
    expect(statusAfterUnlink.linked).toBe(false);

    // Re-link another user to the same phone number without unique-constraint failure
    const userBId = '33333333-3333-4333-8333-333333333333';
    await inst.db.query(
      `INSERT INTO users (id, email, password_hash, display_name, timezone) VALUES ($1, 'b@test.local', 'scrypt:a:b', 'User B', 'UTC')`,
      [userBId],
    );
    const relinkCode = (await inst.app.inject({ method: 'POST', url: '/v1/whatsapp/pairing-code' })).json().code as string;
    const relink1 = {
      entry: [{ changes: [{ value: { messages: [{ id: 'wamid.relink.1', from: '27821234567', timestamp: '1796370060', type: 'text', text: { body: `LINK ${relinkCode}` } }] } }] }],
    };
    await sendWebhook(relink1);
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });

    const { generatePairingCode } = await import('../src/services/whatsapp.js');
    const codeB = (await generatePairingCode(inst.db, userBId)).code;
    const relink2 = {
      entry: [{ changes: [{ value: { messages: [{ id: 'wamid.relink.2', from: '27821234567', timestamp: '1796370070', type: 'text', text: { body: `LINK ${codeB}` } }] } }] }],
    };
    await sendWebhook(relink2);
    await processNextJob(inst.db, { config: inst.config, runtime: inst.runtime, waClient });
    const statusA = (await inst.app.inject({ method: 'GET', url: '/v1/whatsapp/status' })).json();
    expect(statusA.linked).toBe(false);
  });
});
