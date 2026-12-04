import { buildApp } from './app.js';

async function main() {
  const instance = await buildApp();
  const { app, config } = instance;

  const address = await app.listen({ port: config.port, host: config.host });
  console.log(`READY ${config.port} (${address}) [${config.mode}/${instance.db.driver}]`);

  let shuttingDown = false;
  const shutdown = async (signal: string) => {
    if (shuttingDown) return;
    shuttingDown = true;
    app.log.info({ signal }, 'Shutting down gracefully');
    await instance.close();
    process.exit(0);
  };

  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
}

main().catch((error) => {
  console.error('Failed to start Goofy Mendeleev Prod API:', error);
  process.exit(1);
});
