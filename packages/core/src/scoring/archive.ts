import { addDaysIso, isLeapYear } from '../timezone.js';

export const XP_PER_TASK = 15;

export function levelFromTasks(tasks: number): number {
  return Math.max(1, Math.floor(((tasks * XP_PER_TASK) / 100) ** (2 / 3) + 1e-10));
}

export interface ArchiveProgressSummary {
  year: number;
  day: number;
  days: number;
  actual: Array<[number, number]>;
  pace: Array<[number, number]>;
  monthly: number[];
  month: number;
  year_count: number;
  total: number;
  xp: number;
  xp_per_task: number;
  level: number;
  next_tasks: number;
  pace_level: number;
  goal_level: number;
}

export function buildArchiveProgress(todayIso: string, dailyCounts: Map<string, number>): ArchiveProgressSummary {
  const year = Number(todayIso.slice(0, 4));
  const month = Number(todayIso.slice(5, 7));
  const dayOfMonth = Number(todayIso.slice(8, 10));
  const startIso = `${String(year).padStart(4, '0')}-01-01`;
  const days = isLeapYear(year) ? 366 : 365;

  let opening = 0;
  for (const [day, count] of dailyCounts.entries()) {
    if (day < startIso) opening += count;
  }

  let total = opening;
  const months = new Array<number>(12).fill(0);
  const startDate = new Date(Date.UTC(year, 0, 1));
  const todayDate = new Date(Date.UTC(year, month - 1, dayOfMonth));
  const elapsed = Math.floor((todayDate.getTime() - startDate.getTime()) / 86_400_000) + 1;

  const actual: Array<[number, number]> = [[0, levelFromTasks(opening)]];
  const pace: Array<[number, number]> = [[0, levelFromTasks(opening)]];

  for (let dayNumber = 1; dayNumber <= days; dayNumber++) {
    const paceLevel = levelFromTasks(opening + dayNumber);
    if (paceLevel !== pace[pace.length - 1]![1]) {
      pace.push([dayNumber, paceLevel]);
    }
    if (dayNumber <= elapsed) {
      const dayIso = addDaysIso(startIso, dayNumber - 1);
      const count = dailyCounts.get(dayIso) || 0;
      const m = Number(dayIso.slice(5, 7)) - 1;
      months[m] = (months[m] || 0) + count;
      total += count;
      const lvl = levelFromTasks(total);
      if (lvl !== actual[actual.length - 1]![1]) {
        actual.push([dayNumber, lvl]);
      }
    }
  }

  const currentLevel = levelFromTasks(total);
  const nextTasks = Math.ceil((100 * (currentLevel + 1) ** 1.5) / XP_PER_TASK);

  return {
    year,
    day: elapsed,
    days,
    actual,
    pace,
    monthly: months,
    month,
    year_count: total - opening,
    total,
    xp: total * XP_PER_TASK,
    xp_per_task: XP_PER_TASK,
    level: currentLevel,
    next_tasks: nextTasks - total,
    pace_level: levelFromTasks(opening + elapsed),
    goal_level: levelFromTasks(opening + days),
  };
}
