export const HEALTH_GOALS = {
  alcohol: 'Alcohol-free',
  cannabis: 'Cannabis-free',
} as const;

export type HealthGoalKey = keyof typeof HEALTH_GOALS;

const GOAL_TITLES: Record<HealthGoalKey, Set<string>> = {
  alcohol: new Set([
    'alcohol',
    'alcohol free',
    'quit alcohol',
    'no alcohol',
    'drinking',
    'quit drinking',
  ]),
  cannabis: new Set([
    'cannabis',
    'cannabis free',
    'quit cannabis',
    'no cannabis',
    'weed',
    'quit weed',
    'no weed',
    'smoking weed',
    'quit smoking weed',
    'marijuana',
    'quit marijuana',
  ]),
};

export function healthGoal(title: string): HealthGoalKey | null {
  const normalized = title
    .toLowerCase()
    .replace(/-/g, ' ')
    .trim()
    .split(/\s+/)
    .join(' ');
  for (const [goal, titles] of Object.entries(GOAL_TITLES) as Array<[HealthGoalKey, Set<string>]>) {
    if (titles.has(normalized)) return goal;
  }
  return null;
}

/**
 * Exact BigInt port of goofy-mendeleev/backend/quit.py clean_day_points(day).
 * Supports arbitrary streak lengths without 53-bit overflow.
 */
export function cleanDayPoints(day: number): bigint {
  if (!Number.isInteger(day) || day < 1) {
    return 0n;
  }
  const week = Math.floor((day - 1) / 7);
  const offset = (day - 1) % 7;
  return (1n << BigInt(week)) + BigInt(offset);
}

export function pointsThrough(streak: number): bigint {
  const clamped = Math.max(0, Math.floor(streak));
  const weeks = Math.floor(clamped / 7);
  const remaining = clamped % 7;
  const nextWeekBase = 1n << BigInt(weeks);
  const w = BigInt(weeks);
  const r = BigInt(remaining);
  return (
    7n * (nextWeekBase - 1n) +
    21n * w +
    r * nextWeekBase +
    (r * (r - 1n)) / 2n
  );
}

export function newlyEarnedPoints(previousStreak: number, newStreak: number): bigint {
  return pointsThrough(newStreak) - pointsThrough(previousStreak);
}
