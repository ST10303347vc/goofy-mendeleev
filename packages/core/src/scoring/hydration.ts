export const BOTTLE_ML = 1500;
export const TAP_ML = 150;
export const WATER_TIERS = ['Minimum', 'Better', 'Best'] as const;

export interface WaterNextTier {
  name: (typeof WATER_TIERS)[number];
  total_ml: number;
}

export interface WaterState {
  date: string;
  count: number;
  partial_ml: number;
  total_ml: number;
  bottle_ml: number;
  step_ml: number;
  tier: (typeof WATER_TIERS)[number] | null;
  next_tier: WaterNextTier | null;
}

export interface WaterAdditionResult extends WaterState {
  points_awarded: number;
}

export function totalWaterMl(count: number, partialMl: number): number {
  return (count || 0) * BOTTLE_ML + (partialMl || 0);
}

export function computeWaterState(date: string, count: number, partialMl: number): WaterState {
  const safeCount = Math.max(0, count || 0);
  const safePartial = Math.max(0, partialMl || 0);
  const nextTier: WaterNextTier | null =
    safeCount < WATER_TIERS.length
      ? {
          name: WATER_TIERS[safeCount]!,
          total_ml: (safeCount + 1) * BOTTLE_ML,
        }
      : null;

  return {
    date,
    count: safeCount,
    partial_ml: safePartial,
    total_ml: totalWaterMl(safeCount, safePartial),
    bottle_ml: BOTTLE_ML,
    step_ml: TAP_ML,
    tier: safeCount > 0 ? WATER_TIERS[Math.min(safeCount, WATER_TIERS.length) - 1]! : null,
    next_tier: nextTier,
  };
}

export function applyWaterAddition(
  date: string,
  currentCount: number,
  currentPartialMl: number,
  amountMl: number,
  stopAtBest = false,
): WaterAdditionResult {
  const current = computeWaterState(date, currentCount, currentPartialMl);
  if (stopAtBest && current.next_tier === null) {
    return { ...current, points_awarded: 0 };
  }
  const newTotal = current.total_ml + amountMl;
  const count = Math.floor(newTotal / BOTTLE_ML);
  const partial = newTotal % BOTTLE_ML;
  const pointsAwarded = count - current.count;
  return {
    ...computeWaterState(date, count, partial),
    points_awarded: pointsAwarded,
  };
}
