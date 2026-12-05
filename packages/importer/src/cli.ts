import { createDatabase, runMigrations } from '@goofy/db';
import { defaultLegacySqlitePath, defaultProdDataDir, importLegacySqlite } from './import-sqlite.js';

function parseArgs(argv: string[]) {
  const args: Record<string, string | boolean> = {};
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i]!;
    if (token === '--force-replace') {
      args['forceReplace'] = true;
    } else if (token.startsWith('--') && i + 1 < argv.length) {
      args[token.slice(2)] = argv[++i]!;
    }
  }
  return args;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const sourcePath = (args['source'] as string) || defaultLegacySqlitePath();
  const email = (args['email'] as string) || 'local@goofy.local';
  const timezone = args['timezone'] as string | undefined;
  const forceReplace = Boolean(args['forceReplace']);
  const connectionString = process.env['DATABASE_URL'] || undefined;
  const dataDir = connectionString ? undefined : ((args['data-dir'] as string) || process.env['GOOFY_DATA_DIR'] || defaultProdDataDir());

  const db = await createDatabase({ connectionString, dataDir });
  try {
    await runMigrations(db);
    const summary = await importLegacySqlite({
      db,
      sourcePath,
      email,
      timezone,
      forceReplace,
    });
    console.log(JSON.stringify({ status: 'imported', ...summary }, null, 2));
  } finally {
    await db.close();
  }
}

main().catch((error) => {
  console.error('Import failed:', error instanceof Error ? error.message : error);
  process.exit(1);
});
