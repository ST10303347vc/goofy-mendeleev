import { describe, expect, it } from 'vitest';
import {
  applyWaterAddition,
  buildArchiveProgress,
  cleanDayPoints,
  computeAncestorProgress,
  computeOccurrence,
  computeRacePace,
  computeRaceStatus,
  computeWaterState,
  healthGoal,
  localDateIso,
  newlyEarnedPoints,
  pointsThrough,
  taskPointValue,
  validateActualSet,
  validateCheckinDetails,
  validateWorkoutTracking,
  weekdayIndex,
} from '../src/index.js';

describe('@goofy/core scoring & timezone', () => {
  it('computes quit habit exponential BigInt points accurately past 53-bit integers', () => {
    expect(cleanDayPoints(1)).toBe(1n);
    expect(cleanDayPoints(7)).toBe(7n);
    expect(cleanDayPoints(8)).toBe(2n);
    expect(cleanDayPoints(14)).toBe(8n);
    expect(cleanDayPoints(15)).toBe(4n);
    expect(cleanDayPoints(21)).toBe(10n);

    // Sum check against iterative cleanDayPoints
    let sum = 0n;
    for (let d = 1; d <= 25; d++) sum += cleanDayPoints(d);
    expect(pointsThrough(25)).toBe(sum);
    expect(newlyEarnedPoints(10, 25)).toBe(pointsThrough(25) - pointsThrough(10));

    // > 60 days exceeds Number.MAX_SAFE_INTEGER (week 55 => 2^54)
    const huge = newlyEarnedPoints(0, 400);
    expect(huge > BigInt(Number.MAX_SAFE_INTEGER)).toBe(true);
    expect(healthGoal('Quit Weed')).toBe('cannabis');
    expect(healthGoal('Alcohol-free')).toBe('alcohol');
  });

  it('computes hydration tiers and stops at Best when capped', () => {
    const empty = computeWaterState('2026-12-04', 0, 0);
    expect(empty.tier).toBeNull();
    expect(empty.next_tier).toEqual({ name: 'Minimum', total_ml: 1500 });

    const r1 = applyWaterAddition('2026-12-04', 0, 1350, 150, true);
    expect(r1.count).toBe(1);
    expect(r1.partial_ml).toBe(0);
    expect(r1.points_awarded).toBe(1);
    expect(r1.tier).toBe('Minimum');

    const capped = applyWaterAddition('2026-12-04', 3, 0, 150, true);
    expect(capped.count).toBe(3);
    expect(capped.total_ml).toBe(4500);
    expect(capped.points_awarded).toBe(0);
    expect(capped.next_tier).toBeNull();
  });

  it('computes task points, ancestor progress, and occurrences', () => {
    expect(taskPointValue(false, false)).toBe(2);
    expect(taskPointValue(false, true)).toBe(1);
    expect(taskPointValue(true, false)).toBe(1);

    expect(computeAncestorProgress(2, 3)).toEqual({ completed: false, progress: 67 });
    expect(computeAncestorProgress(3, 3)).toEqual({ completed: true, progress: 100 });

    const occ = computeOccurrence(
      {
        id: 1,
        title: 'Practice',
        parent_id: null,
        completed: false,
        repeat_interval: 'weekdays',
        last_completed_at: null,
        planned_day: '2026-12-04', // Friday -> weekdayIndex 4
        schedule_days: '0,4', // Mon, Fri
        weekly_quota: null,
        schedule_paused: false,
      },
      [{ occurrence_key: '2026-12-04', planned_day: '2026-12-04', status: 'completed', completed_at: '2026-12-04T10:00:00Z', moved: false }],
      '2026-12-04',
    );
    expect(occ.day).toBe('2026-12-07'); // Next Monday
    expect(occ.status).toBe('open');
  });

  it('computes archive level curve and race pace', () => {
    const counts = new Map<string, number>([
      ['2025-12-31', 5],
      ['2026-01-01', 10],
    ]);
    const summary = buildArchiveProgress('2026-01-10', counts);
    expect(summary.total).toBe(15);
    expect(summary.xp).toBe(225);
    expect(summary.level).toBe(1);

    const status = computeRaceStatus(
      {
        week_start: '2026-11-30',
        target: 20,
        starts_at: '2026-11-30T00:00:00Z',
        ends_at: '2026-12-07T00:00:00Z',
        paused_at: null,
        include_health: true,
      },
      Date.parse('2026-12-03T12:00:00Z'),
    );
    expect(status).toBe('active');
    expect(
      computeRacePace(20, '2026-11-30T00:00:00Z', '2026-12-07T00:00:00Z', null, Date.parse('2026-12-03T12:00:00Z')),
    ).toBe(10);
  });

  it('handles IANA timezone day boundaries accurately', () => {
    const instant = new Date('2026-12-04T23:30:00Z');
    expect(localDateIso(instant, 'UTC')).toBe('2026-12-04');
    expect(localDateIso(instant, 'Africa/Johannesburg')).toBe('2026-12-05');
    expect(localDateIso(instant, 'Asia/Tokyo')).toBe('2026-12-05');
    expect(localDateIso(instant, 'America/New_York')).toBe('2026-12-04');
    expect(weekdayIndex('2026-12-04')).toBe(4); // Friday
  });

  it('validates workout sets and recovery check-ins strictly', () => {
    const s = validateActualSet({
      exercise_id: 'goblet-squat',
      set_class: 'working',
      load_convention: 'single_implement',
      load_kg: 24,
      reps: 12,
      rir: 3,
    });
    expect(s['load_kg']).toBe(24);
    expect(() =>
      validateActualSet({
        exercise_id: 'push-up',
        set_class: 'working',
        load_convention: 'bodyweight',
        load_kg: 10,
        reps: 10,
      }),
    ).toThrow();
    expect(() => validateWorkoutTracking({ rpe: 11 })).toThrow();
    expect(validateCheckinDetails({ sleep_hours: 7.5, soreness: 3, protein_g: 130 })).toEqual({
      sleep_hours: 7.5,
      soreness: 3,
      protein_g: 130,
    });
  });
});
