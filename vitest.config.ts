import { defineConfig } from 'vitest/config';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';

const root = dirname(fileURLToPath(import.meta.url));

export default defineConfig({
  resolve: {
    alias: {
      '@goofy/core': resolve(root, 'packages/core/src/index.ts'),
      '@goofy/db': resolve(root, 'packages/db/src/index.ts'),
      '@goofy/agent': resolve(root, 'packages/agent/src/index.ts'),
      '@goofy/importer': resolve(root, 'packages/importer/src/index.ts'),
    },
  },
  test: {
    include: ['packages/*/tests/**/*.test.ts', 'apps/*/tests/**/*.test.ts'],
    testTimeout: 30000,
    hookTimeout: 30000,
  },
});
