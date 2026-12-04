// Exercises per-boss handled state of bot-channel alerts through the Worker: the list, marking one, marking all
// (the watermark), unmarking, roles and visibility, the 7-day count, the 1-day latest, the cap and cross-channel ids.
import { env, SELF } from 'cloudflare:test';
import { beforeAll, describe, expect, it } from 'vitest';
import { ALERT_SQL } from '../integrations/channel-alerts-query';
import { authHeaders, seedBossToken, seedDatabase } from '../test-helpers';

const admin = 'alerts-test-admin';
const viewer = 'alerts-test-viewer';
const boss = (token: string) => ({ Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' });
const AMBER = 0xf1c40f;
const RED = 0xe74c3c;

interface Entry { session_id: string; handled_through: string | null; handled: string[]; unhandled: number;
  latest_unhandled: { id: string; title: string; severity: string; created_at: string } | null }
interface Channel { session_id: string; webhook: { url: string } }

function call(path: string, init: { method?: string; body?: unknown; headers?: Record<string, string> } = {}) {
  return SELF.fetch(new URL(path, 'https://test.local'), {
    method: init.method ?? (init.body === undefined ? 'GET' : 'POST'),
    headers: init.headers ?? authHeaders(),
    body: init.body === undefined ? undefined : JSON.stringify(init.body),
  });
}

async function openChannel(name: string, cap: string): Promise<Channel> {
  const requested = await call('/api/channel-requests', { body: { name, priority_cap: cap } });
  const id = (await requested.json<{ id: string }>()).id;
  expect((await call(`/api/boss/messages/${id}/reply`, { body: { body: 'Approve' }, headers: boss(admin) })).status)
    .toBe(201);
  return (await call(`/api/channel-requests/${id}/claim`, { body: {} })).json();
}

async function post(channel: Channel, body: unknown): Promise<string> {
  const res = await call(`${channel.webhook.url}?wait=true`, { body });
  expect(res.status).toBe(200);
  return (await res.json<{ id: string }>()).id;
}

const alert = (channel: Channel, title: string, color = AMBER) => post(channel, { embeds: [{ title, color }] });

/** Spreads arrivals over distinct seconds, since created_at is stored to the second. */
async function age(id: string, secondsAgo: number): Promise<void> {
  await env.DB.prepare(`UPDATE messages SET created_at = datetime('now', ?) WHERE id = ?`)
    .bind(`-${secondsAgo} seconds`, id).run();
}

async function list(token = admin): Promise<Entry[]> {
  const res = await call('/api/boss/channel-alerts', { headers: boss(token) });
  expect(res.status).toBe(200);
  return (await res.json<{ channels: Entry[] }>()).channels;
}

async function entryOf(channel: Channel, token = admin): Promise<Entry | undefined> {
  return (await list(token)).find((entry) => entry.session_id === channel.session_id);
}

const handled = (channel: Channel) => `/api/sessions/${channel.session_id}/alerts/handled`;
const mark = (channel: Channel, body: unknown, token = admin) =>
  call(handled(channel), { body, headers: boss(token) });
const unmark = (channel: Channel, id: string, token = admin) =>
  call(`${handled(channel)}/${id}`, { method: 'DELETE', headers: boss(token) });

let first: Channel;
let second: Channel;
let loud: Channel;
let viewerId: string;
const ids: Record<string, string> = {};

beforeAll(async () => {
  await seedDatabase();
  await seedBossToken('Alerts admin', 'admin', admin);
  viewerId = await seedBossToken('Alerts viewer', 'viewer', viewer);
  first = await openChannel('Alerts first', 'low');
  second = await openChannel('Alerts second', 'low');
  loud = await openChannel('Alerts loud', 'high');
  ids.old = await alert(first, 'Queue depth high');
  ids.status = await post(first, { embeds: [{ title: 'Deploy started', color: 0x3498db }] });
  ids.middle = await alert(first, 'Executor gas balance low');
  ids.newest = await alert(first, 'Signer offline', RED);
  for (const [index, key] of ['old', 'status', 'middle', 'newest'].entries()) await age(ids[key], 40 - index * 10);
  ids.other = await alert(second, 'Disk nearly full');
});

describe('GET /api/boss/channel-alerts', () => {
  it('lists every visible integration channel with its latest unhandled alert', async () => {
    const entries = await list();
    expect(entries.map((entry) => entry.session_id)).toEqual(
      expect.arrayContaining([first.session_id, second.session_id, loud.session_id]));
    const entry = await entryOf(first);
    expect(entry).toMatchObject({ handled_through: null, handled: [], unhandled: 3,
      latest_unhandled: { id: ids.newest, title: 'Signer offline', severity: 'critical' } });
    expect(entry?.latest_unhandled?.created_at).toMatch(/^\d{4}-\d\d-\d\dT.*Z$/);
    expect(await entryOf(loud)).toMatchObject({ unhandled: 0, latest_unhandled: null });
  });

  it('needs a boss and shows a viewer only granted channels', async () => {
    expect((await call('/api/boss/channel-alerts')).status).toBe(403);
    expect(await list(viewer)).toEqual([]);
  });

  it('counts an alert older than a day but never offers it as the latest', async () => {
    const quiet = await openChannel('Alerts quiet', 'low');
    const stale = await alert(quiet, 'Executor gas balance low on BSC');
    await env.DB.prepare(`UPDATE messages SET created_at = datetime('now', '-2 days') WHERE id = ?`).bind(stale).run();
    expect(await entryOf(quiet)).toMatchObject({ unhandled: 1, latest_unhandled: null });
    const fresh = await alert(quiet, 'Executor gas balance low on Arbitrum');
    expect(await entryOf(quiet)).toMatchObject({ unhandled: 2, latest_unhandled: { id: fresh } });
  });

  it('counts an unstamped webhook message of high priority as an alert, never a low one', async () => {
    const text = await post(loud, { content: 'Usage above 95%' });
    expect(await entryOf(loud)).toMatchObject({ unhandled: 1, latest_unhandled: { id: text, severity: 'warning' } });
    const quiet = await post(first, { content: 'Usage above 80%' });
    expect((await mark(first, { message_id: quiet })).status).toBe(404);
  });
});

describe('POST and DELETE /api/sessions/:id/alerts/handled', () => {
  it('marks one alert, moves the latest to the next one, and unmarks it', async () => {
    const res = await mark(first, { message_id: ids.newest });
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ session_id: first.session_id, handled: [ids.newest], unhandled: 2,
      latest_unhandled: { id: ids.middle, severity: 'warning' } });
    expect((await mark(first, { message_id: ids.newest })).status).toBe(200);
    expect((await entryOf(first))?.handled).toEqual([ids.newest]);
    const undone = await unmark(first, ids.newest);
    expect(await undone.json()).toMatchObject({ handled: [], unhandled: 3, latest_unhandled: { id: ids.newest } });
    const audit = await env.DB.prepare(`SELECT action FROM audit_log WHERE resource_id = ? AND action LIKE 'channel.alert.%'
      ORDER BY rowid`).bind(ids.newest).all<{ action: string }>();
    expect(audit.results.map((row) => row.action)).toEqual(['channel.alert.handled', 'channel.alert.handled',
      'channel.alert.unhandled']);
  });

  it('refuses a status message, another channel\'s alert, a bad body and an unknown channel', async () => {
    expect((await mark(first, { message_id: ids.status })).status).toBe(404);
    expect((await mark(first, { message_id: ids.other })).status).toBe(404);
    expect((await unmark(first, ids.other)).status).toBe(404);
    expect((await mark(first, { message_id: 'missing' })).status).toBe(404);
    expect((await mark(first, {})).status).toBe(400);
    expect((await mark(first, { all: true, message_id: ids.old })).status).toBe(400);
    expect((await call('/api/sessions/no-such-session/alerts/handled', { body: { all: true }, headers: boss(admin) }))
      .status).toBe(404);
    expect((await call(handled(first), { body: { all: true } })).status).toBe(403);
  });

  it('hides a channel from a viewer without access, and lets a granted viewer mark its own state', async () => {
    expect((await mark(first, { message_id: ids.newest }, viewer)).status).toBe(404);
    const agent = await env.DB.prepare('SELECT agent_id FROM sessions WHERE id = ?').bind(first.session_id)
      .first<string>('agent_id');
    await env.DB.prepare('INSERT INTO boss_agent_access (boss_id, agent_id) VALUES (?, ?)').bind(viewerId, agent).run();
    expect((await list(viewer)).map((entry) => entry.session_id)).toEqual([first.session_id]);
    expect(await (await mark(first, { message_id: ids.newest }, viewer)).json()).toMatchObject({ unhandled: 2 });
    expect(await entryOf(first)).toMatchObject({ handled: [], unhandled: 3 });
    expect((await unmark(first, ids.newest, viewer)).status).toBe(200);
  });

  it('marks all with a watermark at the newest alert; a later alert is unhandled', async () => {
    await mark(first, { message_id: ids.middle });
    const res = await mark(first, { all: true });
    const newest = await env.DB.prepare('SELECT created_at FROM messages WHERE id = ?').bind(ids.newest)
      .first<string>('created_at');
    expect(await res.json()).toMatchObject({ handled: [], unhandled: 0, latest_unhandled: null,
      handled_through: new Date(`${newest!.replace(' ', 'T')}Z`).toISOString() });
    expect(await env.DB.prepare('SELECT COUNT(*) AS n FROM channel_alerts_handled WHERE session_id = ?')
      .bind(first.session_id).first<number>('n')).toBe(0);
    const late = await alert(first, 'Signer offline again', RED);
    await mark(first, { message_id: late });
    expect(await entryOf(first)).toMatchObject({ handled: [late], unhandled: 0 });
    await unmark(first, late);
    expect(await entryOf(first)).toMatchObject({ handled: [], unhandled: 1, latest_unhandled: { id: late } });
    expect(await entryOf(second)).toMatchObject({ unhandled: 1, handled_through: null });
    ids.late = late;
  });

  it('unmarks an alert below the watermark and keeps the others handled', async () => {
    await mark(first, { all: true });
    const res = await unmark(first, ids.middle);
    const entry = await res.json<Entry>();
    const old = await env.DB.prepare('SELECT created_at FROM messages WHERE id = ?').bind(ids.old)
      .first<string>('created_at');
    expect(entry.handled_through).toBe(new Date(`${old!.replace(' ', 'T')}Z`).toISOString());
    expect(entry.handled.sort()).toEqual([ids.newest, ids.late].sort());
    expect(entry).toMatchObject({ unhandled: 1, latest_unhandled: { id: ids.middle } });
    const oldest = await unmark(first, ids.old);
    expect(await oldest.json()).toMatchObject({ handled_through: null, unhandled: 2 });
  });

  it('counts only the last 7 days, caps the count at 99 and prunes rows handled over 30 days ago', async () => {
    await mark(second, { all: true });
    const stale = await alert(second, 'Old warning');
    await env.DB.prepare(`UPDATE messages SET created_at = datetime('now', '-8 days') WHERE id = ?`).bind(stale).run();
    await env.DB.prepare('DELETE FROM channel_alert_watermarks WHERE session_id = ?').bind(second.session_id).run();
    expect(await entryOf(second)).toMatchObject({ unhandled: 1, latest_unhandled: { id: ids.other } });
    await env.DB.prepare(`INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, session_id,
        metadata, created_at)
      WITH RECURSIVE n(x) AS (VALUES(0) UNION ALL SELECT x + 1 FROM n WHERE x < 119)
      SELECT 'alerts-bulk-' || x, s.agent_id, 'agent_to_boss', 'async', 'api', 'Bulk ' || x, 'sent', s.id,
        '{"source":"webhook","channel":{"kind":"alert","severity":"warning","suppressed":false}}',
        datetime('now', '-' || (x + 60) || ' minutes') FROM n, sessions s WHERE s.id = ?`).bind(second.session_id).run();
    expect((await entryOf(second))?.unhandled).toBe(99);
    await env.DB.prepare(`UPDATE channel_alerts_handled SET handled_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now', '-31 days')
      WHERE session_id = ?`).bind(first.session_id).run();
    await mark(second, { message_id: 'alerts-bulk-0' });
    expect(await env.DB.prepare('SELECT COUNT(*) AS n FROM channel_alerts_handled WHERE session_id = ?')
      .bind(first.session_id).first<number>('n')).toBe(0);
  });

  it('reads alerts through the alert-only index', async () => {
    const plan = await env.DB.prepare(`EXPLAIN QUERY PLAN SELECT m.id FROM messages m WHERE m.session_id = ?
      AND m.created_at >= datetime('now', '-7 days') AND ${ALERT_SQL}`).bind(first.session_id).all<{ detail: string }>();
    expect(plan.results.map((row) => row.detail).join(' ')).toContain('idx_messages_channel_alerts');
  });
});
