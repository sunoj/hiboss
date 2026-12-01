// Unit tests for server/scripts/setup-lib.mjs parsing, patching, and formatting helpers.
const { test } = require('node:test');
const assert = require('node:assert/strict');

async function loadLib() {
  return import('./setup-lib.mjs');
}

test('extractConfiguredDatabaseId ignores template placeholders and reads real UUIDs', async () => {
  const lib = await loadLib();
  assert.equal(lib.extractConfiguredDatabaseId('database_id = "<your-d1-database-id>"'), null);
  assert.equal(
    lib.extractConfiguredDatabaseId('database_id = "11111111-2222-3333-4444-555555555555"'),
    '11111111-2222-3333-4444-555555555555',
  );
});

test('patchDatabaseId replaces placeholder cleanly and rejects malformed IDs', async () => {
  const lib = await loadLib();
  const sample = '[[d1_databases]]\nbinding = "DB"\ndatabase_id = "<your-d1-database-id>"\n';
  const uuid = '11111111-2222-3333-4444-555555555555';
  const patched = lib.patchDatabaseId(sample, uuid);
  assert.match(patched, new RegExp(`database_id = "${uuid}"`));
  assert.throws(() => lib.patchDatabaseId(sample, 'not-a-uuid'));
});

test('D1 database ID extraction handles wrangler list JSON and create output', async () => {
  const lib = await loadLib();
  const uuid = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
  const listJson = JSON.stringify([{ name: 'other', uuid: '00000000-0000-0000-0000-000000000000' }, { name: 'hiboss-db', uuid }]);
  assert.equal(lib.findD1DatabaseIdFromList(listJson, 'hiboss-db'), uuid);
  assert.equal(lib.findD1DatabaseIdFromList('invalid json', 'hiboss-db'), null);

  const createOut = `Created your new D1 database.\n[[d1_databases]]\ndatabase_id = "${uuid}"\n`;
  assert.equal(lib.extractD1DatabaseIdFromCreate(createOut), uuid);
});

test('extractWorkerUrl returns the deployed workers.dev origin', async () => {
  const lib = await loadLib();
  const output = 'Uploaded hiboss-server\nPublished hiboss-server\n  https://hiboss-server.alice.workers.dev\n';
  assert.equal(lib.extractWorkerUrl(output), 'https://hiboss-server.alice.workers.dev');
  assert.equal(lib.extractWorkerUrl('no url here'), null);
});

test('isAlreadyExistsError and hasNamedSecret detect idempotent cloudflare state', async () => {
  const lib = await loadLib();
  assert.equal(lib.isAlreadyExistsError('Bucket hiboss-attachments already exists (code 10004)'), true);
  assert.equal(lib.isAlreadyExistsError('Unauthorized'), false);
  const secrets = JSON.stringify([{ name: 'BOOTSTRAP_SECRET', type: 'secret_text' }]);
  assert.equal(lib.hasNamedSecret(secrets, 'BOOTSTRAP_SECRET'), true);
  assert.equal(lib.hasNamedSecret(secrets, 'APNS_AUTH_KEY'), false);
});

test('formatNextSteps includes install step when CLI is missing and omits it when present', async () => {
  const lib = await loadLib();
  const withoutCli = lib.formatNextSteps({
    serverUrl: 'https://hiboss-server.demo.workers.dev',
    secretConfigured: true,
    generatedSecret: 'deadbeef',
    hasCli: false,
  });
  assert.match(withoutCli, /curl -fsSL https:\/\/hiboss\.org\/install\.sh \| sh/);
  assert.match(withoutCli, /hiboss setup --server https:\/\/hiboss-server\.demo\.workers\.dev/);

  const withCli = lib.formatNextSteps({
    serverUrl: 'https://hiboss-server.demo.workers.dev',
    secretConfigured: true,
    generatedSecret: null,
    hasCli: true,
  });
  assert.doesNotMatch(withCli, /install\.sh/);
  assert.match(withCli, /1\. On your first machine/);
});
