// Vitest config for Cloudflare Workers integration tests.
// Uses @cloudflare/vitest-pool-workers for real D1 + workerd runtime.
// Depends on wrangler.toml for D1 binding definition.

import { mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';
import { cloudflarePool, cloudflareTest, readD1Migrations } from '@cloudflare/vitest-pool-workers';

// wrangler.toml serves the built console from ../web/build; tests never read it, but the
// runtime refuses to start when the directory is missing.
mkdirSync(fileURLToPath(new URL('../web/build', import.meta.url)), { recursive: true });

const migrations = await readD1Migrations(fileURLToPath(new URL('./migrations', import.meta.url)));

// D1 rejects a prepared statement containing only SQL line comments.
const executableMigrations = migrations.map(({ name, queries }) => ({
  name,
  queries: queries.filter(query => query.split('\n').some(line => {
    const sql = line.trim();
    return sql.length > 0 && !sql.startsWith('--');
  })),
}));

const workerOptions = {
  main: './src/middleware/deployment-test-worker.ts',
  wrangler: { configPath: './wrangler.toml' },
  miniflare: {
    bindings: { STREAM_POLL_INTERVAL_MS: '25', DESTINATIONS_MODE: 'off', TEST_MIGRATIONS: executableMigrations },
  },
};

export default defineConfig({
  resolve: { alias: { '@hiboss/panel-runtime': fileURLToPath(new URL('../panel-runtime/src/index.ts', import.meta.url)) } },
  plugins: [cloudflareTest(workerOptions)],
  test: {
    globals: true,
    // Worker stream tests use the injected 25ms poll interval; this timeout covers D1 setup.
    testTimeout: 15_000,
    // Serialize worker files so concurrent Miniflare runtimes do not starve D1 setup.
    fileParallelism: false,
    pool: cloudflarePool(workerOptions),
  },
});
