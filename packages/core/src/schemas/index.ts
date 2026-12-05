import { z } from 'zod';
import { isValidTimezone } from '../timezone.js';

export const timezoneSchema = z.string().refine(isValidTimezone, 'Invalid IANA timezone.');

export const registerSchema = z.object({
  email: z.string().trim().email().max(254),
  password: z.string().min(8).max(256),
  display_name: z.string().trim().min(1).max(100).optional(),
  timezone: timezoneSchema.optional(),
});

export const loginSchema = z.object({
  email: z.string().trim().email().max(254),
  password: z.string().min(1).max(256),
});

export const updateProfileSchema = z.object({
  display_name: z.string().trim().min(1).max(100).optional(),
  timezone: timezoneSchema.optional(),
});

export const createTaskSchema = z.object({
  title: z.string().trim().min(1, 'Enter a task title.').max(1000),
  description: z.string().max(10000).nullable().optional(),
  parent_id: z.number().int().positive().nullable().optional(),
  repeat_interval: z.enum(['', 'daily', 'weekly', 'weekdays', 'quota']).nullable().optional(),
  is_priority: z.boolean().optional(),
  goal: z.string().max(180).nullable().optional(),
  planned_day: z.string().nullable().optional(),
  deadline: z.string().nullable().optional(),
  source_url: z.string().max(2048).nullable().optional(),
  duration_minutes: z.number().int().min(1).max(1440).nullable().optional(),
  race_points: z.number().int().min(0).max(10).optional(),
  schedule_days: z.array(z.number().int().min(0).max(6)).nullable().optional(),
  weekly_quota: z.number().int().min(1).max(7).nullable().optional(),
  schedule_paused: z.boolean().optional(),
});

export const createHabitSchema = z.object({
  title: z.string().trim().min(1, 'Enter a habit name and choose Build or Quit.').max(500),
  kind: z.enum(['build', 'quit']).default('quit'),
});

export const checkInHabitSchema = z.object({
  checked: z.boolean({ required_error: 'Check-in state must be true or false.' }),
});

export const raceStartSchema = z.object({
  target: z.number().int().min(1).max(1000).optional(),
  include_health: z.boolean().optional(),
});

export const racePauseSchema = z.object({
  paused: z.boolean(),
});

export const noteSchema = z.object({
  note: z.string().max(2000),
});

export const shoppingCreateSchema = z.object({
  name: z.string().trim().min(1, 'Enter a shopping item name.').max(500),
  level: z.union([z.number().int().min(1).max(10), z.string().regex(/^([1-9]|10)$/).transform(Number)]).default(1),
});

export const assistantProviderPutSchema = z.object({
  provider: z.enum(['deepseek', 'claude']),
  key: z.string().trim().min(8).max(260),
});

export const agentThreadCreateSchema = z.object({
  title: z.string().trim().min(1).max(200).optional(),
  channel: z.enum(['web', 'desktop', 'whatsapp']).default('web'),
});

export const agentChatMessageSchema = z.object({
  content: z.string().trim().min(1).max(4000),
  provider: z.enum(['deepseek', 'claude']).optional(),
});
