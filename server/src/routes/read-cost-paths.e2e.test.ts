// Checks that the cheap read paths answer exactly what the full scans they replaced answered:
// trigger-kept message totals, and each agent's distinct project slugs from a loose index scan.
// Uses real D1 through the Worker with a seeded admin boss.
import { env, SELF } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { createAgentAuth, seedBossToken, seedDatabase } from '../test-helpers';

const admin = 'read-cost-admin';
const agent = 'read-cost-agent';
const boss = { Authorization: `Bearer ${admin}` };
const get = async <T>(path: string) => (await SELF.fetch(new URL(path, 'https://test.local'), { headers: boss })).json<T>();
const scanned = async (where: string) => (await env.DB.prepare(`SELECT COUNT(*) AS n FROM messages WHERE ${where}`)
  .first<number>('n')) ?? 0;

beforeAll(async () => {
  await seedDatabase();
  await seedBossToken('Read cost admin', 'admin', admin);
  await createAgentAuth(agent, 'read-cost-credential');
});

async function insert(id: string, direction: string) {
  await env.DB.prepare(`INSERT INTO messages (id, agent_id, direction, mode, channel, body, status)
    VALUES (?, ?, ?, 'async', 'api', 'body', 'sent')`).bind(id, agent, direction).run();
}

it('keeps page totals equal to a full count through insert, delete and a direction change', async () => {
  const totals = async () => [
    (await get<{ total: number }>(`/api/boss/messages?direction=all&agent=${agent}`)).total,
    (await get<{ total: number }>(`/api/boss/messages?agent=${agent}`)).total,
  ];
  const expected = async () => [await scanned(`agent_id = '${agent}'`),
    await scanned(`agent_id = '${agent}' AND direction = 'agent_to_boss'`)];
  await insert('rc-1', 'agent_to_boss');
  await insert('rc-2', 'agent_to_boss');
  await insert('rc-3', 'boss_to_agent');
  expect(await totals()).toEqual([3, 2]);
  await env.DB.prepare("DELETE FROM messages WHERE id = 'rc-1'").run();
  expect(await totals()).toEqual(await expected());
  await env.DB.prepare("UPDATE messages SET direction = 'agent_to_boss' WHERE id = 'rc-3'").run();
  expect(await totals()).toEqual([2, 2]);
  const all = await get<{ total: number }>('/api/boss/messages?direction=all');
  expect(all.total).toBe(await scanned('1 = 1'));
});

it('lists each agent\'s distinct project slugs in order', async () => {
  await env.DB.prepare(`INSERT INTO projects (id, slug, display_name) VALUES ('rc-pa', 'rc-alpha', 'A'),
    ('rc-pb', 'rc-beta', 'B')`).run();
  for (const [id, project] of [['rc-s1', 'rc-pb'], ['rc-s2', 'rc-pa'], ['rc-s3', 'rc-pb'], ['rc-s4', null]]) {
    await env.DB.prepare('INSERT INTO sessions (id, agent_id, label, project_id) VALUES (?, ?, ?, ?)')
      .bind(id, agent, 'rc/main', project).run();
  }
  const { agents } = await get<{ agents: { id: string; project_slugs: string[] }[] }>('/api/boss/agents');
  expect(agents.find(row => row.id === agent)?.project_slugs).toEqual(['rc-alpha', 'rc-beta']);
  expect(agents.every(row => Array.isArray(row.project_slugs))).toBe(true);
});
