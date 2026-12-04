import { DomainError } from '@goofy/core';
import type { QueryClient } from '@goofy/db';
import { adjustTaskPoints, ensureBalanceRow } from './balances.js';

export async function listShoppingItems(tx: QueryClient, userId: string) {
  const rows = (
    await tx.query<{
      id: number;
      name: string;
      level: number;
      points_required: number;
      progress: number;
      completed: boolean;
    }>(`SELECT id, name, level, points_required, progress, completed FROM shopping_items WHERE user_id = $1 ORDER BY id`, [
      userId,
    ])
  ).rows;
  return rows.map((r) => ({
    id: Number(r.id),
    name: r.name,
    level: Number(r.level),
    points_required: Number(r.points_required),
    progress: Number(r.progress),
    completed: r.completed ? 1 : 0,
  }));
}

export async function completeShoppingItemTx(tx: QueryClient, userId: string, itemId: number) {
  const item = await tx.queryOne<{ points_required: number; completed: boolean }>(
    `SELECT points_required, completed FROM shopping_items WHERE user_id = $1 AND id = $2 FOR UPDATE`,
    [userId, itemId],
  );
  if (item && !item.completed) {
    const cost = BigInt(item.points_required);
    const bal = await ensureBalanceRow(tx, userId);
    const available = BigInt(bal.task_points);
    if (available < cost) {
      throw new DomainError(
        JSON.stringify({ error: 'Not enough points', required: Number(cost), available: Number(available) }),
        400,
        'INSUFFICIENT_POINTS',
      );
    }
    await adjustTaskPoints(tx, userId, -cost, 'shopping_spend', String(itemId));
    await tx.query(`UPDATE shopping_items SET completed = TRUE WHERE user_id = $1 AND id = $2`, [userId, itemId]);
  }
}

export async function restoreShoppingItemTx(tx: QueryClient, userId: string, itemId: number) {
  const item = await tx.queryOne<{ points_required: number; completed: boolean }>(
    `SELECT points_required, completed FROM shopping_items WHERE user_id = $1 AND id = $2 FOR UPDATE`,
    [userId, itemId],
  );
  if (item && item.completed) {
    await adjustTaskPoints(tx, userId, BigInt(item.points_required), 'shopping_refund', String(itemId));
    await tx.query(`UPDATE shopping_items SET completed = FALSE WHERE user_id = $1 AND id = $2`, [userId, itemId]);
  }
}
