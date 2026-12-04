import { createHmac, timingSafeEqual } from 'node:crypto';
import { DomainError } from '@goofy/core';
import type { FetchLike } from './providers.js';

export const WHATSAPP_DEFAULT_API_VERSION = 'v22.0';
export const WHATSAPP_SERVICE_WINDOW_MS = 24 * 60 * 60 * 1000;

export const WHATSAPP_TASK_SCOPED_SYSTEM_PROMPT = `You are the Goofy Mendeleev product assistant on WhatsApp.
Your scope is strictly limited to the user's Goofy Mendeleev workspace: tasks, steps, priorities, build/quit habits, daily hydration, workout logs, weekly race progress, and daily briefings.
If the user asks for general-purpose AI chat unrelated to Goofy Mendeleev (such as coding help, general trivia, essays, or unrelated advice), politely decline and explain that this WhatsApp channel only assists with Goofy Mendeleev tracking and account support.
If the user asks for human support or reports an account/billing issue, advise them to reply SUPPORT.`;

export interface WhatsAppInboundMessage {
  messageId: string;
  from: string;
  waId: string;
  type: 'text' | 'interactive';
  text: string;
  interactiveId?: string;
  receivedAt: string;
}

export interface WhatsAppStatusUpdate {
  messageId: string;
  status: string;
  recipientId?: string;
  error?: string;
}

export interface WhatsAppCloudConfig {
  accessToken?: string;
  phoneNumberId?: string;
  apiVersion?: string;
}

export function normalizeE164(raw: string): string {
  const digits = raw.replace(/\D/g, '');
  if (!digits || digits.length < 6 || digits.length > 16) {
    throw new DomainError('Invalid WhatsApp phone number.', 400, 'INVALID_PHONE');
  }
  return `+${digits}`;
}

export function maskPhoneE164(phone: string): string {
  if (phone.length <= 6) return '***';
  return `${phone.slice(0, 4)}***${phone.slice(-3)}`;
}

export function isServiceWindowOpen(
  lastInboundAt: string | Date | null | undefined,
  now = new Date(),
): boolean {
  if (!lastInboundAt) return false;
  const ms = lastInboundAt instanceof Date ? lastInboundAt.getTime() : Date.parse(lastInboundAt);
  if (!Number.isFinite(ms)) return false;
  const age = now.getTime() - ms;
  return age >= 0 && age < WHATSAPP_SERVICE_WINDOW_MS;
}

/**
 * Verifies Meta WhatsApp Business Cloud API webhook `X-Hub-Signature-256` against exact raw wire bytes.
 */
export function verifyWhatsAppSignature(
  rawBody: string | Buffer,
  signatureHeader: string | undefined,
  appSecret: string,
): boolean {
  if (!signatureHeader || !appSecret) return false;
  if (!signatureHeader.startsWith('sha256=')) return false;
  const provided = signatureHeader.slice('sha256='.length).trim();
  const expected = createHmac('sha256', appSecret).update(rawBody).digest('hex');
  const a = Buffer.from(expected, 'utf8');
  const b = Buffer.from(provided, 'utf8');
  return a.length === b.length && timingSafeEqual(a, b);
}

export function parseWhatsAppWebhook(payload: unknown): {
  messages: WhatsAppInboundMessage[];
  statuses: WhatsAppStatusUpdate[];
} {
  const messages: WhatsAppInboundMessage[] = [];
  const statuses: WhatsAppStatusUpdate[] = [];
  if (!payload || typeof payload !== 'object') return { messages, statuses };

  const p = payload as { entry?: Array<{ changes?: Array<{ value?: any }> }> };
  for (const entry of p.entry || []) {
    for (const change of entry.changes || []) {
      const value = change.value;
      if (!value || typeof value !== 'object') continue;

      if (Array.isArray(value.messages)) {
        for (const msg of value.messages) {
          if (!msg || typeof msg.from !== 'string') continue;
          const waId = msg.from.replace(/\D/g, '');
          if (!waId) continue;
          const from = `+${waId}`;
          const receivedAt = new Date(Number(msg.timestamp || Date.now() / 1000) * 1000).toISOString();
          const messageId = String(msg.id || '');

          if (msg.type === 'text' && typeof msg.text?.body === 'string') {
            messages.push({
              messageId,
              from,
              waId,
              type: 'text',
              text: msg.text.body,
              receivedAt,
            });
          } else if (msg.type === 'interactive' && msg.interactive?.type === 'button_reply') {
            const reply = msg.interactive.button_reply;
            if (typeof reply?.id === 'string') {
              messages.push({
                messageId,
                from,
                waId,
                type: 'interactive',
                text: typeof reply.title === 'string' ? reply.title : reply.id,
                interactiveId: reply.id,
                receivedAt,
              });
            }
          }
        }
      }

      if (Array.isArray(value.statuses)) {
        for (const st of value.statuses) {
          if (!st || typeof st.id !== 'string' || typeof st.status !== 'string') continue;
          const firstErr = Array.isArray(st.errors) && st.errors[0] ? String(st.errors[0].message || st.errors[0].title || '') : undefined;
          statuses.push({
            messageId: st.id,
            status: st.status,
            recipientId: typeof st.recipient_id === 'string' ? st.recipient_id : undefined,
            error: firstErr || undefined,
          });
        }
      }
    }
  }

  return { messages, statuses };
}

export class WhatsAppCloudClient {
  private readonly accessToken?: string;
  private readonly phoneNumberId?: string;
  private readonly apiVersion: string;
  private readonly fetchImpl: FetchLike;

  constructor(config: WhatsAppCloudConfig, fetchImpl: FetchLike = fetch) {
    this.accessToken = config.accessToken || undefined;
    this.phoneNumberId = config.phoneNumberId || undefined;
    this.apiVersion = config.apiVersion || WHATSAPP_DEFAULT_API_VERSION;
    this.fetchImpl = fetchImpl;
  }

  get configured(): boolean {
    return Boolean(this.accessToken && this.phoneNumberId);
  }

  private async postMessages(body: Record<string, unknown>): Promise<{ messageId?: string }> {
    if (!this.accessToken || !this.phoneNumberId) {
      throw new DomainError(
        'WhatsApp Cloud API credentials (WHATSAPP_ACCESS_TOKEN, WHATSAPP_PHONE_NUMBER_ID) are not configured yet.',
        503,
        'WHATSAPP_UNCONFIGURED',
      );
    }
    const url = `https://graph.facebook.com/${this.apiVersion}/${this.phoneNumberId}/messages`;
    const response = await this.fetchImpl(url, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${this.accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(body),
    });
    if (!response.ok) {
      const detail = await response.text().catch(() => '');
      throw new DomainError(`WhatsApp Cloud API request failed (${response.status}): ${detail.slice(0, 200)}`, 502, 'WHATSAPP_API_ERROR');
    }
    const json = (await response.json().catch(() => ({}))) as { messages?: Array<{ id?: string }> };
    return { messageId: json.messages?.[0]?.id };
  }

  async sendText(options: { to: string; text: string; replyToMessageId?: string }): Promise<{ messageId?: string }> {
    const payload: Record<string, unknown> = {
      messaging_product: 'whatsapp',
      recipient_type: 'individual',
      to: options.to.replace(/^\+/, ''),
      type: 'text',
      text: { body: options.text.slice(0, 4096), preview_url: false },
    };
    if (options.replyToMessageId) {
      payload['context'] = { message_id: options.replyToMessageId };
    }
    return this.postMessages(payload);
  }

  async sendInteractiveConfirm(options: {
    to: string;
    bodyText: string;
    draftId: string;
  }): Promise<{ messageId?: string }> {
    return this.postMessages({
      messaging_product: 'whatsapp',
      recipient_type: 'individual',
      to: options.to.replace(/^\+/, ''),
      type: 'interactive',
      interactive: {
        type: 'button',
        body: { text: options.bodyText.slice(0, 1024) },
        action: {
          buttons: [
            { type: 'reply', reply: { id: `approve:${options.draftId}`, title: 'Confirm' } },
            { type: 'reply', reply: { id: `reject:${options.draftId}`, title: 'Cancel' } },
          ],
        },
      },
    });
  }

  async sendTemplate(options: {
    to: string;
    templateName: string;
    languageCode?: string;
    bodyParameters?: string[];
  }): Promise<{ messageId?: string }> {
    const template: Record<string, unknown> = {
      name: options.templateName,
      language: { code: options.languageCode || 'en_US' },
    };
    if (options.bodyParameters && options.bodyParameters.length > 0) {
      template['components'] = [
        {
          type: 'body',
          parameters: options.bodyParameters.map((text) => ({ type: 'text', text })),
        },
      ];
    }
    return this.postMessages({
      messaging_product: 'whatsapp',
      recipient_type: 'individual',
      to: options.to.replace(/^\+/, ''),
      type: 'template',
      template,
    });
  }

  async markAsRead(waMessageId: string): Promise<void> {
    if (!this.configured || !waMessageId) return;
    await this.postMessages({
      messaging_product: 'whatsapp',
      status: 'read',
      message_id: waMessageId,
    });
  }
}
