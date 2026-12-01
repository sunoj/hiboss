// Audit round 2: a repeated coloured record never becomes an alert, a rebuild keeps the stamp of a message
// whose own record survives the clear, and a record arriving during a rebuild is kept. Made-up bots only.
import { env } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { channelPushPriority } from '../push/channel-notify';
import { rebuildWindow } from './rebuild';
import {
  charts, createChannel, createTemplate, deploy, deploySpec, messageIds, post, seedTemplateFixtures, setStatus,
  stampOf, type TestChannel,
} from './test-channel';

beforeAll(seedTemplateFixtures);

async function activeTemplate(channel: TestChannel): Promise<string> {
  const { id } = await createTemplate(channel, deploySpec);
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
  return id;
}

const recordCount = (message: string) => env.DB.prepare('SELECT COUNT(*) AS n FROM channel_records WHERE message_id = ?')
  .bind(message).first<number>('n');

it('N1: a repeated red record is stamped a record with no stamps, and never pushes at level alerts', async () => {
  const channel = await createChannel('deploy-bot red repeat');
  await activeTemplate(channel);
  const red = deploy('api', '1', '1 s', { color: 0xed4245 });
  await post(channel, { embeds: [red] });
  await post(channel, { embeds: [red] });
  const [first, repeat] = await messageIds(channel);
  expect(await stampOf(first)).toMatchObject({ kind: 'record', severity: null, records: [{ embed: 0 }] });
  expect(await stampOf(repeat)).toEqual({ kind: 'record', severity: null, suppressed: false, records: [] });
  const metadata = JSON.stringify({ source: 'webhook', channel: await stampOf(repeat) });
  expect(channelPushPriority({ metadata, priority: 'normal', session_id: channel.session_id }, null)).toBeNull();
  expect(await recordCount(repeat)).toBe(0);
});

it('N2: a rebuild keeps the stamp of a message whose own record sits before the window', async () => {
  const channel = await createChannel('deploy-bot early stamp');
  const id = await activeTemplate(channel);
  // Within the 48 h skew of arrival, so the record's hour is the embed's: 30 h ago, before the 24 h window.
  const early = new Date(Date.now() - 30 * 3_600_000).toISOString();
  await post(channel, { embeds: [deploy('api', '1', '1 s', { timestamp: early })] });
  const [message] = await messageIds(channel);
  expect(await stampOf(message)).toMatchObject({ kind: 'record', records: [{ template: id, embed: 0 }] });
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
  expect(await stampOf(message)).toMatchObject({ kind: 'record', records: [{ template: id, embed: 0 }] });
  expect(await recordCount(message)).toBe(1);
});

it('N3: a record that arrives between the rebuild read and its clear is kept', async () => {
  const channel = await createChannel('deploy-bot during rebuild');
  await activeTemplate(channel);
  await post(channel, { embeds: [deploy('api', '1', '1 s')] });
  let arrived = false;
  // The first batch a rebuild sends is the clear: a delivery lands just before it.
  const db = new Proxy(env.DB, { get(target, key) {
    const value: unknown = Reflect.get(target, key, target);
    if (key !== 'batch') return typeof value === 'function' ? value.bind(target) : value;
    return async (statements: D1PreparedStatement[]) => {
      if (!arrived) { arrived = true; await post(channel, { embeds: [deploy('api', '2', '1 s')] }); }
      return target.batch(statements);
    };
  } });
  await rebuildWindow(db, { session: channel.session_id, agent: channel.agent_id });
  expect(arrived).toBe(true);
  const [, during] = await messageIds(channel);
  expect(await recordCount(during)).toBe(1);
  expect((await charts(channel))[0].series).toMatchObject([{ series: 'api', events: 2 }]);
});
