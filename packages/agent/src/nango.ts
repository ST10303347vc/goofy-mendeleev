import { createHmac, timingSafeEqual } from 'node:crypto';
import { DomainError } from '@goofy/core';
import type { FetchLike } from './providers.js';

export interface NangoConfig {
  secretKey?: string;
  baseUrl: string;
}

export function verifyNangoWebhookSignature(rawBody: string | Buffer, signature: string | undefined, secret: string): boolean {
  if (!signature || !secret) return false;
  const expected = createHmac('sha256', secret).update(rawBody).digest('hex');
  const cleanSig = signature.replace(/^sha256=/i, '').trim();
  const a = Buffer.from(expected, 'utf8');
  const b = Buffer.from(cleanSig, 'utf8');
  return a.length === b.length && timingSafeEqual(a, b);
}

export class NangoAdapter {
  private readonly secretKey?: string;
  private readonly baseUrl: string;
  private readonly fetchImpl: FetchLike;

  constructor(config: NangoConfig, fetchImpl: FetchLike = fetch) {
    this.secretKey = config.secretKey || undefined;
    this.baseUrl = config.baseUrl.replace(/\/+$/, '');
    this.fetchImpl = fetchImpl;
  }

  get configured(): boolean {
    return Boolean(this.secretKey);
  }

  async createConnectSession(options: {
    endUserId: string;
    endUserEmail?: string;
    allowedIntegrations: string[];
  }): Promise<{ token: string; expires_at?: string }> {
    if (!this.secretKey) {
      throw new DomainError('Nango integration hub is not configured on this server yet.', 503, 'NANGO_UNCONFIGURED');
    }
    const response = await this.fetchImpl(`${this.baseUrl}/connect/sessions`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${this.secretKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        end_user: {
          id: options.endUserId,
          email: options.endUserEmail,
        },
        allowed_integrations: options.allowedIntegrations,
      }),
    });
    if (!response.ok) {
      throw new DomainError('Could not create Nango connect session.', 502, 'NANGO_ERROR');
    }
    const body = (await response.json()) as { data?: { token?: string; expires_at?: string } };
    if (!body.data?.token) {
      throw new DomainError('Nango returned an invalid connect session.', 502, 'NANGO_ERROR');
    }
    return { token: body.data.token, expires_at: body.data.expires_at };
  }

  async proxyGet<T = unknown>(providerConfigKey: string, connectionId: string, endpoint: string): Promise<T> {
    if (!this.secretKey) {
      throw new DomainError('Nango integration hub is not configured on this server yet.', 503, 'NANGO_UNCONFIGURED');
    }
    const cleanEndpoint = endpoint.startsWith('/') ? endpoint : `/${endpoint}`;
    const response = await this.fetchImpl(`${this.baseUrl}/proxy${cleanEndpoint}`, {
      method: 'GET',
      headers: {
        Authorization: `Bearer ${this.secretKey}`,
        'Provider-Config-Key': providerConfigKey,
        'Connection-Id': connectionId,
      },
    });
    if (!response.ok) {
      throw new DomainError('Nango proxy request failed.', 502, 'NANGO_PROXY_ERROR');
    }
    return (await response.json()) as T;
  }
}
