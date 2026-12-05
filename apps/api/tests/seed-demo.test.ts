import { existsSync, mkdtempSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { buildApp } from '../src/app.js';
import { seedDemoData } from '../src/seed-demo.js';

describe('@goofy/api demo seeding', () => {
  const cleanups: Array<() => Promise<void>> = [];

  afterEach(async () => {
    vi.useRealTimers();
    while (cleanups.length > 0) {
      await cleanups.pop()!();
    }
  });

  it('seeds full training, essentials, bodyweight, habits, tasks, and race metrics and blocks accidental overwrite', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date('2026-12-05T14:00:00Z'));

    const stateDir = mkdtempSync(join(tmpdir(), 'goofy-seed-test-'));
    const dataDir = join(stateDir, 'pgdata');
    cleanups.push(async () => {
      rmSync(stateDir, { recursive: true, force: true });
    });

    const inst = await buildApp({
      mode: 'local',
      port: 0,
      dataDir,
      logLevel: 'silent',
    });
    cleanups.push(() => inst.close());

    const summary = await seedDemoData(inst.db, {
      todayIso: '2026-12-05',
      stateDir,
    });
    expect(summary.todayIso).toBe('2026-12-05');
    expect(summary.yearlyWorkouts).toBeGreaterThan(150);
    expect(summary.taskPoints).toBeGreaterThan(700);
    expect(existsSync(join(stateDir, 'locked-progress.json'))).toBe(true);

    // Refuses non-empty overwrite unless --reset is set
    await expect(
      seedDemoData(inst.db, { todayIso: '2026-12-05', stateDir }),
    ).rejects.toThrow(/already contains user data/i);

    // Reset backs up snapshot and cleanly re-seeds
    const resetSummary = await seedDemoData(inst.db, {
      todayIso: '2026-12-05',
      reset: true,
      stateDir,
    });
    expect(resetSummary.backupPath).toBeTruthy();
    const backups = readdirSync(join(stateDir, 'backups'));
    expect(backups.some((name) => name.startsWith('pre-seed-'))).toBe(true);

    // Exercise live endpoints against seeded DB
    const dashRes = await inst.app.inject({ method: 'GET', url: '/api/dashboard' });
    expect(dashRes.statusCode).toBe(200);
    const dash = dashRes.json();
    const training = dash.training;
    expect(training.day).toBe('2026-12-05');
    expect(training.history.length).toBeGreaterThanOrEqual(15);
    expect(training.history.every((item: any) => typeof item.completed_at === 'string' && item.completed_at.length > 0)).toBe(true);
    expect(training.bodyweight.length).toBe(19);
    expect(training.exercise_weights['leg-press']?.weight_kg).toBe(110);
    expect(training.daily_basics['2026-12-05'].water_ml).toBe(1350);
    expect(training.daily_basics['2026-12-05'].reminders['morning-water']).toBe('completed');
    expect(training.today.some((b: any) => b.slot === 'strength-b')).toBe(true);

    const bumpRes = await inst.app.inject({
      method: 'PUT',
      url: '/api/training/weights',
      payload: { exercise_key: 'leg-press', weight_kg: 115, feel: 'solid', step_kg: 5 },
    });
    expect(bumpRes.statusCode).toBe(200);
    expect(bumpRes.json().exercise_weights['leg-press'].weight_kg).toBe(115);

    const dashAfter = await inst.app.inject({ method: 'GET', url: '/api/dashboard' });
    expect(dashAfter.statusCode).toBe(200);
    expect(dashAfter.json().training.exercise_weights['leg-press'].weight_kg).toBe(115);

    const waterRes = await inst.app.inject({ method: 'GET', url: '/api/water/today' });
    expect(waterRes.statusCode).toBe(200);
    expect(waterRes.json().total_ml).toBe(1350);

    const statsRes = await inst.app.inject({ method: 'GET', url: '/api/stats' });
    expect(statsRes.statusCode).toBe(200);
    expect(statsRes.json().yearly_workouts).toBe(summary.yearlyWorkouts);
    expect(statsRes.json().task_points).toBe(summary.taskPoints);

    const habitsRes = await inst.app.inject({ method: 'GET', url: '/api/habits' });
    expect(habitsRes.statusCode).toBe(200);
    const habits = habitsRes.json();
    expect(habits.find((h: any) => h.title === 'Alcohol-free')?.streak).toBe(34);
    expect(habits.find((h: any) => h.title === 'Cannabis-free')?.streak).toBe(61);

    const tasksRes = await inst.app.inject({ method: 'GET', url: '/api/tasks' });
    expect(tasksRes.statusCode).toBe(200);
    expect(tasksRes.json().length).toBeGreaterThanOrEqual(5);

    const raceRes = await inst.app.inject({ method: 'GET', url: '/api/race' });
    expect(raceRes.statusCode).toBe(200);
    expect(raceRes.json().status).toBe('active');
    expect(raceRes.json().earned).toBe(26);
  });
});
