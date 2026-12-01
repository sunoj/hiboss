// Exercises one-shot channel approval, the claimed webhook's delivery, and refusals through the Worker.
// Uses real D1 and the same authenticated endpoints as the agent CLI and boss apps.
import { env, SELF } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { authHeaders, createAgentAuth, seedBossToken, seedDatabase } from '../test-helpers';

const admin = 'request-test-admin';
const viewer = 'request-test-viewer';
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
  await seedBossToken('Request admin', 'admin', admin);
  await seedBossToken('Request viewer', 'viewer', viewer);
});

it('creates exactly one approved channel whose webhook delivers', async () => {
  const id = await request('Billing sample');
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
  const embeds = [{ title: 'Invoice paid', fields: [{ name: 'invoice', value: 'INV-0001' }] }];
  for (const items of [embeds, embeds, [{ title: 'Invoice refunded' }]]) {
    expect((await call(created.webhook.url, { embeds: items })).status).toBe(204);
  }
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

it('refuses a taken name and labels the request with the agent, not the system', async () => {
  const taken = await call('/api/channel-requests', { name: 'Billing sample', priority_cap: 'low' });
  expect(taken.status).toBe(409);
  const id = await request('Provenance channel');
  const meta = JSON.parse((await env.DB.prepare('SELECT metadata FROM messages WHERE id = ?').bind(id)
    .first<string>('metadata'))!) as { source: string; provenance: { actor: { kind: string; id: string } } };
  expect(meta.source).toBe('api');
  expect(meta.provenance.actor).toEqual({ kind: 'agent', id: 'test-agent-id' });
});

it('refuses a signing agent, whose bearer key alone must not ask for a webhook', async () => {
  const headers = await createAgentAuth('signing-chart-agent', 'signing-chart-credential');
  await env.DB.prepare(`INSERT INTO agent_keys (id, agent_id, key_hash, label)
    VALUES ('signing-chart-key', 'signing-chart-agent', 'signing-chart-hash', 'test')`).run();
  await env.DB.prepare(`INSERT INTO agent_signing_keys (key_id, agent_id, agent_key_id, algorithm, public_key, enrolled_via)
    VALUES ('kid', 'signing-chart-agent', 'signing-chart-key', 'ES256', 'pk', 'first_use')`).run();
  const res = await call('/api/channel-requests', { name: 'Signed channel', priority_cap: 'low' }, headers);
  expect(res.status).toBe(409);
});

it('restarts the claim window at approval and never approves an expired request', async () => {
  const late = await request('Late approval');
  await env.DB.prepare('UPDATE channel_requests SET expires = unixepoch() + 5 WHERE id = ?').bind(late).run();
  expect((await reply(late, 'Approve')).status).toBe(201);
  const window = await env.DB.prepare('SELECT expires - unixepoch() AS left FROM channel_requests WHERE id = ?')
    .bind(late).first<number>('left');
  expect(window).toBeGreaterThan(3500);
  expect((await claim(late)).status).toBe(201);

  const stale = await request('Stale approval');
  await env.DB.prepare('UPDATE channel_requests SET expires = unixepoch() - 1 WHERE id = ?').bind(stale).run();
  expect((await reply(stale, 'Approve')).status).not.toBe(201);
  expect(await env.DB.prepare('SELECT decision FROM channel_requests WHERE id = ?').bind(stale)
    .first('decision')).toBeNull();
  expect(await env.DB.prepare(`SELECT COUNT(*) AS n FROM messages WHERE reply_to = ? AND direction = 'boss_to_agent'`)
    .bind(stale).first('n')).toBe(0);
});
