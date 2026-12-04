import { DomainError } from '../errors.js';
import { addDaysIso, isValidIsoDate, mondayOfIso, weekdayIndex } from '../timezone.js';

export const SUPPORTED_REPEATS = new Set(['', 'daily', 'weekly', 'weekdays', 'quota']);

export interface TaskRecordLike {
  id: number;
  title: string;
  parent_id: number | null;
  completed: boolean;
  repeat_interval: string | null;
  last_completed_at: string | null;
  planned_day: string | null;
  schedule_days: string | null;
  weekly_quota: number | null;
  schedule_paused: boolean;
}

export interface TaskOccurrenceLike {
  occurrence_key: string;
  planned_day: string | null;
  status: string;
  completed_at: string | null;
  moved: boolean;
}

export interface ComputedOccurrence {
  key: string;
  day: string | null;
  status: string;
}

export function taskPointValue(hasParent: boolean, hasSteps: boolean): number {
  if (hasParent) return 1;
  return hasSteps ? 1 : 2;
}

export function computeAncestorProgress(completedCount: number, totalCount: number): { completed: boolean; progress: number } {
  if (totalCount <= 0) return { completed: false, progress: 0 };
  if (completedCount === totalCount) return { completed: true, progress: 100 };
  return { completed: false, progress: Math.min(99, Math.round((100 * completedCount) / totalCount)) };
}

export function validateIsoPlanDate(value: string | null | undefined): string | null {
  if (value === null || value === undefined || value === '') return null;
  if (!isValidIsoDate(value) || value.startsWith('9999-')) {
    throw new DomainError('Use a calendar date in YYYY-MM-DD format.', 400, 'INVALID_PLAN_DATE');
  }
  return value;
}

export function validateSourceUrl(value: string | null | undefined): string | null {
  if (value === null || value === undefined) return null;
  const trimmed = value.trim();
  if (!trimmed) return null;
  if (trimmed.length > 2048) {
    throw new DomainError('Shorten the goal or link.', 400, 'INVALID_SOURCE_URL');
  }
  if (/[\s\\]/.test(trimmed) || [...trimmed].some((ch) => ch.charCodeAt(0) < 32)) {
    throw new DomainError('Use a full http or https source link.', 400, 'INVALID_SOURCE_URL');
  }
  try {
    const parsed = new URL(trimmed);
    if ((parsed.protocol !== 'http:' && parsed.protocol !== 'https:') || !parsed.hostname || parsed.username || parsed.password) {
      throw new Error('invalid');
    }
  } catch {
    throw new DomainError('Use a full http or https source link.', 400, 'INVALID_SOURCE_URL');
  }
  return trimmed;
}

const WEEKDAYS = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'] as const;

export function isCustomWorkoutTitleForDay(title: string, dayIso: string): boolean {
  const lower = (title || '').toLowerCase();
  const weekday = WEEKDAYS[weekdayIndex(dayIso)]!;
  return lower.includes(weekday) && (lower.includes('workout') || lower.includes('gym'));
}

export function hasAnyWeekdayWorkoutKeyword(title: string): boolean {
  const lower = (title || '').toLowerCase();
  return (lower.includes('gym') || lower.includes('workout')) && WEEKDAYS.some((d) => lower.includes(d));
}

export function computeOccurrence(
  task: TaskRecordLike,
  occurrences: TaskOccurrenceLike[],
  todayIso: string,
): ComputedOccurrence {
  const repeat = task.repeat_interval || null;
  const start = task.planned_day || null;

  if (task.completed) {
    const completedRows = occurrences
      .filter((o) => o.status === 'completed')
      .sort((a, b) => (b.completed_at || '').localeCompare(a.completed_at || ''));
    const saved = completedRows[0];
    if (saved) {
      return { key: saved.occurrence_key, day: saved.planned_day, status: 'completed' };
    }
    const stamp = (task.last_completed_at || todayIso).slice(0, 10);
    return { key: repeat ? stamp : 'once', day: stamp, status: 'completed' };
  }

  const movedRows = occurrences
    .filter((o) => o.status === 'moved')
    .sort((a, b) => {
      const ad = a.planned_day || '';
      const bd = b.planned_day || '';
      if (ad !== bd) return ad.localeCompare(bd);
      return a.occurrence_key.localeCompare(b.occurrence_key);
    });
  const deferred: ComputedOccurrence | null = movedRows[0]
    ? { key: movedRows[0].occurrence_key, day: movedRows[0].planned_day, status: 'open' }
    : null;

  if (!repeat) {
    if (deferred) return deferred;
    if (hasAnyWeekdayWorkoutKeyword(task.title)) {
      return { key: todayIso, day: todayIso, status: 'open' };
    }
    const once = occurrences.find((o) => o.occurrence_key === 'once');
    return { key: 'once', day: task.planned_day, status: once ? once.status : 'open' };
  }

  let dayIso = start && start > todayIso ? start : todayIso;
  const weekStart = mondayOfIso(dayIso);

  if (repeat === 'quota') {
    const weekEnd = addDaysIso(weekStart, 7);
    const doneDays = new Set(
      occurrences
        .filter((o) => o.status === 'completed' && o.completed_at && o.completed_at >= weekStart && o.completed_at < weekEnd)
        .map((o) => o.completed_at!.slice(0, 10)),
    );
    if (task.weekly_quota !== null && doneDays.size >= task.weekly_quota) {
      dayIso = weekEnd;
      if (deferred && deferred.day && deferred.day < dayIso) {
        deferred.day = dayIso;
      }
    }
  }

  const weekdays = new Set<number>();
  if (repeat === 'weekdays' && task.schedule_days) {
    for (const part of task.schedule_days.split(',')) {
      if (part !== '') weekdays.add(Number(part));
    }
  } else if (repeat === 'weekly' && start) {
    weekdays.add(weekdayIndex(start));
  }

  const byKey = new Map(occurrences.map((o) => [o.occurrence_key, o]));

  // Bounded guard (max 3660 days = 10 years) prevents infinite loop on corrupted schedule_days.
  for (let i = 0; i < 3660; i++) {
    if (deferred && deferred.day && deferred.day <= dayIso) {
      return deferred;
    }
    if (weekdays.size === 0 || weekdays.has(weekdayIndex(dayIso))) {
      const key = repeat === 'weekly' ? mondayOfIso(dayIso) : dayIso;
      const row = byKey.get(key);
      if (!row || row.status === 'open') {
        return { key, day: dayIso, status: 'open' };
      }
    }
    dayIso = addDaysIso(dayIso, 1);
  }
  return { key: dayIso, day: dayIso, status: 'open' };
}
