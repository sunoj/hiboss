// Integration avatars: an admin's fixed attachment, and one stored copy of a sender's avatar_url.
// Covers the admin route through the Worker and the cache with a stubbed outbound fetch.
// Dependencies: cloudflare:test, vitest, the seed helpers and the integrations avatar module.
import { env, SELF } from 'cloudflare:test';
import { afterEach, beforeAll, expect, it, vi } from 'vitest';
import { authHeaders, getTestAgentId, seedDatabase } from '../test-helpers';
import { cacheSenderAvatar } from './avatar';

const ORIGIN = 'https://test.local';
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0]);

async function integration(name: string): Promise<string> {
  const response = await SELF.fetch(`${ORIGIN}/api/integrations`, { method: 'POST',
    headers: { ...authHeaders(), 'Content-Type': 'application/json' }, body: JSON.stringify({ name }) });
  return (await response.json<{ agent_id: string }>()).agent_id;
}

const avatar = (agentId: string) => env.DB.prepare('SELECT avatar_url, avatar_source FROM api_keys WHERE id = ?')
  .bind(agentId).first<{ avatar_url: string | null; avatar_source: string | null }>();

function put(agentId: string, value: unknown): Promise<Response> {
  return SELF.fetch(`${ORIGIN}/api/integrations/${agentId}/avatar`, { method: 'PUT',
    headers: { ...authHeaders(), 'Content-Type': 'application/json' }, body: JSON.stringify({ avatar_url: value }) });
}

beforeAll(async () => {
  await seedDatabase();
  await env.DB.prepare('UPDATE api_keys SET is_admin = 1 WHERE id = ?').bind(getTestAgentId()).run();
});
afterEach(() => vi.unstubAllGlobals());

it('sets a fixed avatar only from this server\'s attachments, and clears it', async () => {
  const agentId = await integration('Avatar fixed');
  const stored = `${ORIGIN}/api/attachments/avatars/fixed.png`;
  expect((await put(agentId, stored)).status).toBe(200);
  expect(await avatar(agentId)).toEqual({ avatar_url: stored, avatar_source: 'manual' });
  expect((await put(agentId, 'https://cdn.example.com/a.png')).status).toBe(400);
  expect((await put(getTestAgentId(), stored)).status).toBe(404);
  expect((await put(agentId, null)).status).toBe(200);
  expect(await avatar(agentId)).toEqual({ avatar_url: null, avatar_source: null });
});

it('stores one copy of a sender avatar and never replaces a manual one', async () => {
  const agentId = await integration('Avatar sender');
  const fetcher = vi.fn(async () => new Response(PNG, { headers: { 'content-type': 'image/png' } }));
  vi.stubGlobal('fetch', fetcher);
  const source = 'https://cdn.discordapp.com/embed/avatars/2.png';
  await cacheSenderAvatar(env, agentId, source, `${ORIGIN}/api/webhooks/1/x`);
  const first = await avatar(agentId);
  expect(first?.avatar_source).toBe(source);
  expect(first?.avatar_url).toMatch(new RegExp(`^${ORIGIN}/api/attachments/avatars/${agentId}-[0-9a-f]{16}\\.png$`));
  const key = first!.avatar_url!.slice(`${ORIGIN}/api/attachments/`.length);
  expect(new Uint8Array(await (await env.ATTACHMENTS.get(key))!.arrayBuffer())).toEqual(PNG);
  await cacheSenderAvatar(env, agentId, source, `${ORIGIN}/api/webhooks/1/x`);
  expect(fetcher).toHaveBeenCalledTimes(1);

  expect((await put(agentId, `${ORIGIN}/api/attachments/avatars/fixed.png`)).status).toBe(200);
  await cacheSenderAvatar(env, agentId, 'https://cdn.example.com/other.png', `${ORIGIN}/api/webhooks/1/x`);
  expect((await avatar(agentId))?.avatar_source).toBe('manual');
  expect(fetcher).toHaveBeenCalledTimes(1);
});

it('refuses non-images, oversize bodies, plain http and this server as a source', async () => {
  const agentId = await integration('Avatar refused');
  const responses = [new Response('<html>', { headers: { 'content-type': 'text/html' } }),
    new Response(new Uint8Array(1024 * 1024 + 1), { headers: { 'content-type': 'image/png' } })];
  vi.stubGlobal('fetch', vi.fn(async () => responses.shift() ?? new Response(null, { status: 404 })));
  for (const url of ['https://cdn.example.com/page', 'https://cdn.example.com/huge.png',
    'http://cdn.example.com/a.png', `${ORIGIN}/api/attachments/x.png`]) {
    await cacheSenderAvatar(env, agentId, url, `${ORIGIN}/api/webhooks/1/x`);
  }
  expect(await avatar(agentId)).toEqual({ avatar_url: null, avatar_source: null });
});
