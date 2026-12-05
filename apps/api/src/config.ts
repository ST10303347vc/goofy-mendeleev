import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { randomToken } from '@goofy/db';

export type AppMode = 'local' | 'cloud';

export interface AppConfig {
  mode: AppMode;
  port: number;
  host: string;
  databaseUrl?: string;
  dataDir?: string;
  authSecret: string;
  encryptionKey: string;
  corsOrigins: string[];
  logLevel: string;
  cookieSecure: boolean;
  desktopAccessToken?: string;
  webLegacyDir: string;
  nangoSecretKey?: string;
  nangoBaseUrl: string;
  whatsappEnabled: boolean;
  whatsappVerifyToken?: string;
  whatsappAppSecret?: string;
  whatsappAccessToken?: string;
  whatsappPhoneNumberId?: string;
  whatsappApiVersion: string;
  whatsappSupportContact: string;
  anthropicApiKey?: string;
  deepseekApiKey?: string;
  anthropicModel?: string;
  deepseekModel?: string;
}

export function defaultLocalDataDir(): string {
  if (process.platform === 'win32') {
    const localAppData = process.env['LOCALAPPDATA'] || join(process.env['USERPROFILE'] || '.', 'AppData', 'Local');
    return join(localAppData, 'Goofy Mendeleev Prod', 'pgdata');
  }
  if (process.platform === 'darwin') {
    return join(process.env['HOME'] || '.', 'Library', 'Application Support', 'Goofy Mendeleev Prod', 'pgdata');
  }
  const xdg = process.env['XDG_DATA_HOME'] || join(process.env['HOME'] || '.', '.local', 'share');
  return join(xdg, 'goofy-mendeleev-prod', 'pgdata');
}

function loadOrCreateLocalSecrets(dataDir: string): { authSecret: string; encryptionKey: string } {
  if (dataDir === 'memory://') {
    return {
      authSecret: 'in-memory-test-auth-secret-32bytes',
      encryptionKey: 'in-memory-test-encryption-key-32b',
    };
  }
  const parent = dirname(resolve(dataDir));
  mkdirSync(parent, { recursive: true });
  const keyFile = join(parent, '.local-secrets.json');
  if (existsSync(keyFile)) {
    try {
      const parsed = JSON.parse(readFileSync(keyFile, 'utf8')) as { authSecret?: string; encryptionKey?: string };
      if (parsed.authSecret && parsed.encryptionKey) {
        return { authSecret: parsed.authSecret, encryptionKey: parsed.encryptionKey };
      }
    } catch {
      // Regenerate if corrupted
    }
  }
  const generated = {
    authSecret: randomToken(32),
    encryptionKey: randomToken(32),
  };
  writeFileSync(keyFile, JSON.stringify(generated, null, 2), { encoding: 'utf8', mode: 0o600 });
  return generated;
}

export function localStateDir(config: Pick<AppConfig, 'mode' | 'dataDir'>): string | null {
  if (config.mode !== 'local' || !config.dataDir || config.dataDir === 'memory://') {
    return null;
  }
  return dirname(resolve(config.dataDir));
}

export function resolveWebLegacyDir(): string {
  const envDir = process.env['GOOFY_WEB_DIR'];
  if (envDir && existsSync(join(envDir, 'index.html'))) {
    return resolve(envDir);
  }
  const here = dirname(fileURLToPath(import.meta.url));
  const candidates = [
    resolve(here, '../../web-legacy'),
    resolve(here, '../../../apps/web-legacy'),
  ];
  for (const dir of candidates) {
    if (existsSync(join(dir, 'index.html'))) return dir;
  }
  return candidates[0]!;
}

export function loadConfig(overrides: Partial<AppConfig> = {}): AppConfig {
  const mode: AppMode = overrides.mode ?? (process.env['APP_MODE'] === 'cloud' ? 'cloud' : 'local');
  const envPort = process.env['PORT'];
  const port = overrides.port ?? (envPort !== undefined && envPort !== '' ? Number(envPort) : mode === 'local' ? 18766 : 8080);
  const host = overrides.host ?? (process.env['HOST'] || (mode === 'local' ? '127.0.0.1' : '0.0.0.0'));
  const databaseUrl = overrides.databaseUrl ?? (process.env['DATABASE_URL'] || undefined);
  const explicitMemoryTest = overrides.dataDir === 'memory://';
  const dataDir =
    overrides.dataDir ??
    (databaseUrl ? undefined : process.env['GOOFY_DATA_DIR'] || defaultLocalDataDir());

  let authSecret = overrides.authSecret ?? (process.env['AUTH_SECRET'] || '');
  let encryptionKey = overrides.encryptionKey ?? (process.env['ENCRYPTION_KEY'] || '');

  if (mode === 'cloud') {
    if (!databaseUrl && !explicitMemoryTest) {
      throw new Error('APP_MODE=cloud requires DATABASE_URL.');
    }
    if (authSecret.length < 16) {
      throw new Error('APP_MODE=cloud requires AUTH_SECRET (>= 16 chars).');
    }
    if (encryptionKey.length < 16) {
      throw new Error('APP_MODE=cloud requires ENCRYPTION_KEY (>= 16 chars).');
    }
  } else if (!authSecret || !encryptionKey) {
    const localKeys = loadOrCreateLocalSecrets(dataDir || 'memory://');
    authSecret = authSecret || localKeys.authSecret;
    encryptionKey = encryptionKey || localKeys.encryptionKey;
  }

  const corsRaw = process.env['CORS_ORIGINS'] || '';
  const corsOrigins =
    overrides.corsOrigins ??
    (corsRaw
      ? corsRaw.split(',').map((s) => s.trim()).filter(Boolean)
      : [`http://127.0.0.1:${port}`, `http://localhost:${port}`]);

  const cookieSecure =
    overrides.cookieSecure ??
    (process.env['COOKIE_SECURE'] !== undefined ? process.env['COOKIE_SECURE'] === 'true' : mode === 'cloud');

  return {
    mode,
    port,
    host,
    databaseUrl,
    dataDir,
    authSecret,
    encryptionKey,
    corsOrigins,
    logLevel: overrides.logLevel ?? (process.env['LOG_LEVEL'] || 'info'),
    cookieSecure,
    desktopAccessToken: overrides.desktopAccessToken ?? (process.env['GOOFY_DESKTOP_ACCESS'] || undefined),
    webLegacyDir: overrides.webLegacyDir ?? resolveWebLegacyDir(),
    nangoSecretKey: overrides.nangoSecretKey ?? (process.env['NANGO_SECRET_KEY'] || undefined),
    nangoBaseUrl: overrides.nangoBaseUrl ?? (process.env['NANGO_BASE_URL'] || 'https://api.nango.dev'),
    whatsappEnabled: overrides.whatsappEnabled ?? process.env['WHATSAPP_ENABLED'] === 'true',
    whatsappVerifyToken: overrides.whatsappVerifyToken ?? (process.env['WHATSAPP_VERIFY_TOKEN'] || undefined),
    whatsappAppSecret: overrides.whatsappAppSecret ?? (process.env['WHATSAPP_APP_SECRET'] || undefined),
    whatsappAccessToken: overrides.whatsappAccessToken ?? (process.env['WHATSAPP_ACCESS_TOKEN'] || undefined),
    whatsappPhoneNumberId: overrides.whatsappPhoneNumberId ?? (process.env['WHATSAPP_PHONE_NUMBER_ID'] || undefined),
    whatsappApiVersion: overrides.whatsappApiVersion ?? (process.env['WHATSAPP_API_VERSION'] || 'v22.0'),
    whatsappSupportContact:
      overrides.whatsappSupportContact ?? (process.env['WHATSAPP_SUPPORT_CONTACT'] || 'support@goofymendeleev.app'),
    anthropicApiKey: overrides.anthropicApiKey ?? (process.env['ANTHROPIC_API_KEY'] || undefined),
    deepseekApiKey: overrides.deepseekApiKey ?? (process.env['DEEPSEEK_API_KEY'] || undefined),
    anthropicModel: overrides.anthropicModel ?? (process.env['ANTHROPIC_MODEL'] || undefined),
    deepseekModel: overrides.deepseekModel ?? (process.env['DEEPSEEK_MODEL'] || undefined),
  };
}
