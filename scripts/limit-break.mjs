import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const targets = { tasks: 'app-tasks', challenge: 'app-challenge', workout: 'app' };
const [mode = 'tasks', ...args] = process.argv.slice(2);
if (!Object.hasOwn(targets, mode)) {
  console.error(`Unknown mobile mode: ${mode}. Use tasks, challenge, or workout.`);
  process.exit(1);
}
if (!process.env.npm_execpath) {
  console.error('Start this launcher with npm run mobile, mobile:tasks, mobile:challenge, or mobile:workout.');
  process.exit(1);
}

const child = spawn(process.execPath, [
  process.env.npm_execpath, 'run', 'start', '--workspace=apps/mobile', '--', ...args,
], {
  cwd: fileURLToPath(new URL('../apps/limit-break/', import.meta.url)),
  env: { ...process.env, EXPO_APP_TARGET: targets[mode] },
  stdio: 'inherit',
});
child.on('error', error => {
  console.error(`Could not start Limit Break: ${error.message}`);
  process.exitCode = 1;
});
child.on('exit', code => { process.exitCode = code ?? 1; });
