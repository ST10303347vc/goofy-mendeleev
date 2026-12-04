export type RaceStatus = 'unstarted' | 'paused' | 'finished' | 'active';

export interface RaceRowLike {
  week_start: string;
  target: number;
  starts_at: string;
  ends_at: string;
  paused_at: string | null;
  include_health: boolean;
}

export function computeRaceStatus(row: RaceRowLike | null | undefined, nowMs: number): RaceStatus {
  if (!row) return 'unstarted';
  if (row.paused_at) return 'paused';
  const endsMs = Date.parse(row.ends_at);
  if (Number.isFinite(endsMs) && nowMs >= endsMs) return 'finished';
  return 'active';
}

export function computeRacePace(
  target: number,
  startsAt: string,
  endsAt: string,
  pausedAt: string | null,
  nowMs: number,
): number {
  const startMs = Date.parse(startsAt);
  const endMs = Date.parse(endsAt);
  const atMs = pausedAt ? Date.parse(pausedAt) : nowMs;
  const span = endMs - startMs;
  if (!Number.isFinite(span) || span <= 0) return 0;
  const ratio = Math.max(0, Math.min(1, (atMs - startMs) / span));
  return Math.round(target * ratio * 100) / 100;
}
