import { randomUUID } from 'node:crypto';
import type { FastifyReply, FastifyRequest } from 'fastify';
import { DomainError, systemTimezone } from '@goofy/core';
import { hashPassword, hashSessionToken, randomToken, safeCompare, verifyPassword, type Database } from '@goofy/db';
import type { AppConfig } from '../config.js';

export interface AuthUser {
  id: string;
  email: string;
  displayName: string;
  timezone: string;
  role: string;
}

declare module 'fastify' {
  interface FastifyRequest {
    authUser: AuthUser | null;
  }
}

export const SESSION_COOKIE = 'goofy_session';
export const DESKTOP_COOKIE = 'goofy_desktop';
const SESSION_TTL_MS = 30 * 24 * 60 * 60 * 1000;
const MUTATION_METHODS = new Set(['POST', 'PUT', 'PATCH', 'DELETE']);
const CSRF_EXEMPT_PATHS = new Set(['/v1/webhooks/nango', '/v1/webhooks/whatsapp']);
const DESKTOP_OPEN_PATHS = new Set(['/healthz', '/readyz', '/desktop/boot']);

export async function ensureLocalUser(db: Database): Promise<AuthUser> {
  const email = 'local@goofy.local';
  const existing = await db.queryOne<{
    id: string;
    email: string;
    display_name: string;
    timezone: string;
    role: string;
  }>(`SELECT id, email, display_name, timezone, role FROM users WHERE email = $1`, [email]);
  if (existing) {
    return {
      id: existing.id,
      email: existing.email,
      displayName: existing.display_name,
      timezone: existing.timezone,
      role: existing.role,
    };
  }
  const id = randomUUID();
  const tz = systemTimezone();
  const pw = await hashPassword(randomToken(24));
  await db.transaction(async (tx) => {
    await tx.query(
      `INSERT INTO users (id, email, password_hash, display_name, timezone, role)
       VALUES ($1, $2, $3, 'Local Athlete', $4, 'user')
       ON CONFLICT (email) DO NOTHING`,
      [id, email, pw, tz],
    );
    await tx.query(
      `INSERT INTO user_balances (user_id)
       SELECT id FROM users WHERE email = $1
       ON CONFLICT (user_id) DO NOTHING`,
      [email],
    );
  });
  const row = await db.queryOne<{
    id: string;
    email: string;
    display_name: string;
    timezone: string;
    role: string;
  }>(`SELECT id, email, display_name, timezone, role FROM users WHERE email = $1`, [email]);
  return {
    id: row!.id,
    email: row!.email,
    displayName: row!.display_name,
    timezone: row!.timezone,
    role: row!.role,
  };
}

export async function createSessionForUser(
  db: Database,
  userId: string,
  authSecret: string,
): Promise<{ token: string; expiresAt: Date }> {
  const token = randomToken(32);
  const tokenHash = hashSessionToken(token, authSecret);
  const expiresAt = new Date(Date.now() + SESSION_TTL_MS);
  await db.query(
    `INSERT INTO sessions (id, user_id, token_hash, expires_at) VALUES ($1, $2, $3, $4)`,
    [randomUUID(), userId, tokenHash, expiresAt.toISOString()],
  );
  return { token, expiresAt };
}

export async function resolveSessionToken(
  db: Database,
  token: string,
  authSecret: string,
): Promise<AuthUser | null> {
  const row = await db.queryOne<{
    id: string;
    email: string;
    display_name: string;
    timezone: string;
    role: string;
    expires_at: string;
    revoked_at: string | null;
  }>(
    `SELECT u.id, u.email, u.display_name, u.timezone, u.role, s.expires_at, s.revoked_at
     FROM sessions s JOIN users u ON u.id = s.user_id
     WHERE s.token_hash = $1`,
    [hashSessionToken(token, authSecret)],
  );
  if (!row || row.revoked_at) return null;
  if (Date.parse(row.expires_at) <= Date.now()) return null;
  return {
    id: row.id,
    email: row.email,
    displayName: row.display_name,
    timezone: row.timezone,
    role: row.role,
  };
}

export async function registerUser(
  db: Database,
  input: { email: string; password: string; displayName?: string; timezone?: string },
): Promise<AuthUser> {
  const email = input.email.trim().toLowerCase();
  const dup = await db.queryOne<{ id: string }>(`SELECT id FROM users WHERE email = $1`, [email]);
  if (dup) {
    throw new DomainError('An account with that email already exists.', 409, 'EMAIL_EXISTS');
  }
  const id = randomUUID();
  const pwHash = await hashPassword(input.password);
  const tz = input.timezone || 'UTC';
  const displayName = input.displayName || email.split('@')[0] || 'User';
  await db.transaction(async (tx) => {
    await tx.query(
      `INSERT INTO users (id, email, password_hash, display_name, timezone, role)
       VALUES ($1, $2, $3, $4, $5, 'user')`,
      [id, email, pwHash, displayName, tz],
    );
    await tx.query(`INSERT INTO user_balances (user_id) VALUES ($1)`, [id]);
  });
  return { id, email, displayName, timezone: tz, role: 'user' };
}

export async function authenticateUser(db: Database, email: string, password: string): Promise<AuthUser> {
  const row = await db.queryOne<{
    id: string;
    email: string;
    password_hash: string;
    display_name: string;
    timezone: string;
    role: string;
  }>(`SELECT id, email, password_hash, display_name, timezone, role FROM users WHERE email = $1`, [
    email.trim().toLowerCase(),
  ]);
  if (!row || !(await verifyPassword(password, row.password_hash))) {
    throw new DomainError('Invalid email or password.', 401, 'INVALID_CREDENTIALS');
  }
  return {
    id: row.id,
    email: row.email,
    displayName: row.display_name,
    timezone: row.timezone,
    role: row.role,
  };
}

const PUBLIC_PATHS = new Set([
  '/healthz',
  '/readyz',
  '/desktop/boot',
  '/api/auth/session',
  '/api/auth/register',
  '/api/auth/login',
  '/api/auth/logout',
  '/api/windows-health',
  '/api/hello/status',
  '/v1/webhooks/nango',
  '/v1/webhooks/whatsapp',
]);

function hasBearerHeader(request: FastifyRequest): boolean {
  const authHeader = request.headers.authorization;
  return typeof authHeader === 'string' && authHeader.toLowerCase().startsWith('bearer ') && authHeader.slice(7).trim().length > 0;
}

function isAllowedOrigin(origin: string, request: FastifyRequest, corsOrigins: string[]): boolean {
  const host = typeof request.headers.host === 'string' ? request.headers.host : '';
  if (host && (origin === `http://${host}` || origin === `https://${host}`)) {
    return true;
  }
  return corsOrigins.includes(origin);
}

export function extractBearerOrCookieToken(request: FastifyRequest): string | null {
  const authHeader = request.headers.authorization;
  if (typeof authHeader === 'string' && authHeader.toLowerCase().startsWith('bearer ')) {
    const token = authHeader.slice(7).trim();
    if (token) return token;
  }
  const cookieToken = request.cookies?.[SESSION_COOKIE];
  return typeof cookieToken === 'string' && cookieToken.length > 0 ? cookieToken : null;
}

export function createAuthHook(db: Database, config: AppConfig, localUserPromise: Promise<AuthUser | null>) {
  return async function authHook(request: FastifyRequest, reply: FastifyReply) {
    request.authUser = null;
    const path = request.url.split('?')[0] || '/';

    if (config.desktopAccessToken && !DESKTOP_OPEN_PATHS.has(path)) {
      const headerToken = request.headers['x-goofy-desktop'];
      const cookieToken = request.cookies?.[DESKTOP_COOKIE];
      const provided = typeof headerToken === 'string' ? headerToken : typeof cookieToken === 'string' ? cookieToken : '';
      if (!provided || !safeCompare(config.desktopAccessToken, provided)) {
        return reply.code(403).send({ error: 'Open Goofy Mendeleev from its desktop launcher.' });
      }
    }

    const isApiRoute = path.startsWith('/api/') || path.startsWith('/v1/');
    if (!isApiRoute) return;

    if (MUTATION_METHODS.has(request.method) && !CSRF_EXEMPT_PATHS.has(path) && !hasBearerHeader(request)) {
      const secFetchSite = request.headers['sec-fetch-site'];
      if (typeof secFetchSite === 'string' && secFetchSite !== 'same-origin' && secFetchSite !== 'none') {
        return reply.code(403).send({ error: 'Cross-site request blocked.' });
      }
      const origin = request.headers.origin;
      if (typeof origin === 'string' && !isAllowedOrigin(origin, request, config.corsOrigins)) {
        return reply.code(403).send({ error: 'Cross-origin request blocked.' });
      }
    }

    const token = extractBearerOrCookieToken(request);
    if (token) {
      request.authUser = await resolveSessionToken(db, token, config.authSecret);
    }

    if (!request.authUser && config.mode === 'local') {
      request.authUser = await localUserPromise;
    }

    if (PUBLIC_PATHS.has(path)) return;

    if (!request.authUser) {
      return reply.code(401).send({ error: 'Authentication required.' });
    }
  };
}

export function requireUser(request: FastifyRequest): AuthUser {
  if (!request.authUser) {
    throw new DomainError('Authentication required.', 401, 'UNAUTHORIZED');
  }
  return request.authUser;
}
