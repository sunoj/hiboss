// Audit round 1, rebuilds: a spec change always clears the template's records, an activation always
// rebuilds and must name the row the boss saw, a rebuild is per channel (first match across every active
// template), each message's statements commit together, and admitted series live in their own table.
import { env } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import {
  call, charts, createChannel, createTemplate, deploy, deploySpec, messageIds, post, putTemplate,
  seedTemplateFixtures, setStatus, stampOf, type TestChannel,
} from './test-channel';

beforeAll(seedTemplateFixtures);

async function activeTemplate(channel: TestChannel, spec: object): Promise<string> {
  const { id } = await createTemplate(channel, spec);
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
  return id;
}

const count = (sql: string, ...values: string[]) => env.DB.prepare(sql).bind(...values).first<number>('n');

it('A: a spec changed while disabled drops the old records, so activation counts each event once', async () => {
  const channel = await createChannel('deploy-bot disable-edit');
  const id = await activeTemplate(channel, deploySpec);
  await post(channel, { embeds: [deploy('api', '1', '3.0 s')] });
  expect((await setStatus(channel, id, 'disabled')).status).toBe(200);
  // A new identity: the old digest would stay beside the new one if the old records survived.
  expect((await putTemplate(channel, id, { spec: { ...deploySpec, identity: ['build'] } })).status).toBe(200);
  expect(await count('SELECT COUNT(*) AS n FROM channel_records WHERE template_id = ?', id)).toBe(0);
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
  const [chart] = await charts(channel);
  expect(chart.series).toEqual([{ series: 'api', events: 1, valued: 1, value_units: 30 }]);
});

it('A: activating an active template again rebuilds, which repairs a failed rebuild', async () => {
  const channel = await createChannel('deploy-bot repair');
  const id = await activeTemplate(channel, deploySpec);
  await post(channel, { embeds: [deploy('api', '1', '3.0 s')] });
  await env.DB.batch(['channel_record_hours', 'channel_records'].map((table) =>
    env.DB.prepare(`DELETE FROM ${table} WHERE template_id = ?`).bind(id)));
  expect(await charts(channel)).toMatchObject([{ series: [] }]);
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
  expect((await charts(channel))[0].series).toEqual([{ series: 'api', events: 1, valued: 1, value_units: 30 }]);
});

it('H: activation names the row the boss saw (if_updated_at), else 409 changed', async () => {
  const channel = await createChannel('deploy-bot confirm');
  const { id } = await createTemplate(channel);
  const path = `/api/sessions/${channel.session_id}/templates/${id}`;
  for (const body of [{ status: 'active' }, { status: 'active', if_updated_at: '2020-01-01T00:00:00.000Z' }]) {
    const response = await call(path, { method: 'PUT', body, as: 'manager' });
    expect(response.status).toBe(409);
    expect(await response.json()).toEqual({ reason: 'changed' });
  }
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
});

it('B: a rebuild applies first match across the channel, so overlapping templates never double count', async () => {
  const channel = await createChannel('deploy-bot overlap');
  // Created first, so it reads a deploy first once it is active.
  const specific = await createTemplate(channel, deploySpec);
  const broad = await activeTemplate(channel, { version: 1, name: 'Anything deploy', match: { titlePrefix: 'Deploy' },
    identity: ['build'], columns: ['build'] });
  await post(channel, { embeds: [deploy('api', '1', '3.0 s')] });
  await post(channel, { embeds: [deploy('api', '2', '3.0 s')] });
  // The first message moves out of the rebuilt window with its record: it stays as it is.
  const [old] = await messageIds(channel);
  await env.DB.batch([
    env.DB.prepare(`UPDATE messages SET created_at = datetime('now', '-2 days') WHERE id = ?`).bind(old),
    env.DB.prepare(`UPDATE channel_records SET hour = '2020-01-01T00' WHERE message_id = ?`).bind(old),
  ]);
  expect((await setStatus(channel, specific.id, 'active')).status).toBe(200);
  const [specificChart, broadChart] = await charts(channel);
  expect(specificChart.series).toEqual([{ series: 'api', events: 1, valued: 1, value_units: 30 }]);
  expect(broadChart.series).toEqual([]);
  const [, recent] = await messageIds(channel);
  expect(await stampOf(recent)).toMatchObject({ records: [{ template: specific.id }] });
  expect(await count('SELECT COUNT(*) AS n FROM channel_records WHERE template_id = ? AND message_id = ?', broad, old))
    .toBe(1);
});

it('F: a failed rebuild never leaves records without their stamp, and admitted series are kept per day', async () => {
  const channel = await createChannel('deploy-bot atomic');
  const { id } = await createTemplate(channel, deploySpec);
  // 17 messages of two records: 3 statements each, so one message straddles a 50-statement chunk.
  for (let index = 0; index < 17; index += 1) {
    await post(channel, { embeds: [deploy('api', `${index}a`, '1 s'), deploy('web', `${index}b`, '1 s')] });
  }
  const ids = await messageIds(channel);
  await env.DB.prepare(`CREATE TRIGGER fail_restamp AFTER UPDATE OF metadata ON messages
    WHEN NEW.id = '${ids[16]}' BEGIN SELECT RAISE(ABORT, 'restamp refused'); END`).run();
  const failed = await setStatus(channel, id, 'active').catch(() => null);
  expect(failed?.status ?? 500).toBeGreaterThanOrEqual(500);
  for (const message of ids) {
    const records = await count('SELECT COUNT(*) AS n FROM channel_records WHERE message_id = ?', message);
    const stamped = ((await stampOf(message))?.records as unknown[] | undefined)?.length ?? 0;
    expect(records).toBe(stamped);
  }
  await env.DB.prepare('DROP TRIGGER fail_restamp').run();
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
  expect((await charts(channel))[0].series.map((row) => row.events)).toEqual([17, 17]);
  const { results } = await env.DB.prepare('SELECT series FROM channel_record_series WHERE template_id = ? ORDER BY series')
    .bind(id).all<{ series: string }>();
  expect(results.map((row) => row.series)).toEqual(['api', 'web']);
});
