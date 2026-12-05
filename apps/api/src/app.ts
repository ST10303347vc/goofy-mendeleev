import { randomUUID } from 'node:crypto';
import { existsSync } from 'node:fs';
import Fastify from 'fastify';
import cookie from '@fastify/cookie';
import cors from '@fastify/cors';
import helmet from '@fastify/helmet';
import multipart from '@fastify/multipart';
import rateLimit from '@fastify/rate-limit';
import fastifyStatic from '@fastify/static';
import { ZodError } from 'zod';
import { DomainError } from '@goofy/core';
import { AgentRuntime } from '@goofy/agent';
import { createDatabase, runMigrations, type Database } from '@goofy/db';
import { loadConfig, localStateDir, type AppConfig } from './config.js';
import { createAuthHook, ensureLocalUser, type AuthUser } from './middleware/auth.js';
import { writeLockedProgressFile } from './services/balances.js';
import { registerAuthRoutes } from './routes/auth.js';
import { registerTrackerRoutes } from './routes/tracker.js';
import { registerTrainingRoutes } from './routes/training.js';
import { registerAgentRoutes } from './routes/agent.js';
import { registerIntegrationRoutes } from './routes/integrations.js';
import { registerWhatsAppRoutes } from './routes/whatsapp.js';

export interface AppInstance {
  app: ReturnType<typeof Fastify>;
  db: Database;
  config: AppConfig;
  runtime: AgentRuntime;
  syncLockedProgress(): Promise<void>;
  close(): Promise<void>;
}

export async function buildApp(
  configOverrides: Partial<AppConfig> = {},
  existingDb?: Database,
): Promise<AppInstance> {
  const effectiveOverrides =
    existingDb && configOverrides.dataDir === undefined && configOverrides.databaseUrl === undefined
      ? { dataDir: 'memory://', ...configOverrides }
      : configOverrides;
  const config = loadConfig(effectiveOverrides);
  const db = existingDb ?? (await createDatabase({ connectionString: config.databaseUrl, dataDir: config.dataDir }));
  await runMigrations(db);

  const localUser: AuthUser | null =
    config.mode === 'local' ? await ensureLocalUser(db) : null;
  const localUserPromise = Promise.resolve(localUser);

  const app = Fastify({
    logger:
      config.logLevel === 'silent'
        ? false
        : {
            level: config.logLevel,
            redact: ['req.headers.authorization', 'req.headers.cookie', 'req.headers["x-goofy-desktop"]'],
          },
    requestIdHeader: 'x-request-id',
    genReqId: (req) => (req.headers['x-request-id'] as string) || randomUUID(),
    bodyLimit: 8 * 1024 * 1024,
  });

  const corsOrigin =
    config.mode === 'local' && config.port === 0 && !process.env['CORS_ORIGINS']
      ? [/^http:\/\/(127\.0\.0\.1|localhost):\d+$/]
      : config.corsOrigins;

  await app.register(cookie);
  await app.register(cors, {
    origin: corsOrigin,
    credentials: true,
  });
  await app.register(helmet, {
    contentSecurityPolicy: {
      directives: {
        defaultSrc: ["'self'"],
        scriptSrc: ["'self'", "'unsafe-inline'", "'unsafe-eval'"],
        styleSrc: ["'self'", "'unsafe-inline'"],
        imgSrc: ["'self'", 'data:', 'blob:'],
        mediaSrc: ["'self'", 'blob:'],
        connectSrc: ["'self'"],
        frameAncestors: ["'none'"],
        objectSrc: ["'none'"],
        baseUri: ["'none'"],
        formAction: ["'self'"],
        upgradeInsecureRequests: config.mode === 'cloud' ? [] : null,
      },
    },
    hsts: config.mode === 'cloud' ? undefined : false,
    frameguard: { action: 'deny' },
  });
  await app.register(multipart, { limits: { fileSize: 16 * 1024 * 1024 } });
  await app.register(rateLimit, {
    max: config.mode === 'cloud' ? 200 : 2000,
    timeWindow: '1 minute',
  });

  app.addHook('onSend', async (request, reply) => {
    reply.header('X-Request-Id', request.id);
    if (request.url.startsWith('/api/') || request.url.startsWith('/v1/')) {
      reply.header('Cache-Control', 'no-store');
    }
  });

  app.addHook('preHandler', createAuthHook(db, config, localUserPromise));

  app.setErrorHandler((error, request, reply) => {
    if (error instanceof DomainError) {
      return reply.code(error.statusCode).send({ error: error.message, code: error.code });
    }
    if (error instanceof ZodError) {
      return reply.code(400).send({ error: error.errors[0]?.message || 'Invalid request payload.', code: 'VALIDATION_ERROR' });
    }
    request.log.error(error);
    return reply.code(500).send({ error: 'Internal server error.', code: 'INTERNAL_ERROR' });
  });

  app.get('/healthz', async () => ({ status: 'ok', mode: config.mode }));
  app.get('/readyz', async (_request, reply) => {
    try {
      await db.ping();
      return { status: 'ready', driver: db.driver };
    } catch {
      return reply.code(503).send({ status: 'not_ready' });
    }
  });

  const runtime = new AgentRuntime(db);
  registerAuthRoutes(app, db, config);
  registerTrackerRoutes(app, db);
  registerTrainingRoutes(app, db, config);
  registerAgentRoutes(app, db, config, runtime);
  registerIntegrationRoutes(app, db, config);
  registerWhatsAppRoutes(app, db, config);

  if (existsSync(config.webLegacyDir)) {
    await app.register(fastifyStatic, {
      root: config.webLegacyDir,
      prefix: '/',
      index: ['index.html'],
    });
  }

  const stateDir = localStateDir(config);
  let closing = false;
  let syncQueue: Promise<void> = Promise.resolve();

  const syncLockedProgress = (): Promise<void> => {
    if (!stateDir || closing) return Promise.resolve();
    const next = syncQueue.then(async () => {
      if (closing) return;
      const localUser = await localUserPromise;
      if (!localUser || closing) return;
      await writeLockedProgressFile(db, localUser.id, stateDir);
    });
    syncQueue = next.catch(() => undefined);
    return next;
  };

  if (stateDir) {
    app.addHook('onResponse', async (request, reply) => {
      if (closing || reply.statusCode >= 400) return;
      const path = request.url.split('?')[0] || '/';
      const isReadSync = path === '/api/dashboard' || path === '/api/public-progress' || path === '/api/stats';
      const isMutationSync = path.startsWith('/api/') && ['POST', 'PUT', 'PATCH', 'DELETE'].includes(request.method);
      if (isReadSync || isMutationSync) {
        void syncLockedProgress().catch(() => undefined);
      }
    });
  }

  return {
    app,
    db,
    config,
    runtime,
    syncLockedProgress,
    async close() {
      await syncQueue;
      await syncLockedProgress().catch(() => undefined);
      closing = true;
      await app.close();
      if (!existingDb) {
        await db.close();
      }
    },
  };
}
