// Shared test helpers for hiboss server integration tests.
// Exports database seeding, auth helpers, and request builders.
// Depends on cloudflare:test env and the app's auth hashing.

import { applyD1Migrations, env, SELF } from 'cloudflare:test';
import { hashApiKey } from './middleware/auth';
import { approveJoin } from './devices/approve';
const TEST_API_KEY = 'hb_test_key_0000000000000000';

let seeded = false;

export async function seedPreAgentKeysDatabase(): Promise<void> {
  const legacy = env.TEST_MIGRATIONS.filter(({ name }) => name < '0045_');
  await applyD1Migrations(env.DB, legacy);
}

export async function seedDatabase(): Promise<void> {
  if (seeded) return;
  await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
  const keyHash = await hashApiKey(TEST_API_KEY);
  await env.DB.prepare('INSERT OR IGNORE INTO api_keys (id, name, key_hash) VALUES (?, ?, ?)')
    .bind('test-agent-id', 'test-agent', keyHash)
    .run();
  seeded = true;
}

export function authHeaders(): Record<string, string> {
  return {
    Authorization: `Bearer ${TEST_API_KEY}`,
    'Content-Type': 'application/json',
  };
}

export async function createAgentAuth(agentId: string, apiKey: string): Promise<Record<string, string>> {
  const keyHash = await hashApiKey(apiKey);
  await env.DB.prepare('INSERT OR IGNORE INTO api_keys (id, name, key_hash) VALUES (?, ?, ?)')
    .bind(agentId, agentId, keyHash)
    .run();
  return {
    Authorization: `Bearer ${apiKey}`,
    'Content-Type': 'application/json',
  };
}

export function getTestAgentId(): string {
  return 'test-agent-id';
}

export async function seedBossToken(name: string, role: string, token: string, id?: string): Promise<string> {
  const tokenHash = await hashApiKey(token);
  const boss = id
    ? await env.DB.prepare('INSERT OR IGNORE INTO bosses (id, name, role) VALUES (?, ?, ?) RETURNING id')
      .bind(id, name, role).first<{ id: string }>()
    : await env.DB.prepare('INSERT INTO bosses (name, role) VALUES (?, ?) RETURNING id')
      .bind(name, role).first<{ id: string }>();
  if (!boss) throw new Error('failed to seed boss');
  await env.DB.prepare('INSERT OR REPLACE INTO boss_tokens (boss_id, label, token_hash) VALUES (?, ?, ?)')
    .bind(boss.id, 'test', tokenHash).run();
  return boss.id;
}

/** Inserts a pending single-profile device join request for approval-path tests. */
export async function insertPendingJoin(id: string, name: string): Promise<void> {
  await env.DB.prepare(`INSERT INTO join_requests (id, poll_token_hash, status, device_label, profiles)
    VALUES (?, ?, 'pending', ?, ?)`)
    .bind(id, `hash-${id}`, `device-${id}`, JSON.stringify([{ profile: 'claude', name }])).run();
}

/** Mints a single-use device invite with the given agent key (the seeded test agent by default). */
export async function mintTestInvite(agentKey: string = TEST_API_KEY): Promise<string> {
  const response = await SELF.fetch('https://test.local/api/devices/invites', {
    method: 'POST', headers: { Authorization: `Bearer ${agentKey}` },
  });
  if (response.status !== 201) throw new Error(`invite mint failed: ${response.status}`);
  return (await response.json() as { invite: string }).invite;
}

/** Approves a pending join as the system and returns the first delivered profile credential. */
export async function approveAndCollect(join: Response): Promise<{ agent_id: string; key: string }> {
  const { request_id, poll_token, status } = await join.json() as { request_id: string; poll_token: string; status: string };
  if (status !== 'pending') throw new Error(`expected a pending join, got ${status}`);
  const approved = await approveJoin(env.DB, request_id, { type: 'system', id: 'test' });
  if (!approved.ok) throw new Error(approved.error);
  const poll = await SELF.fetch(`https://test.local/api/join/status?token=${poll_token}`);
  return (await poll.json() as { profiles: Array<{ agent_id: string; key: string }> }).profiles[0];
}
