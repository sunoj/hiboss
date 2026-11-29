// `GET /api/messages/:id?push=1` returns the owner's per-device push outcomes for that message.
// Covers the opt-in field, ownership and the default response shape; outcomes are seeded in D1.
// Depends on the Worker API and seeded agent credentials.
import { env } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { testRequest } from '../test-request';
import { authHeaders, createAgentAuth, seedDatabase } from '../test-helpers';

const api = 'https://test.local/api';

beforeAll(async () => { await seedDatabase(); });

async function sendMessage(headers = authHeaders()): Promise<string> {
  const response = await testRequest('POST', `${api}/messages`, headers, { body: 'Push outcome probe' });
  expect(response.status).toBeLessThan(300);
  return (await response.json<{ id: string }>()).id;
}

it('adds push outcomes only when asked', async () => {
  const id = await sendMessage();
  await env.DB.prepare(`INSERT INTO push_outcomes (message_id, boss_id, device, environment, transport, ok, reason, pruned, created_at)
    VALUES (?, 'boss', '110249d7', 'production', 'direct', 1, NULL, 0, '2026-11-29 12:44:05'),
           (?, 'boss', '4452d612', 'sandbox', 'direct', 0, 'TopicDisallowed', 0, '2026-11-29 12:44:06')`)
    .bind(id, id).run();
  const plain = await (await testRequest('GET', `${api}/messages/${id}`, authHeaders())).json<Record<string, unknown>>();
  expect(plain).not.toHaveProperty('push');
  const body = await (await testRequest('GET', `${api}/messages/${id}?push=1`, authHeaders())).json<{ push: unknown[] }>();
  expect(body.push).toEqual([
    { device: '110249d7', environment: 'production', transport: 'direct', ok: true, reason: null, pruned: false,
      at: '2026-11-29 12:44:05' },
    expect.objectContaining({ device: '4452d612', environment: 'sandbox', ok: false, reason: 'TopicDisallowed' }),
  ]);
});

it('hides another agent\'s message and its outcomes', async () => {
  const other = await createAgentAuth('push-outcome-other-agent', 'push-outcome-other-key');
  const id = await sendMessage(other);
  await env.DB.prepare(`INSERT INTO push_outcomes (message_id, boss_id, device, environment, transport, ok, reason, pruned)
    VALUES (?, 'boss', '110249d7', 'production', 'direct', 1, NULL, 0)`).bind(id).run();
  expect((await testRequest('GET', `${api}/messages/${id}?push=1`, other)).status).toBe(200);
  const response = await testRequest('GET', `${api}/messages/${id}?push=1`, authHeaders());
  expect(response.status).toBe(404);
});
