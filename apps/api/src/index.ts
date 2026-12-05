import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { buildApp } from './app.js';
import { localStateDir } from './config.js';

async function main() {
  const managed = process.argv.includes('--managed') || process.env['GOOFY_MANAGED'] === '1';
  const instance = await buildApp(
    managed && !process.env['LOG_LEVEL'] ? { logLevel: 'silent' } : {},
  );
  const { app, config } = instance;
  const stateDir = localStateDir(config);
  const runtimeFile = stateDir ? join(stateDir, '.runtime.json') : null;

  const address = await app.listen({ port: config.port, host: config.host });
  const addrInfo = app.server.address();
  const actualPort = typeof addrInfo === 'object' && addrInfo ? addrInfo.port : config.port;

  if (stateDir) {
    await instance.syncLockedProgress();
    if (runtimeFile) {
      mkdirSync(stateDir, { recursive: true });
      writeFileSync(
        runtimeFile,
        JSON.stringify({ port: actualPort, token: config.desktopAccessToken ?? null, pid: process.pid }),
        { encoding: 'utf8', mode: 0o600 },
      );
    }
  }

  console.log(`READY ${actualPort} (${address}) [${config.mode}/${instance.db.driver}]`);

  let shuttingDown = false;
  const shutdown = async (signal: string) => {
    if (shuttingDown) return;
    shuttingDown = true;
    app.log.info({ signal }, 'Shutting down gracefully');
    if (runtimeFile) {
      try {
        rmSync(runtimeFile, { force: true });
      } catch {
        // Ignore cleanup failure on exit
      }
    }
    await instance.close();
    process.exit(0);
  };

  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('SIGTERM', () => void shutdown('SIGTERM'));

  if (managed) {
    process.stdin.resume();
    process.stdin.on('end', () => void shutdown('STDIN_END'));
    process.stdin.on('close', () => void shutdown('STDIN_CLOSE'));
  }
}

main().catch((error) => {
  console.error('Failed to start Goofy Mendeleev Prod API:', error);
  process.exit(1);
});
