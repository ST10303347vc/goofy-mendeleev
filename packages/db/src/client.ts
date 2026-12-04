import { mkdirSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
import pg from 'pg';

export interface QueryResult<T = Record<string, any>> {
  rows: T[];
  rowCount: number;
}

export interface QueryClient {
  query<T = Record<string, any>>(sql: string, params?: unknown[]): Promise<QueryResult<T>>;
  queryOne<T = Record<string, any>>(sql: string, params?: unknown[]): Promise<T | null>;
  exec(sql: string): Promise<void>;
}

export interface Database extends QueryClient {
  readonly driver: 'postgres' | 'pglite';
  transaction<T>(fn: (tx: QueryClient) => Promise<T>): Promise<T>;
  ping(): Promise<void>;
  close(): Promise<void>;
}

export interface CreateDatabaseOptions {
  connectionString?: string;
  dataDir?: string;
  maxPoolSize?: number;
  ssl?: boolean | { rejectUnauthorized: boolean };
}

function normalizeRowCount(count: number | null | undefined, rowLength: number): number {
  return typeof count === 'number' ? count : rowLength;
}

export async function createDatabase(options: CreateDatabaseOptions = {}): Promise<Database> {
  if (options.connectionString) {
    const pool = new pg.Pool({
      connectionString: options.connectionString,
      max: options.maxPoolSize ?? 20,
      idleTimeoutMillis: 30_000,
      connectionTimeoutMillis: 10_000,
      ssl: options.ssl,
    });

    const wrapClient = (client: pg.Pool | pg.PoolClient): QueryClient => ({
      async query<T = Record<string, any>>(sql: string, params: unknown[] = []): Promise<QueryResult<T>> {
        const res = await client.query(sql, params);
        return {
          rows: res.rows as T[],
          rowCount: normalizeRowCount(res.rowCount, res.rows.length),
        };
      },
      async queryOne<T = Record<string, any>>(sql: string, params: unknown[] = []): Promise<T | null> {
        const res = await client.query(sql, params);
        return (res.rows[0] as T | undefined) ?? null;
      },
      async exec(sql: string): Promise<void> {
        await client.query(sql);
      },
    });

    const root = wrapClient(pool);

    return {
      driver: 'postgres',
      ...root,
      async transaction<T>(fn: (tx: QueryClient) => Promise<T>): Promise<T> {
        const client = await pool.connect();
        try {
          await client.query('BEGIN');
          const result = await fn(wrapClient(client));
          await client.query('COMMIT');
          return result;
        } catch (error) {
          try {
            await client.query('ROLLBACK');
          } catch {
            // Ignore rollback error when connection already failed
          }
          throw error;
        } finally {
          client.release();
        }
      },
      async ping(): Promise<void> {
        await pool.query('SELECT 1');
      },
      async close(): Promise<void> {
        await pool.end();
      },
    };
  }

  if (options.dataDir && options.dataDir !== 'memory://') {
    mkdirSync(options.dataDir, { recursive: true });
  }
  const pglite = options.dataDir && options.dataDir !== 'memory://'
    ? new PGlite(options.dataDir)
    : new PGlite();
  await pglite.waitReady;

  // Serialize PGlite transactions and top-level queries through a single async mutex
  // so concurrent Promise.all calls never interleave BEGIN/COMMIT on the single WASM connection.
  let queue: Promise<void> = Promise.resolve();
  const enqueue = <T>(fn: () => Promise<T>): Promise<T> => {
    const run = queue.then(fn, fn);
    queue = run.then(
      () => undefined,
      () => undefined,
    );
    return run;
  };

  const directQuery = async <T = Record<string, any>>(sql: string, params: unknown[] = []): Promise<QueryResult<T>> => {
    const res = await pglite.query<T>(sql, params);
    return {
      rows: res.rows,
      rowCount: normalizeRowCount(res.affectedRows, res.rows.length),
    };
  };

  const rawClient: QueryClient = {
    query: directQuery,
    async queryOne<T = Record<string, any>>(sql: string, params: unknown[] = []): Promise<T | null> {
      const res = await directQuery<T>(sql, params);
      return res.rows[0] ?? null;
    },
    async exec(sql: string): Promise<void> {
      await pglite.exec(sql);
    },
  };

  return {
    driver: 'pglite',
    query<T = Record<string, any>>(sql: string, params: unknown[] = []): Promise<QueryResult<T>> {
      return enqueue(() => rawClient.query<T>(sql, params));
    },
    queryOne<T = Record<string, any>>(sql: string, params: unknown[] = []): Promise<T | null> {
      return enqueue(() => rawClient.queryOne<T>(sql, params));
    },
    exec(sql: string): Promise<void> {
      return enqueue(() => rawClient.exec(sql));
    },
    transaction<T>(fn: (tx: QueryClient) => Promise<T>): Promise<T> {
      return enqueue(async () => {
        await pglite.exec('BEGIN');
        try {
          const result = await fn(rawClient);
          await pglite.exec('COMMIT');
          return result;
        } catch (error) {
          try {
            await pglite.exec('ROLLBACK');
          } catch {
            // Ignore rollback error
          }
          throw error;
        }
      });
    },
    async ping(): Promise<void> {
      await enqueue(() => pglite.query('SELECT 1'));
    },
    async close(): Promise<void> {
      await enqueue(() => pglite.close());
    },
  };
}
