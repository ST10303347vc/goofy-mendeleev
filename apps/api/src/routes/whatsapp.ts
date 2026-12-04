import { randomUUID } from 'node:crypto';
import type { FastifyInstance, FastifyRequest } from 'fastify';
import { z } from 'zod';
import { DomainError } from '@goofy/core';
import { parseWhatsAppWebhook, verifyWhatsAppSignature } from '@goofy/agent';
import type { Database } from '@goofy/db';
import type { AppConfig } from '../config.js';
import { requireUser } from '../middleware/auth.js';
import {
  generatePairingCode,
  getWhatsAppStatus,
  queueProactiveBriefingTemplate,
  unlinkWhatsApp,
  updateWhatsAppSettings,
} from '../services/whatsapp.js';

declare module 'fastify' {
  interface FastifyRequest {
    rawBody?: Buffer;
  }
}

const settingsBodySchema = z.object({
  status: z.enum(['active', 'paused']).optional(),
  daily_limit: z.number().int().min(1).max(100).optional(),
});

const proactiveBodySchema = z.object({
  template_name: z.string().trim().min(1).max(128).default('daily_briefing_utility'),
});

export function registerWhatsAppRoutes(app: FastifyInstance, db: Database, config: AppConfig) {
  // Encapsulated webhook plugin preserves exact wire Buffer for Meta X-Hub-Signature-256 verification.
  app.register(async function whatsappWebhookPlugin(scoped) {
    scoped.addContentTypeParser('application/json', { parseAs: 'buffer' }, (req: FastifyRequest, body: Buffer, done) => {
      req.rawBody = body;
      try {
        done(null, body.length > 0 ? JSON.parse(body.toString('utf8')) : {});
      } catch (err) {
        done(err as Error, undefined);
      }
    });

    scoped.get('/v1/webhooks/whatsapp', async (request, reply) => {
      if (!config.whatsappEnabled) {
        return reply.code(404).send({ error: 'WhatsApp integration is disabled.' });
      }
      const query = request.query as { 'hub.mode'?: string; 'hub.verify_token'?: string; 'hub.challenge'?: string };
      if (
        query['hub.mode'] === 'subscribe' &&
        config.whatsappVerifyToken &&
        query['hub.verify_token'] === config.whatsappVerifyToken
      ) {
        return reply.type('text/plain').send(query['hub.challenge'] || '');
      }
      return reply.code(403).send({ error: 'Verification failed.' });
    });

    scoped.post('/v1/webhooks/whatsapp', async (request, reply) => {
      if (!config.whatsappEnabled) {
        return reply.code(404).send({ error: 'WhatsApp integration is disabled.' });
      }
      const sig = request.headers['x-hub-signature-256'] as string | undefined;
      const raw = request.rawBody ?? Buffer.from(JSON.stringify(request.body ?? {}), 'utf8');
      if (!config.whatsappAppSecret || !verifyWhatsAppSignature(raw, sig, config.whatsappAppSecret)) {
        return reply.code(401).send({ error: 'Invalid WhatsApp webhook signature.' });
      }

      const { messages, statuses } = parseWhatsAppWebhook(request.body);
      for (const msg of messages) {
        await db.query(
          `INSERT INTO jobs (queue, payload, status, idempotency_key)
           VALUES ('whatsapp_inbound', $1::jsonb, 'queued', $2)
           ON CONFLICT (idempotency_key) DO NOTHING`,
          [JSON.stringify(msg), `wa:${msg.messageId || randomUUID()}`],
        );
      }
      for (const st of statuses) {
        await db.query(
          `UPDATE whatsapp_messages
           SET status = $2, error = COALESCE($3, error)
           WHERE wa_message_id = $1`,
          [st.messageId, st.status, st.error ?? null],
        );
      }
      return { received: messages.length, statuses: statuses.length };
    });
  });

  app.get('/v1/whatsapp/status', async (request) => {
    const user = requireUser(request);
    return getWhatsAppStatus(db, config, user.id);
  });

  app.post(
    '/v1/whatsapp/pairing-code',
    { config: { rateLimit: { max: config.mode === 'cloud' ? 6 : 60, timeWindow: '1 minute' } } },
    async (request, reply) => {
      const user = requireUser(request);
      const created = await generatePairingCode(db, user.id);
      return reply.code(201).send(created);
    },
  );

  app.delete('/v1/whatsapp/link', async (request) => {
    const user = requireUser(request);
    await unlinkWhatsApp(db, user.id);
    return { unlinked: true };
  });

  app.put('/v1/whatsapp/settings', async (request) => {
    const user = requireUser(request);
    const parsed = settingsBodySchema.safeParse(request.body ?? {});
    if (!parsed.success) throw new DomainError('Invalid WhatsApp settings.');
    return updateWhatsAppSettings(db, user.id, parsed.data);
  });

  app.post('/v1/whatsapp/proactive-briefing', async (request) => {
    const user = requireUser(request);
    const parsed = proactiveBodySchema.safeParse(request.body ?? {});
    if (!parsed.success) throw new DomainError('Invalid WhatsApp template name.');
    return queueProactiveBriefingTemplate(db, config, user.id, parsed.data.template_name);
  });
}
