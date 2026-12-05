import { mkdirSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import type { QueryClient } from '@goofy/db';

export interface BalanceRow {
  user_id: string;
  task_points: string;
  weekly_workouts: number;
  yearly_workouts: number;
  daily_refresh_date: string | null;
  daily_workout_date: string | null;
}

export function toJsonPoints(raw: string | bigint | number): number | string {
  const big = typeof raw === 'bigint' ? raw : BigInt(raw);
  if (big >= BigInt(Number.MIN_SAFE_INTEGER) && big <= BigInt(Number.MAX_SAFE_INTEGER)) {
    return Number(big);
  }
  return big.toString();
}

export async function ensureBalanceRow(tx: QueryClient, userId: string): Promise<BalanceRow> {
  await tx.query(`INSERT INTO user_balances (user_id) VALUES ($1) ON CONFLICT (user_id) DO NOTHING`, [userId]);
  const row = await tx.queryOne<BalanceRow>(
    `SELECT user_id, task_points::text, weekly_workouts, yearly_workouts, daily_refresh_date, daily_workout_date
     FROM user_balances WHERE user_id = $1`,
    [userId],
  );
  return row!;
}

export async function adjustTaskPoints(
  tx: QueryClient,
  userId: string,
  delta: bigint,
  sourceKind: string,
  sourceRef: string,
  idempotencyKey?: string,
): Promise<bigint> {
  if (delta === 0n) {
    const bal = await ensureBalanceRow(tx, userId);
    return BigInt(bal.task_points);
  }

  if (idempotencyKey) {
    const existing = await tx.queryOne<{ id: number }>(
      `SELECT id FROM point_ledger WHERE user_id = $1 AND idempotency_key = $2`,
      [userId, idempotencyKey],
    );
    if (existing) {
      const bal = await ensureBalanceRow(tx, userId);
      return BigInt(bal.task_points);
    }
  }

  const row = await tx.queryOne<{ task_points: string }>(
    `UPDATE user_balances
     SET task_points = GREATEST(0, task_points + $2::numeric), updated_at = NOW()
     WHERE user_id = $1
     RETURNING task_points::text`,
    [userId, delta.toString()],
  );
  await tx.query(
    `INSERT INTO point_ledger (user_id, delta, source_kind, source_ref, idempotency_key)
     VALUES ($1, $2::numeric, $3, $4, $5)`,
    [userId, delta.toString(), sourceKind, sourceRef, idempotencyKey ?? null],
  );
  return BigInt(row!.task_points);
}

export async function writeLockedProgressFile(client: QueryClient, userId: string, stateDir: string): Promise<void> {
  const bal = await ensureBalanceRow(client, userId);
  mkdirSync(stateDir, { recursive: true });
  const target = join(stateDir, 'locked-progress.json');
  const temp = join(stateDir, `.locked-progress.json.tmp.${process.pid}`);
  const payload = {
    task_points: Number(bal.task_points) || 0,
    task_points_text: bal.task_points,
    yearly_workouts: Number(bal.yearly_workouts) || 0,
    updated_at: new Date().toISOString(),
  };
  writeFileSync(temp, JSON.stringify(payload, null, 2), { encoding: 'utf8', mode: 0o600 });
  renameSync(temp, target);
}

export async function readStats(tx: QueryClient, userId: string) {
  const bal = await ensureBalanceRow(tx, userId);
  const waterRow = await tx.queryOne<{ count: string }>(
    `SELECT COUNT(*)::text AS count FROM water_logs WHERE user_id = $1 AND count >= 1`,
    [userId],
  );
  return {
    weekly_workouts: Number(bal.weekly_workouts),
    yearly_workouts: Number(bal.yearly_workouts),
    task_points: toJsonPoints(bal.task_points),
    total_water_days: Number(waterRow?.count ?? 0),
  };
}
