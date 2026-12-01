// Shared fixtures for the template and record e2e tests: an integration channel created by an admin
// agent, bosses with each role, and request helpers through the Worker. Made-up bots only.
import { env, SELF } from 'cloudflare:test';
import { expect } from 'vitest';
import { authHeaders, getTestAgentId, seedBossToken, seedDatabase } from '../test-helpers';

export interface TestChannel { agent_id: string; session_id: string; webhook: { url: string } }
export const TOKENS = { admin: 'tpl-admin', manager: 'tpl-manager', viewer: 'tpl-viewer', outsider: 'tpl-outsider' };
export type Role = keyof typeof TOKENS;

export function call(path: string, init: { method?: string; body?: unknown; as?: Role } = {}): Promise<Response> {
  const headers = init.as ? { Authorization: `Bearer ${TOKENS[init.as]}`, 'Content-Type': 'application/json' }
    : authHeaders();
  return SELF.fetch(new URL(path, 'https://test.local'), {
    method: init.method ?? (init.body === undefined ? 'GET' : 'POST'), headers,
    body: init.body === undefined ? undefined : JSON.stringify(init.body),
  });
}

/** Seeds once per file: the admin agent and the four bosses (the outsider sees no integration). */
export async function seedTemplateFixtures(): Promise<void> {
  await seedDatabase();
  await env.DB.prepare('UPDATE api_keys SET is_admin = 1 WHERE id = ?').bind(getTestAgentId()).run();
  for (const role of ['admin', 'manager', 'viewer'] as const) await seedBossToken(`Tpl ${role}`, role, TOKENS[role], `tpl-${role}`);
  await seedBossToken('Tpl outsider', 'manager', TOKENS.outsider, 'tpl-outsider');
}

/** A new integration channel the manager and viewer can see. */
export async function createChannel(name: string): Promise<TestChannel> {
  const response = await call('/api/integrations', { body: { name } });
  expect(response.status).toBe(201);
  const channel = await response.json<TestChannel>();
  await env.DB.batch(['tpl-manager', 'tpl-viewer'].map((boss) => env.DB.prepare(
    'INSERT INTO boss_agent_access (boss_id, agent_id) VALUES (?, ?)').bind(boss, channel.agent_id)));
  return channel;
}

export async function post(channel: TestChannel, body: unknown): Promise<void> {
  expect((await call(channel.webhook.url, { body })).status).toBe(204);
}

export const deploySpec = {
  version: 1, name: 'Deploys', match: { titlePrefix: 'Deploy finished', fields: ['Service', 'Build'] },
  identity: ['service', 'build'], series: 'service', value: { field: 'duration', unit: 's', decimals: 1 },
  columns: ['service', 'build', 'duration'],
};

export function deploy(service: string, build: string, duration: string, extra: object = {}) {
  return { title: 'Deploy finished', color: 0x2ecc71, fields: [{ name: 'Service', value: service },
    { name: 'Build', value: build }, { name: 'Duration', value: duration }], ...extra };
}

export async function createTemplate(channel: TestChannel, spec: object = deploySpec, as: Role = 'manager') {
  const response = await call(`/api/sessions/${channel.session_id}/templates`, { body: { spec }, as });
  expect(response.status).toBe(201);
  return response.json<{ id: string; status: string; source: string; seen: number; spec: { match: { fields: string[] } } }>();
}

/** The row's current updated_at, which a PUT that activates must echo as if_updated_at. */
export async function updatedAt(channel: TestChannel, id: string): Promise<string | null> {
  return env.DB.prepare('SELECT updated_at FROM channel_templates WHERE id = ? AND session_id = ?')
    .bind(id, channel.session_id).first<string>('updated_at');
}

export async function setStatus(channel: TestChannel, id: string, status: string, as: Role = 'manager') {
  return putTemplate(channel, id, { status }, as);
}

/** A PUT as the apps send it: the body plus the if_updated_at of the row the boss saw. */
export async function putTemplate(channel: TestChannel, id: string, body: object, as: Role = 'manager') {
  return call(`/api/sessions/${channel.session_id}/templates/${id}`, { method: 'PUT',
    body: { if_updated_at: await updatedAt(channel, id), ...body }, as });
}

export interface ChartJson {
  template_id: string; name: string; unit: string; decimals: number; has_value: boolean;
  buckets: { hour: string; events: number; valued: number; value_units: number }[];
  series: { series: string; events: number; valued: number; value_units: number }[];
  last_record_at: string | null;
}

export async function charts(channel: TestChannel, as: Role = 'viewer'): Promise<ChartJson[]> {
  const response = await call(`/api/sessions/${channel.session_id}/records`, { as });
  expect(response.status).toBe(200);
  return (await response.json<{ charts: ChartJson[] }>()).charts;
}

export async function stampOf(id: string): Promise<Record<string, unknown> | null> {
  const metadata = await env.DB.prepare('SELECT metadata FROM messages WHERE id = ?').bind(id).first<string>('metadata');
  return (JSON.parse(metadata!) as { channel?: Record<string, unknown> }).channel ?? null;
}

export async function messageIds(channel: TestChannel): Promise<string[]> {
  const { results } = await env.DB.prepare('SELECT id FROM messages WHERE session_id = ? ORDER BY rowid')
    .bind(channel.session_id).all<{ id: string }>();
  return results.map((row) => row.id);
}
