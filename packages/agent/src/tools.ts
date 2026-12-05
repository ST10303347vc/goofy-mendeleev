import { z } from 'zod';

export type ToolSafetyTier = 'read' | 'write_confirm' | 'external_confirm';

export interface AgentToolDef<TArgs extends z.ZodTypeAny = z.ZodTypeAny> {
  name: string;
  description: string;
  tier: ToolSafetyTier;
  schema: TArgs;
}

export const AGENT_TOOLS = {
  get_dashboard_summary: {
    name: 'get_dashboard_summary',
    description: 'Read current tasks, habits, water, stats, and weekly race summary for the user.',
    tier: 'read',
    schema: z.object({}),
  },
  list_tasks: {
    name: 'list_tasks',
    description: 'List open and completed tasks with their steps.',
    tier: 'read',
    schema: z.object({ include_completed: z.boolean().optional() }),
  },
  list_habits: {
    name: 'list_habits',
    description: 'List build and quit habits with streaks and today status.',
    tier: 'read',
    schema: z.object({}),
  },
  get_water_today: {
    name: 'get_water_today',
    description: 'Read today hydration volume, completed bottles, and tier progress.',
    tier: 'read',
    schema: z.object({}),
  },
  get_race_status: {
    name: 'get_race_status',
    description: 'Read current weekly race pace, target, earned points, and next suggested action.',
    tier: 'read',
    schema: z.object({}),
  },
  create_task: {
    name: 'create_task',
    description: 'Create a new task with optional steps and priority placement.',
    tier: 'write_confirm',
    schema: z.object({
      title: z.string().trim().min(1).max(500),
      steps: z.array(z.string().trim().min(1).max(180)).max(12).default([]),
      priority: z.boolean().default(false),
    }),
  },
  append_steps: {
    name: 'append_steps',
    description: 'Append reviewed steps to an existing open task.',
    tier: 'write_confirm',
    schema: z.object({
      task_id: z.number().int().positive(),
      title: z.string().trim().min(1).max(500),
      steps: z.array(z.string().trim().min(1).max(180)).min(1).max(12),
    }),
  },
  priority: {
    name: 'priority',
    description: 'Move an open task into one of the four Priority slots.',
    tier: 'write_confirm',
    schema: z.object({
      task_id: z.number().int().positive(),
      title: z.string().trim().min(1).max(500),
    }),
  },
  complete_task: {
    name: 'complete_task',
    description: 'Mark a task completed or reopened.',
    tier: 'write_confirm',
    schema: z.object({
      task_id: z.number().int().positive(),
      completed: z.boolean().default(true),
    }),
  },
  log_water: {
    name: 'log_water',
    description: 'Log one 150 ml water step.',
    tier: 'write_confirm',
    schema: z.object({}),
  },
  check_in_habit: {
    name: 'check_in_habit',
    description: 'Check in or undo today check-in for a Build habit.',
    tier: 'write_confirm',
    schema: z.object({
      habit_id: z.number().int().positive(),
      checked: z.boolean().default(true),
    }),
  },
  log_workout: {
    name: 'log_workout',
    description: 'Log a completed workout session with measured metrics or sets.',
    tier: 'write_confirm',
    schema: z.object({
      exercise_id: z.string().trim().min(1).max(80),
      title: z.string().trim().min(1).max(200),
      day: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
      tracking: z.record(z.unknown()).default({}),
    }),
  },
  nango_sync: {
    name: 'nango_sync',
    description: 'Trigger a sync against a user-connected Nango integration.',
    tier: 'external_confirm',
    schema: z.object({
      provider: z.string().trim().min(1).max(64),
    }),
  },
} satisfies Record<string, AgentToolDef>;

export type AgentToolName = keyof typeof AGENT_TOOLS;

export function listPublicTools() {
  return Object.values(AGENT_TOOLS).map((tool) => ({
    name: tool.name,
    description: tool.description,
    tier: tool.tier,
  }));
}
