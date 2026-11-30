// Exercises one-shot approval, webhook delivery, retries, and chart reads through the Worker.
// Uses real D1 and the same authenticated endpoints as the agent CLI and boss apps.
import { env, SELF } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { authHeaders, createAgentAuth, seedBossToken, seedDatabase } from '../test-helpers';

const admin = 'chart-test-admin';
const viewer = 'chart-test-viewer';
function call(path: string, body?: unknown, headers = authHeaders()) {
  return SELF.fetch(new URL(path, 'https://test.local'), {
    method: body === undefined ? 'GET' : 'POST', headers: { ...headers, 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}
const boss = (token: string) => ({ Authorization: 'Bearer ' + token });
async function request(name: string) {
  const res = await call('/api/channel-requests', { name, priority_cap: 'low' });
  expect(res.status).toBe(201);
  return (await res.json<{ id: string }>()).id;
}
const reply = (id: string, body: string, token = admin) =>
  call('/api/boss/messages/' + id + '/reply', { body }, boss(token));
const claim = (id: string) => call('/api/channel-requests/' + id + '/claim', {});
beforeAll(async () => {
  await seedDatabase();
  await seedBossToken('Chart admin', 'admin', admin);
  await seedBossToken('Chart viewer', 'viewer', viewer);
});

it('creates exactly one approved channel and counts unique priced and unpriced fills', async () => {
  const id = await request('PCSX sample');
  expect((await claim(id)).status).toBe(409);
  expect((await reply(id, 'Approve', viewer)).status).toBe(403);
  const outsider = await createAgentAuth('other-chart-agent', 'other-chart-credential');
  expect((await call('/api/channel-requests/' + id + '/claim', {}, outsider)).status).toBe(404);
  const edit = await SELF.fetch('https://test.local/api/messages/' + id, { method: 'PATCH',
    headers: authHeaders(), body: JSON.stringify({ body: 'Changed purpose' }) });
  expect(edit.status).toBe(409);
  expect((await reply(id, 'Approve')).status).toBe(201);
  const responses = await Promise.all([claim(id), claim(id)]);
  expect(responses.map(r => r.status).sort()).toEqual([201, 409]);
  const created = await responses.find(r => r.ok)!.json<{ session_id: string; webhook: { url: string } }>();
  const fill = (hash: string, profit: string, provider: string) => ({
    title: 'Order Filled — BSC | USDT/ANTB | Profit ' + profit,
    fields: [{ name: 'net', value: profit }, { name: 'provider', value: provider },
      { name: 'order', value: '0x' + '0'.repeat(64) }, { name: 'tx', value: '0x' + hash.repeat(64) }],
  });
  const embeds = [fill('1', '$0.0619', 'SmartRouter'), fill('2', '$0.1119', 'KyberSwap'),
    fill('3', '-$0.0100', 'SmartRouter'), fill('4', 'n/a', 'KyberSwap')];
  for (const items of [embeds, embeds, [{ title: 'Fill reverted' }]]) {
    expect((await call(created.webhook.url, { embeds: items })).status).toBe(204);
  }
  const path = '/api/sessions/' + created.session_id + '/fill-chart';
  expect((await call(path, undefined, boss(viewer))).status).toBe(404);
  const chart = await (await call(path, undefined, boss(admin))).json<{ buckets: unknown[]; providers: unknown[] }>();
  expect(chart.buckets).toHaveLength(24);
  expect(chart.providers).toEqual([
    { provider: 'KyberSwap', fills: 2, priced: 1, net_units: 1119 },
    { provider: 'SmartRouter', fills: 2, priced: 2, net_units: 519 },
  ]);
  expect(await env.DB.prepare('SELECT COUNT(*) AS n FROM messages WHERE session_id = ?')
    .bind(created.session_id).first('n')).toBe(3);
});

it('refuses denied, expired and fabricated approvals', async () => {
  const id = await request('Declined channel');
  expect((await reply(id, 'Decline')).status).toBe(201);
  expect((await claim(id)).status).toBe(409);
  const expired = await request('Expired channel');
  await env.DB.prepare('UPDATE channel_requests SET expires = 0 WHERE id = ?').bind(expired).run();
  expect((await claim(expired)).status).toBe(410);
  expect((await claim('fake')).status).toBe(404);
});
