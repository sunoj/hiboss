// Worker-pool integration test for catalog v3 publication through the panel route.
// The fleet-monitor reference publishes at version 3 and is refused at version 2.
// Dependencies: cloudflare:test, panel routes, auth helpers, D1 and the shared fixture.

import { env, SELF } from 'cloudflare:test';
import { beforeAll, describe, expect, it } from 'vitest';
import fleetMonitorJson from '../../../../panel-runtime/fixtures/examples/fleet-monitor.json?raw';
import { authHeaders, getTestAgentId, seedBossToken, seedDatabase } from '../../test-helpers';
import { testJson } from '../../test-request';

const BOSS_TOKEN = 'hb_panels_v3_boss_token_00000000000001';
const BOSS_ID = 'panels-v3-test-boss';

function body(catalogVersion: number): Record<string, unknown> {
  return { ...(JSON.parse(fleetMonitorJson) as Record<string, unknown>), targetBossId: BOSS_ID, sessionId: 'panels-v3-session', catalogVersion };
}

async function publish(key: string, catalogVersion: number): Promise<Response> {
  const headers = { ...authHeaders(), Authorization: 'Bearer hb_test_key_0000000000000000', 'Idempotency-Key': key };
  return SELF.fetch('https://test.local/api/panels', { method: 'POST', headers, body: JSON.stringify(body(catalogVersion)) });
}

beforeAll(async () => {
  await seedDatabase();
  await seedBossToken('Panels v3 Boss', 'admin', BOSS_TOKEN, BOSS_ID);
  await env.DB.prepare('INSERT OR IGNORE INTO boss_agent_access (boss_id, agent_id) VALUES (?, ?)').bind(BOSS_ID, getTestAgentId()).run();
  await env.DB.prepare('INSERT OR REPLACE INTO sessions (id, agent_id, label) VALUES (?, ?, ?)').bind('panels-v3-session', getTestAgentId(), 'panels v3 test').run();
});

describe('catalog v3 publication', () => {
  it('accepts the fleet monitor at version 3 and keeps its tile', async () => {
    const receipt = await testJson(201, publish('fleet-v3', 3)) as { panelId: string; catalogVersion: number };
    expect(receipt.catalogVersion).toBe(3);
    const row = await env.DB.prepare('SELECT spec_json FROM panel_definitions WHERE panel_id = ?').bind(receipt.panelId).first<{ spec_json: string }>();
    expect(JSON.parse(row?.spec_json ?? '{}').tile).toEqual(['states', 'running', 'minFree']);
  });

  it('refuses the same publication at version 2 with the first v3 element', async () => {
    expect(await testJson(422, publish('fleet-v2', 2))).toMatchObject({ error: { code: 'invalid_spec', path: '/spec/elements/states/type', message: '"Distribution" needs catalogVersion 3' } });
  });
});
