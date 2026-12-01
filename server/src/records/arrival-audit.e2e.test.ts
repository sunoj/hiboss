// Audit round 1, arrival: the hour comes from the stored row, a record statement never costs the
// message, an alert embed beside a record still alerts, a repeated identity is not stamped twice, the
// cascade has indexes leading with template_id, and an agent's template lands on its webhook's session.
import { env } from 'cloudflare:test';
import { afterEach, beforeAll, expect, it, vi } from 'vitest';
import {
  call, charts, createChannel, createTemplate, deploy, deploySpec, messageIds, post, seedTemplateFixtures, setStatus,
  stampOf, type TestChannel,
} from './test-channel';

beforeAll(seedTemplateFixtures);
afterEach(() => { vi.useRealTimers(); });

async function activeTemplate(channel: TestChannel, spec: object = deploySpec): Promise<string> {
  const { id } = await createTemplate(channel, spec);
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
  return id;
}

it('C: arrival takes the hour from the stored created_at, as the rebuild does', async () => {
  const channel = await createChannel('deploy-bot clock');
  await activeTemplate(channel);
  // The Worker's clock disagrees with the database's: the row's created_at is the one that counts.
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(Date.UTC(2020, 0, 1, 3));
  await post(channel, { embeds: [deploy('api', '1', '1 s')] });
  vi.useRealTimers();
  const { results } = await env.DB.prepare(`SELECT r.hour, m.created_at FROM channel_records r
    JOIN messages m ON m.id = r.message_id WHERE r.session_id = ?`).bind(channel.session_id).all<{ hour: string; created_at: string }>();
  expect(results).toHaveLength(1);
  expect(results[0].hour).toBe(results[0].created_at.slice(0, 13).replace(' ', 'T'));
});

it('I1: a record beside an unmatched alert embed is stamped as the alert and keeps its records', async () => {
  const channel = await createChannel('deploy-bot mixed');
  const id = await activeTemplate(channel);
  await post(channel, { embeds: [deploy('api', '1', '1 s'), { title: 'Disk almost full', color: 0xed4245 }] });
  const [message] = await messageIds(channel);
  expect(await stampOf(message)).toEqual({ kind: 'alert', severity: 'critical', suppressed: false,
    records: [{ template: id, embed: 0, units: 10, columns: { service: 'api', build: '1', duration: '1 s' } }] });
  expect((await charts(channel))[0].series).toMatchObject([{ series: 'api', events: 1 }]);
});

it('I2: a repeated identity is not stamped as a record again', async () => {
  const channel = await createChannel('deploy-bot repeat');
  await activeTemplate(channel);
  await post(channel, { embeds: [deploy('api', '1', '1 s')] });
  await post(channel, { embeds: [deploy('api', '1', '1 s'), deploy('api', '2', '1 s')] });
  await post(channel, { embeds: [deploy('api', '1', '1 s')] });
  const [first, mixed, repeat] = await messageIds(channel);
  expect((await stampOf(first))?.kind).toBe('record');
  expect((await stampOf(mixed))?.records).toMatchObject([{ embed: 1, columns: { build: '2' } }]);
  // N1: still a record (a matched embed never alerts), with nothing stamped again.
  expect(await stampOf(repeat)).toEqual({ kind: 'record', severity: null, suppressed: false, records: [] });
});

it('G: a template deleted while the message is written costs the record, never the message', async () => {
  const channel = await createChannel('deploy-bot vanish');
  await activeTemplate(channel);
  await env.DB.prepare(`CREATE TRIGGER vanish_template AFTER INSERT ON messages WHEN NEW.session_id = '${channel.session_id}'
    BEGIN DELETE FROM channel_templates WHERE session_id = NEW.session_id; END`).run();
  try {
    await post(channel, { embeds: [deploy('api', '1', '1 s')] });
  } finally {
    await env.DB.prepare('DROP TRIGGER vanish_template').run();
  }
  expect(await messageIds(channel)).toHaveLength(1);
});

it('G: a rebuild tolerates a template deleted midway', async () => {
  const channel = await createChannel('deploy-bot vanish rebuild');
  const { id } = await createTemplate(channel);
  for (const build of ['1', '2', '3']) await post(channel, { embeds: [deploy('api', build, '1 s')] });
  await env.DB.prepare(`CREATE TRIGGER vanish_midway AFTER UPDATE OF metadata ON messages
    WHEN NEW.session_id = '${channel.session_id}'
    BEGIN DELETE FROM channel_templates WHERE session_id = NEW.session_id; END`).run();
  try {
    expect((await setStatus(channel, id, 'active')).status).toBe(200);
  } finally {
    await env.DB.prepare('DROP TRIGGER vanish_midway').run();
  }
});

it('I6: every table that cascades from a template has an index leading with template_id', async () => {
  for (const table of ['channel_records', 'channel_record_hours', 'channel_record_series']) {
    const { results } = await env.DB.prepare(`SELECT il.name FROM pragma_index_list(?) il
      WHERE (SELECT ii.name FROM pragma_index_info(il.name) ii WHERE ii.seqno = 0) = 'template_id'`)
      .bind(table).all<{ name: string }>();
    expect(results.length, table).toBeGreaterThan(0);
  }
});

it("I7: an admin agent's template lands on the session of the integration's webhook", async () => {
  const channel = await createChannel('deploy-bot sessions');
  await env.DB.prepare(`INSERT INTO sessions (id, agent_id, label, started_at)
    VALUES ('tpl-older-session', ?, 'older', '2020-01-01 00:00:00')`).bind(channel.agent_id).run();
  const response = await call(`/api/integrations/${channel.agent_id}/templates`, { method: 'PUT', body: { spec: deploySpec } });
  expect(response.status).toBe(200);
  expect(await response.json()).toMatchObject({ session_id: channel.session_id });
});
