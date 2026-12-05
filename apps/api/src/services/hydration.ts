import { applyWaterAddition, computeWaterState } from '@goofy/core';
import type { QueryClient } from '@goofy/db';
import { adjustTaskPoints } from './balances.js';
import { recordRaceContribution } from './progression.js';

export async function readWater(tx: QueryClient, userId: string, dayIso: string) {
  const row = await tx.queryOne<{ count: number; partial_ml: number }>(
    `SELECT count, partial_ml FROM water_logs WHERE user_id = $1 AND date = $2`,
    [userId, dayIso],
  );
  return computeWaterState(dayIso, Number(row?.count ?? 0), Number(row?.partial_ml ?? 0));
}

export async function logWaterTx(
  tx: QueryClient,
  userId: string,
  timezone: string,
  now: Date,
  dayIso: string,
  amountMl: number,
  stopAtBest = false,
) {
  const current = await readWater(tx, userId, dayIso);
  const next = applyWaterAddition(dayIso, current.count, current.partial_ml, amountMl, stopAtBest);

  if (next.count !== current.count || next.partial_ml !== current.partial_ml) {
    await tx.query(
      `INSERT INTO water_logs (user_id, date, count, partial_ml)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (user_id, date) DO UPDATE SET count = EXCLUDED.count, partial_ml = EXCLUDED.partial_ml`,
      [userId, dayIso, next.count, next.partial_ml],
    );
  }

  if (next.points_awarded > 0) {
    await adjustTaskPoints(tx, userId, BigInt(next.points_awarded), 'water', dayIso);
    if (next.count === 1) {
      await recordRaceContribution(tx, userId, timezone, now, {
        kind: 'water',
        occurrence: `water:${dayIso}`,
        title: 'First water bottle',
        completed: true,
        value: 1,
        dayIso,
      });
    }
  }

  return next;
}
