import type { FastifyInstance } from 'fastify';
import { loginSchema, registerSchema, updateProfileSchema } from '@goofy/core';
import { hashSessionToken, safeCompare, type Database } from '@goofy/db';
import type { AppConfig } from '../config.js';
import {
  authenticateUser,
  createSessionForUser,
  DESKTOP_COOKIE,
  extractBearerOrCookieToken,
  registerUser,
  requireUser,
  SESSION_COOKIE,
} from '../middleware/auth.js';

export function registerAuthRoutes(app: FastifyInstance, db: Database, config: AppConfig) {
  const cookieOpts = {
    path: '/',
    httpOnly: true,
    sameSite: 'lax' as const,
    secure: config.cookieSecure,
    maxAge: 30 * 24 * 60 * 60,
  };

  app.get('/desktop/boot', async (request, reply) => {
    if (!config.desktopAccessToken) {
      return reply.redirect('/');
    }
    const query = request.query as { token?: string };
    const provided = typeof query.token === 'string' ? query.token : '';
    if (!provided || !safeCompare(config.desktopAccessToken, provided)) {
      return reply.code(403).send({ error: 'Invalid desktop launch token.' });
    }
    reply.setCookie(DESKTOP_COOKIE, config.desktopAccessToken, {
      path: '/',
      httpOnly: true,
      sameSite: 'strict',
      secure: config.cookieSecure,
      maxAge: 24 * 60 * 60,
    });
    return reply.redirect('/');
  });

  app.get('/api/auth/session', async (request) => ({
    mode: config.mode,
    authenticated: Boolean(request.authUser),
    user: request.authUser,
  }));

  app.post(
    '/api/auth/register',
    { config: { rateLimit: { max: config.mode === 'cloud' ? 5 : 100, timeWindow: '1 minute' } } },
    async (request, reply) => {
      const body = registerSchema.parse(request.body);
      const user = await registerUser(db, {
        email: body.email,
        password: body.password,
        displayName: body.display_name,
        timezone: body.timezone,
      });
      const session = await createSessionForUser(db, user.id, config.authSecret);
      reply.setCookie(SESSION_COOKIE, session.token, cookieOpts);
      return reply.code(201).send({ user, token: session.token });
    },
  );

  app.post(
    '/api/auth/login',
    { config: { rateLimit: { max: config.mode === 'cloud' ? 10 : 200, timeWindow: '1 minute' } } },
    async (request, reply) => {
      const body = loginSchema.parse(request.body);
      const user = await authenticateUser(db, body.email, body.password);
      const session = await createSessionForUser(db, user.id, config.authSecret);
      reply.setCookie(SESSION_COOKIE, session.token, cookieOpts);
      return { user, token: session.token };
    },
  );

  app.post('/api/auth/logout', async (request, reply) => {
    const token = extractBearerOrCookieToken(request);
    if (token) {
      await db.query(`UPDATE sessions SET revoked_at = NOW() WHERE token_hash = $1`, [
        hashSessionToken(token, config.authSecret),
      ]);
    }
    reply.clearCookie(SESSION_COOKIE, { path: '/' });
    return { success: true };
  });

  app.get('/api/auth/me', async (request) => {
    const user = requireUser(request);
    return { user };
  });

  app.put('/api/auth/profile', async (request) => {
    const user = requireUser(request);
    const body = updateProfileSchema.parse(request.body);
    const sets: string[] = [];
    const params: unknown[] = [user.id];
    let idx = 2;
    if (body.display_name !== undefined) {
      sets.push(`display_name = $${idx++}`);
      params.push(body.display_name);
    }
    if (body.timezone !== undefined) {
      sets.push(`timezone = $${idx++}`);
      params.push(body.timezone);
    }
    if (sets.length > 0) {
      sets.push(`updated_at = NOW()`);
      await db.query(`UPDATE users SET ${sets.join(', ')} WHERE id = $1`, params);
    }
    const row = await db.queryOne<{ id: string; email: string; display_name: string; timezone: string; role: string }>(
      `SELECT id, email, display_name, timezone, role FROM users WHERE id = $1`,
      [user.id],
    );
    return {
      user: {
        id: row!.id,
        email: row!.email,
        displayName: row!.display_name,
        timezone: row!.timezone,
        role: row!.role,
      },
    };
  });
}
