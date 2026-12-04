const ONE_DAY_MS = 86_400_000;

export interface LocalDateParts {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
  isoDate: string;
}

export function isValidTimezone(tz: string): boolean {
  if (!tz || typeof tz !== 'string') return false;
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}

export function systemTimezone(): string {
  try {
    const resolved = Intl.DateTimeFormat().resolvedOptions().timeZone;
    return isValidTimezone(resolved) ? resolved : 'UTC';
  } catch {
    return 'UTC';
  }
}

export function localDateParts(now: Date, tz: string): LocalDateParts {
  const safeTz = isValidTimezone(tz) ? tz : 'UTC';
  const fmt = new Intl.DateTimeFormat('en-CA', {
    timeZone: safeTz,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hour12: false,
  });
  const map: Record<string, string> = {};
  for (const part of fmt.formatToParts(now)) {
    if (part.type !== 'literal') {
      map[part.type] = part.value;
    }
  }
  const year = Number(map['year']);
  const month = Number(map['month']);
  const day = Number(map['day']);
  let hour = Number(map['hour']);
  if (hour === 24) hour = 0;
  const minute = Number(map['minute']);
  const second = Number(map['second']);
  const isoDate = `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
  return { year, month, day, hour, minute, second, isoDate };
}

export function localDateIso(now: Date, tz: string): string {
  return localDateParts(now, tz).isoDate;
}

export function parseIsoDateUtc(dayIso: string): Date | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(dayIso)) return null;
  const [yStr, mStr, dStr] = dayIso.split('-');
  const y = Number(yStr);
  const m = Number(mStr);
  const d = Number(dStr);
  const dt = new Date(Date.UTC(y, m - 1, d));
  if (
    dt.getUTCFullYear() !== y ||
    dt.getUTCMonth() !== m - 1 ||
    dt.getUTCDate() !== d
  ) {
    return null;
  }
  return dt;
}

export function isValidIsoDate(dayIso: string): boolean {
  return parseIsoDateUtc(dayIso) !== null;
}

export function formatUtcDateIso(dt: Date): string {
  const y = String(dt.getUTCFullYear()).padStart(4, '0');
  const m = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const d = String(dt.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function addDaysIso(dayIso: string, days: number): string {
  const dt = parseIsoDateUtc(dayIso);
  if (!dt) throw new Error(`Invalid ISO date: ${dayIso}`);
  return formatUtcDateIso(new Date(dt.getTime() + days * ONE_DAY_MS));
}

export function diffDaysIso(startIso: string, endIso: string): number {
  const a = parseIsoDateUtc(startIso);
  const b = parseIsoDateUtc(endIso);
  if (!a || !b) throw new Error(`Invalid ISO dates: ${startIso}, ${endIso}`);
  return Math.round((b.getTime() - a.getTime()) / ONE_DAY_MS);
}

/**
 * 0 = Monday .. 6 = Sunday (matches Python datetime.date.weekday()).
 */
export function weekdayIndex(dayIso: string): number {
  const dt = parseIsoDateUtc(dayIso);
  if (!dt) throw new Error(`Invalid ISO date: ${dayIso}`);
  return (dt.getUTCDay() + 6) % 7;
}

export function mondayOfIso(dayIso: string): string {
  return addDaysIso(dayIso, -weekdayIndex(dayIso));
}

export function isoWeekKey(dayIso: string): [number, number] {
  const dt = parseIsoDateUtc(dayIso);
  if (!dt) throw new Error(`Invalid ISO date: ${dayIso}`);
  // ISO week date: Thursday of the current week determines ISO year.
  const thuOffset = 3 - ((dt.getUTCDay() + 6) % 7);
  const thu = new Date(dt.getTime() + thuOffset * ONE_DAY_MS);
  const isoYear = thu.getUTCFullYear();
  const jan4 = new Date(Date.UTC(isoYear, 0, 4));
  const week1MonOffset = -((jan4.getUTCDay() + 6) % 7);
  const week1Mon = new Date(jan4.getTime() + week1MonOffset * ONE_DAY_MS);
  const weekNum = Math.floor((thu.getTime() - week1Mon.getTime()) / (7 * ONE_DAY_MS)) + 1;
  return [isoYear, weekNum];
}

export function isSameIsoWeek(aIso: string, bIso: string): boolean {
  const [ay, aw] = isoWeekKey(aIso);
  const [by, bw] = isoWeekKey(bIso);
  return ay === by && aw === bw;
}

export function isLeapYear(year: number): boolean {
  return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
}

/**
 * Returns timezone offset string like "+02:00" or "-05:00" or "Z" at `now` for `tz`.
 */
export function localIsoTimestamp(now: Date, tz: string): string {
  const parts = localDateParts(now, tz);
  const utcMs = Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour, parts.minute, parts.second);
  const approxOffsetMin = Math.round((utcMs - Math.floor(now.getTime() / 1000) * 1000) / 60_000);
  const sign = approxOffsetMin >= 0 ? '+' : '-';
  const abs = Math.abs(approxOffsetMin);
  const oh = String(Math.floor(abs / 60)).padStart(2, '0');
  const om = String(abs % 60).padStart(2, '0');
  const hh = String(parts.hour).padStart(2, '0');
  const mm = String(parts.minute).padStart(2, '0');
  const ss = String(parts.second).padStart(2, '0');
  const offset = approxOffsetMin === 0 ? '+00:00' : `${sign}${oh}:${om}`;
  return `${parts.isoDate}T${hh}:${mm}:${ss}${offset}`;
}

/**
 * Converts a local wall-clock YYYY-MM-DDTHH:MM:SS in `tz` to a UTC Date.
 */
export function zonedWallTimeToUtc(dayIso: string, hour: number, minute: number, second: number, tz: string): Date {
  const dt = parseIsoDateUtc(dayIso);
  if (!dt) throw new Error(`Invalid ISO date: ${dayIso}`);
  const guessMs = Date.UTC(dt.getUTCFullYear(), dt.getUTCMonth(), dt.getUTCDate(), hour, minute, second);
  // Two-pass refinement handles DST transitions accurately.
  let candidate = new Date(guessMs);
  for (let i = 0; i < 2; i++) {
    const p = localDateParts(candidate, tz);
    const gotMs = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
    candidate = new Date(candidate.getTime() + (guessMs - gotMs));
  }
  return candidate;
}

export function endOfWeekInstantIso(weekMondayIso: string, tz: string): string {
  const nextMondayIso = addDaysIso(weekMondayIso, 7);
  const endDate = zonedWallTimeToUtc(nextMondayIso, 0, 0, 0, tz);
  return localIsoTimestamp(endDate, tz);
}
