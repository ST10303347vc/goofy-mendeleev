import { createDatabase } from './client.js';
import { runMigrations } from './migrate.js';

async function main() {
  const connectionString = process.env['DATABASE_URL'] || undefined;
  const dataDir = process.env['GOOFY_DATA_DIR'] || undefined;
  if (!connectionString && !dataDir) {
    console.error('Set DATABASE_URL or GOOFY_DATA_DIR before running db:migrate.');
    process.exit(1);
  }
  const db = await createDatabase({ connectionString, dataDir });
  try {
    const applied = await runMigrations(db);
    console.log(applied.length ? `Applied migrations: ${applied.join(', ')}` : 'Database is up to date.');
  } finally {
    await db.close();
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
