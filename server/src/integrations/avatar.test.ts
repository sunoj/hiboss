// Integration avatars: an admin's fixed attachment, and one stored copy of a sender's avatar_url.
// Covers the admin route and serving through the Worker, and the cache with a stubbed outbound fetch.
// Dependencies: cloudflare:test, vitest, the seed helpers and the integrations avatar module.
import { env, SELF } from 'cloudflare:test';
import { afterEach, beforeAll, expect, it, vi } from 'vitest';
import { authHeaders, getTestAgentId, seedDatabase } from '../test-helpers';
import { cacheSenderAvatar } from './avatar';

const ORIGIN = 'https://test.local';
const HOOK = `${ORIGIN}/api/webhooks/1/x`;
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0]);
const png = () => new Response(PNG, { headers: { 'content-type': 'image/png' } });

async function integration(name: string): Promise<string> {
  const response = await SELF.fetch(`${ORIGIN}/api/integrations`, { method: 'POST',
    headers: { ...authHeaders(), 'Content-Type': 'application/json' }, body: JSON.stringify({ name }) });
  return (await response.json<{ agent_id: string }>()).agent_id;
}

const avatar = (agentId: string) => env.DB.prepare('SELECT avatar_url, avatar_source FROM api_keys WHERE id = ?')
  .bind(agentId).first<{ avatar_url: string | null; avatar_source: string | null }>();
const put = (agentId: string, value: unknown) => SELF.fetch(`${ORIGIN}/api/integrations/${agentId}/avatar`, {
  method: 'PUT', headers: { ...authHeaders(), 'Content-Type': 'application/json' }, body: JSON.stringify({ avatar_url: value }) });
const allowAnotherChange = (agentId: string) =>
  env.DB.prepare("UPDATE api_keys SET avatar_updated_at = datetime('now', '-2 hours') WHERE id = ?").bind(agentId).run();

beforeAll(async () => {
  await seedDatabase();
  await env.DB.prepare('UPDATE api_keys SET is_admin = 1 WHERE id = ?').bind(getTestAgentId()).run();
  await env.ATTACHMENTS.put('fixed-avatar.png', PNG, { httpMetadata: { contentType: 'image/png' } });
  await env.ATTACHMENTS.put('notes.pdf', 'x', { httpMetadata: { contentType: 'application/pdf' } });
});
afterEach(() => vi.unstubAllGlobals());

it('fixes an avatar only to an image stored here, audits it, and clears it', async () => {
  const agentId = await integration('Avatar fixed');
  const stored = `${ORIGIN}/api/attachments/fixed-avatar.png`;
  expect((await put(agentId, stored)).status).toBe(200);
  expect(await avatar(agentId)).toEqual({ avatar_url: stored, avatar_source: 'manual' });
  for (const bad of ['https://cdn.example.com/a.png', `${ORIGIN}/api/attachments/missing.png`,
    `${ORIGIN}/api/attachments/notes.pdf`, `${ORIGIN}/api/attachments/../agents/x`]) {
    expect((await put(agentId, bad)).status).toBe(400);
  }
  expect((await put(getTestAgentId(), stored)).status).toBe(404);
  expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM audit_log WHERE action = 'integration.avatar' AND resource_id = ?")
    .bind(agentId).first('n')).toBeGreaterThan(0);
  expect((await put(agentId, null)).status).toBe(200);
  expect(await avatar(agentId)).toEqual({ avatar_url: null, avatar_source: null });
});

it('serves one stored copy of a sender avatar, replaces it at most hourly, and keeps a manual one', async () => {
  const agentId = await integration('Avatar sender');
  const fetcher = vi.fn(async () => png());
  vi.stubGlobal('fetch', fetcher);
  await cacheSenderAvatar(env, agentId, 'https://cdn.discordapp.com/embed/avatars/2.png', HOOK);
  const first = (await avatar(agentId))!;
  expect(first.avatar_url).toMatch(new RegExp(`^${ORIGIN}/api/attachments/avatar-${agentId}-[0-9a-f]{16}\\.png$`));
  const served = await SELF.fetch(first.avatar_url!);
  expect(served.status).toBe(200);
  expect(new Uint8Array(await served.arrayBuffer())).toEqual(PNG);

  await cacheSenderAvatar(env, agentId, 'https://cdn.example.com/second.png', HOOK);
  expect(fetcher).toHaveBeenCalledTimes(1);
  await allowAnotherChange(agentId);
  await cacheSenderAvatar(env, agentId, 'https://cdn.example.com/second.png', HOOK);
  const second = (await avatar(agentId))!;
  expect(second.avatar_source).toBe('https://cdn.example.com/second.png');
  const firstKey = first.avatar_url!.slice(`${ORIGIN}/api/attachments/`.length);
  expect(await env.ATTACHMENTS.head(firstKey)).toBeNull();

  expect((await put(agentId, `${ORIGIN}/api/attachments/fixed-avatar.png`)).status).toBe(200);
  await allowAnotherChange(agentId);
  await cacheSenderAvatar(env, agentId, 'https://cdn.example.com/third.png', HOOK);
  expect((await avatar(agentId))?.avatar_source).toBe('manual');
});

it('refuses redirects, non-images, forged signatures, oversize streams, http and this host', async () => {
  const agentId = await integration('Avatar refused');
  const oversize = new ReadableStream<Uint8Array>({ start(controller) {
    controller.enqueue(PNG);
    for (let index = 0; index < 20; index += 1) controller.enqueue(new Uint8Array(64 * 1024));
    controller.close();
  } });
  const responses = [new Response(null, { status: 302, headers: { location: 'http://10.0.0.1/a.png' } }),
    new Response('<html>', { headers: { 'content-type': 'text/html' } }),
    new Response('<html>', { headers: { 'content-type': 'image/png' } }),
    new Response(oversize, { headers: { 'content-type': 'image/png' } })];
  vi.stubGlobal('fetch', vi.fn(async () => responses.shift() ?? new Response(null, { status: 404 })));
  for (const url of ['https://cdn.example.com/moved', 'https://cdn.example.com/page', 'https://cdn.example.com/fake.png',
    'https://cdn.example.com/huge.png', 'http://cdn.example.com/a.png', `${ORIGIN}/api/attachments/x.png`]) {
    await cacheSenderAvatar(env, agentId, url, HOOK);
  }
  expect(await avatar(agentId)).toEqual({ avatar_url: null, avatar_source: null });
});
