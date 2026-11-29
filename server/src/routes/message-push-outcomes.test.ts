// `GET /api/messages/:id?push=1` returns the owner's per-device push outcomes for that message.
// Covers the opt-in field, ownership and the default response shape; outcomes are seeded in D1.
// Depends on the Worker API and seeded agent credentials.
import { env } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { testRequest } from '../test-request';
import { authHeaders, seedDatabase } from '../test-helpers';

const api = 'https://test.local/api';

beforeAll(async () => { await seedDatabase(); });

async function sendMessage(): Promise<string> {
  const response = await testRequest('POST', `${api}/messages`, authHeaders(), { body: 'Push outcome probe' });
  expect(response.status).toBeLessThan(300);
  return (await response.json<{ id: string }>()).id;
}

it('adds push outcomes only when asked', async () => {
  const id = await sendMessage();
  await env.DB.prepare(`INSERT INTO push_outcomes (message_id, boss_id, environment, transport, ok, reason, pruned)
    VALUES (?, 'boss', 'production', 'direct', 1, NULL, 0), (?, 'boss', 'sandbox', 'direct', 0, 'TopicDisallowed', 1)`)
    .bind(id, id).run();
  const plain = await (await testRequest('GET', `${api}/messages/${id}`, authHeaders())).json<Record<string, unknown>>();
  expect(plain).not.toHaveProperty('push');
  const body = await (await testRequest('GET', `${api}/messages/${id}?push=1`, authHeaders())).json<{ push: unknown[] }>();
  expect(body.push).toEqual([
    expect.objectContaining({ environment: 'production', transport: 'direct', ok: true, reason: null, pruned: false }),
    expect.objectContaining({ environment: 'sandbox', ok: false, reason: 'TopicDisallowed', pruned: true }),
  ]);
});

it('hides another agent\'s message and its outcomes', async () => {
  const response = await testRequest('GET', `${api}/messages/not-this-agents?push=1`, authHeaders());
  expect(response.status).toBe(404);
});
