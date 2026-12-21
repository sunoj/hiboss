// Worker-pool integration test for catalog v4 publication through the panel route.
// The agent-task reference publishes at version 4 and is refused at version 3.
// Dependencies: cloudflare:test, panel routes, auth helpers, D1 and the shared fixture.

import { env, SELF } from 'cloudflare:test';
import { beforeAll, describe, expect, it } from 'vitest';
import agentTaskJson from '../../../../panel-runtime/fixtures/examples/agent-task.json?raw';
import { authHeaders, getTestAgentId, seedBossToken, seedDatabase } from '../../test-helpers';
import { testJson } from '../../test-request';

const BOSS_TOKEN = 'hb_panels_v4_boss_token_00000000000001';
const BOSS_ID = 'panels-v4-test-boss';

function body(catalogVersion: number): Record<string, unknown> {
  return { ...(JSON.parse(agentTaskJson) as Record<string, unknown>), taskKey: 'agent-task-v4', targetBossId: BOSS_ID, sessionId: 'panels-v4-session', catalogVersion };
}

async function publish(key: string, catalogVersion: number): Promise<Response> {
  const headers = { ...authHeaders(), Authorization: 'Bearer hb_test_key_0000000000000000', 'Idempotency-Key': key };
  return SELF.fetch('https://test.local/api/panels', { method: 'POST', headers, body: JSON.stringify(body(catalogVersion)) });
}

beforeAll(async () => {
  await seedDatabase();
  await seedBossToken('Panels v4 Boss', 'admin', BOSS_TOKEN, BOSS_ID);
  await env.DB.prepare('INSERT OR IGNORE INTO boss_agent_access (boss_id, agent_id) VALUES (?, ?)').bind(BOSS_ID, getTestAgentId()).run();
  await env.DB.prepare('INSERT OR REPLACE INTO sessions (id, agent_id, label) VALUES (?, ?, ?)').bind('panels-v4-session', getTestAgentId(), 'panels v4 test').run();
});

describe('catalog v4 publication', () => {
  it('accepts the agent task at version 4 and keeps its Steps tile', async () => {
    const receipt = await testJson(201, publish('task-v4', 4)) as { panelId: string; catalogVersion: number };
    expect(receipt.catalogVersion).toBe(4);
    const row = await env.DB.prepare('SELECT spec_json FROM panel_definitions WHERE panel_id = ?').bind(receipt.panelId).first<{ spec_json: string }>();
    expect(JSON.parse(row?.spec_json ?? '{}').tile).toEqual(['steps']);
  });

  it('refuses the same publication at version 3 with the first v4 element', async () => {
    expect(await testJson(422, publish('task-v3', 3))).toMatchObject({ error: { code: 'invalid_spec', path: '/spec/elements/steps/type', message: '"Steps" needs catalogVersion 4' } });
  });
});
