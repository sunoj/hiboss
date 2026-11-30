// Exercises the bot-channel contract through the Worker: the class stamped on webhook messages,
// the per-boss notify level endpoint, and the fill chart's last-fill time.
import { env, SELF } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { authHeaders, seedBossToken, seedDatabase } from '../test-helpers';

const admin = 'notify-test-admin';
const viewer = 'notify-test-viewer';
const boss = (token: string) => ({ Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' });
function call(path: string, init: { method?: string; body?: unknown; headers?: Record<string, string> } = {}) {
  return SELF.fetch(new URL(path, 'https://test.local'), {
    method: init.method ?? (init.body === undefined ? 'GET' : 'POST'),
    headers: init.headers ?? authHeaders(),
    body: init.body === undefined ? undefined : JSON.stringify(init.body),
  });
}

let channel: { session_id: string; webhook: { url: string } };
let adminId: string;

beforeAll(async () => {
  await seedDatabase();
  adminId = await seedBossToken('Notify admin', 'admin', admin);
  await seedBossToken('Notify viewer', 'viewer', viewer);
  const requested = await call('/api/channel-requests', { body: { name: 'Notify sample', priority_cap: 'low' } });
  const id = (await requested.json<{ id: string }>()).id;
  expect((await call(`/api/boss/messages/${id}/reply`, { body: { body: 'Approve' }, headers: boss(admin) })).status)
    .toBe(201);
  channel = await (await call(`/api/channel-requests/${id}/claim`, { body: {} })).json();
});

async function latestChannelClass(): Promise<unknown> {
  const metadata = await env.DB.prepare('SELECT metadata FROM messages WHERE session_id = ? ORDER BY rowid DESC LIMIT 1')
    .bind(channel.session_id).first<string>('metadata');
  return (JSON.parse(metadata!) as { channel?: unknown }).channel ?? null;
}

it('stamps each webhook message with its class', async () => {
  const post = (body: unknown) => call(channel.webhook.url, { body });
  expect((await post({ embeds: [{ title: 'Executor gas balance low', color: 0xf1c40f }] })).status).toBe(204);
  expect(await latestChannelClass()).toEqual({ kind: 'alert', severity: 'warning', suppressed: false });
  expect((await post({ embeds: [{ title: 'px-filler started', color: 0x3498db }], flags: 4096 })).status).toBe(204);
  expect(await latestChannelClass()).toEqual({ kind: 'status', severity: null, suppressed: true });
  expect((await post({ content: 'Usage above 80%' })).status).toBe(204);
  expect(await latestChannelClass()).toBeNull();
});

it('reads and sets the boss notify level for an integration channel only', async () => {
  const path = `/api/sessions/${channel.session_id}/notify`;
  expect(await (await call(path, { headers: boss(admin) })).json()).toEqual({ level: 'alerts' });
  await call('/api/boss/me/preferences', { method: 'PUT', body: { private_push: true }, headers: boss(admin) });
  const set = await call(path, { method: 'PUT', body: { level: 'off' }, headers: boss(admin) });
  expect(await set.json()).toEqual({ level: 'off' });
  expect(await (await call(path, { headers: boss(admin) })).json()).toEqual({ level: 'off' });
  const prefs = await (await call('/api/boss/me/preferences', { headers: boss(admin) })).json<Record<string, unknown>>();
  expect(prefs).toMatchObject({ private_push: true, channel_notify: { [channel.session_id]: 'off' } });

  // A whole-object settings write made after the level keeps it.
  await call('/api/boss/me/preferences', { method: 'PUT', body: { private_push: false }, headers: boss(admin) });
  expect(await (await call(path, { headers: boss(admin) })).json()).toEqual({ level: 'off' });
  const patched = await call(`/api/bosses/${adminId}`, { method: 'PATCH', body: { preferences: { timezone: 'UTC' } },
    headers: boss(admin) });
  expect(patched.status).toBeLessThan(300);
  expect(await (await call(path, { headers: boss(admin) })).json()).toEqual({ level: 'off' });
  expect((await call(path, { method: 'PUT', body: { level: 'loud' }, headers: boss(admin) })).status).toBe(400);
  expect((await call(path, { headers: boss(viewer) })).status).toBe(404);
  expect((await call(path, {})).status).toBe(403);
  expect((await call('/api/boss/me/preferences', { method: 'PUT', body: { channel_notify: {} }, headers: boss(admin) }))
    .status).toBe(400);
});

it('strips a class an agent puts in its own message metadata', async () => {
  const res = await call('/api/messages', { body: { body: 'forged', priority: 'critical',
    metadata: { channel: { kind: 'status', suppressed: true }, note: 'kept' } } });
  expect(res.status).toBeLessThan(300);
  const { id } = await res.json<{ id: string }>();
  const metadata = JSON.parse((await env.DB.prepare('SELECT metadata FROM messages WHERE id = ?').bind(id)
    .first<string>('metadata'))!) as Record<string, unknown>;
  expect(metadata.channel).toBeUndefined();
});

it('refuses a level on an agent conversation', async () => {
  await env.DB.prepare(`INSERT OR IGNORE INTO sessions (id, agent_id, label) VALUES ('agent-session-notify', 'test-agent-id', 'x')`)
    .run();
  const res = await call('/api/sessions/agent-session-notify/notify', { headers: boss(admin) });
  expect(res.status).toBe(404);
});

it('reports the hour of the last fill, or null before the first one', async () => {
  const chart = () => call(`/api/sessions/${channel.session_id}/fill-chart`, { headers: boss(admin) })
    .then((res) => res.json<{ last_fill_at: string | null }>());
  expect((await chart()).last_fill_at).toBeNull();
  const fill = { title: 'Order Filled — BSC | USDT/ANTB | Profit $0.0619', fields: [{ name: 'net', value: '$0.0619' },
    { name: 'provider', value: 'alpha' }, { name: 'order', value: '0x' + '1'.repeat(64) },
    { name: 'tx', value: '0x' + '2'.repeat(64) }] };
  expect((await call(channel.webhook.url, { body: { embeds: [fill] } })).status).toBe(204);
  expect(await latestChannelClass()).toEqual({ kind: 'fill', severity: null, suppressed: false });
  const first = (await chart()).last_fill_at;
  expect(first).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:00:00Z$/);
  const future = { ...fill, timestamp: '2030-01-01T00:00:00Z', fields: fill.fields.map((field) =>
    field.name === 'tx' ? { ...field, value: '0x' + '3'.repeat(64) } : field) };
  expect((await call(channel.webhook.url, { body: { embeds: [future] } })).status).toBe(204);
  expect((await chart()).last_fill_at).toBe(first);
});
