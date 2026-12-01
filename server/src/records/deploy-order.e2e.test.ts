// Audit round 1 (G): the Worker may deploy before migration 0080 is applied. With the 0075 tables
// still in place (an old channel_templates without id/spec/status, no channel_records) a webhook
// message must be stored and answered as usual; it just reads no template. This file reshapes the
// schema, so it runs on its own storage.
import { env } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { createChannel, deploy, messageIds, post, seedTemplateFixtures, stampOf } from './test-channel';

beforeAll(seedTemplateFixtures);

it('stores a webhook message when the template tables still have their 0075 shape', async () => {
  const channel = await createChannel('deploy-bot before 0080');
  await env.DB.batch([
    'DROP TABLE IF EXISTS channel_record_series', 'DROP TABLE IF EXISTS channel_record_hours',
    'DROP TABLE IF EXISTS channel_records', 'DROP TABLE IF EXISTS channel_templates',
    `CREATE TABLE channel_templates (session_id TEXT NOT NULL, template TEXT NOT NULL, next_attempt INTEGER NOT NULL,
      field TEXT, PRIMARY KEY (session_id, template))`,
  ].map((sql) => env.DB.prepare(sql)));
  await post(channel, { embeds: [deploy('api', '1', '1 s'), { title: 'Disk almost full', color: 0xed4245 }] });
  const [message] = await messageIds(channel);
  expect(await stampOf(message)).toEqual({ kind: 'alert', severity: 'critical', suppressed: false });
});

it('stores a webhook message when the template tables do not exist at all', async () => {
  const channel = await createChannel('deploy-bot no tables');
  await env.DB.prepare('DROP TABLE IF EXISTS channel_templates').run();
  await post(channel, { embeds: [deploy('api', '2', '1 s')] });
  expect(await messageIds(channel)).toHaveLength(1);
});
