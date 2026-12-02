// Tests for /api/sessions endpoints: register, list, heartbeat, delete.
// Covers session CRUD and status management.
// Depends on cloudflare:test, test-helpers, and the Hono app.

import { testRequest, returnsStatus, testJson } from '../test-request';
import { env } from 'cloudflare:test';
import { describe, it, expect, beforeAll } from 'vitest';
import { authHeaders, createAgentAuth, getTestAgentId, seedBossToken, seedDatabase } from '../test-helpers';

const url = 'http://localhost/api/sessions';
const adminToken = 'hb_boss_sessions_token_0001';
let otherAgent: Record<string, string>;

beforeAll(async () => {
  await seedDatabase();
  otherAgent = await createAgentAuth('test-agent-id-2', 'hb_test_key_1111111111111111');
  await seedBossToken('Sessions Boss', 'admin', adminToken);
  for (const [id, agent] of [
    ['owned', getTestAgentId()], ['other', 'test-agent-id-2'], ['deletable', getTestAgentId()],
  ]) {
    await env.DB.prepare('INSERT INTO sessions (id, agent_id) VALUES (?, ?)').bind(id, agent).run();
  }
});

function register(fields: Record<string, string>) {
  return testJson(201, testRequest('POST', url, authHeaders(), fields));
}

async function list(headers: Record<string, string>, query = '') {
  const response = await testJson(200, testRequest('GET', url + query, headers));
  return (response as { sessions: { id: string; agent_id: string }[] }).sessions;
}

describe('POST /api/sessions', () => {
  it('registers a session with a legacy text project', async () => {
    expect(await register({ id: 'sess-test-1', project: 'test-project' }))
      .toMatchObject({ id: 'sess-test-1', status: 'working' });
  });

  it('registers with branch, cwd, label, and status', async () => {
    const fields = {
      id: 'sess-test-2', branch: 'feat/test', cwd: '/home/user/project', label: 'test-session',
      status: 'idle', status_text: 'Waiting for input',
    };
    expect(await register(fields)).toMatchObject(fields);
  });

  it('defaults invalid status to working', async () => {
    expect(await register({ id: 'sess-test-3', project: 'test-project', status: 'invalid' }))
      .toMatchObject({ status: 'working' });
  });

  it('rejects missing id', returnsStatus(400, () => testRequest('POST', url, authHeaders(), {})));

  it('upserts on conflict (re-register same ID)', async () => {
    await register({ id: 'upsert', status: 'idle' });
    expect(await register({ id: 'upsert', status: 'blocked', status_text: 'Need help' }))
      .toMatchObject({ id: 'upsert', status: 'blocked', status_text: 'Need help' });
  });

  it('auto-generates label from cwd and branch', async () => {
    expect(await register({ id: 'sess-test-4', cwd: '/project', branch: 'main' }))
      .toMatchObject({ label: '/project/main' });
  });

  it('rejects cross-agent overwrites', async () => {
    const res = await testRequest('POST', url, otherAgent, { id: 'owned', status: 'idle' });
    expect(res.status).toBe(409);
    expect(await res.text()).toBe('session belongs to another agent');
  });
});

describe('GET /api/sessions', () => {
  it('lists own sessions', async () => {
    const sessions = await list(authHeaders());
    expect(sessions).toEqual(expect.arrayContaining([expect.objectContaining({ id: 'owned' })]));
  });

  it('ignores ?all=true for agent callers', async () => {
    const sessions = await list(authHeaders(), '?all=true');
    expect(sessions.map(session => session.id)).toContain('owned');
    expect(sessions.every(session => session.agent_id === getTestAgentId())).toBe(true);
  });

  it.each(['?all=true', '', '?all=false'])('allows admins to list all recent sessions with %s', async (query) => {
    const sessions = await list({ Authorization: `Bearer ${adminToken}` }, query);
    const agentIds = sessions.map(session => session.agent_id);
    expect(agentIds).toContain(getTestAgentId());
    expect(agentIds).toContain('test-agent-id-2');
  });
});

describe('GET /api/sessions boss access', () => {
  it.each(['?all=true', '', '?all=false'])('limits viewers to granted agents with %s', async (query) => {
    const token = `hb_boss_viewer_sessions_${query}`;
    const bossId = await seedBossToken('Session Viewer', 'viewer', token);
    await env.DB.prepare('INSERT INTO boss_agent_access (boss_id, agent_id) VALUES (?, ?)')
      .bind(bossId, getTestAgentId()).run();
    await env.DB.prepare("INSERT INTO sessions (id, agent_id, last_seen_at) VALUES (?, ?, datetime('now', '-16 minutes'))")
      .bind(`stale-viewer-${query}`, getTestAgentId()).run();
    const sessions = await list({ Authorization: `Bearer ${token}` }, query);
    expect(sessions.map(session => session.id)).toContain('owned');
    expect(sessions.every(session => session.agent_id === getTestAgentId())).toBe(true);
    expect(sessions.some(session => session.id.startsWith('stale-viewer-'))).toBe(false);
  });

  it.each(['?all=true', '', '?all=false'])('returns no sessions for managers without grants with %s', async (query) => {
    const token = `hb_boss_manager_sessions_${query}`;
    await seedBossToken('Session Manager', 'manager', token);
    const res = await testRequest('GET', url + query,
      { Authorization: `Bearer ${token}` });
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ sessions: [] });
  });
});

describe('PATCH /api/sessions/:id', () => {
  it('heartbeats a session', returnsStatus(200, () =>
    testRequest('PATCH', `${url}/owned`,
      { Authorization: authHeaders().Authorization })));

  it('updates status via heartbeat', returnsStatus(200, () =>
    testRequest('PATCH', `${url}/owned`, authHeaders(),
      { status: 'waiting', status_text: 'Waiting for deploy' })));

  it('returns 404 for unknown session', returnsStatus(404, () =>
    testRequest('PATCH', `${url}/nonexistent`,
      { Authorization: authHeaders().Authorization })));
});

describe('DELETE /api/sessions/:id', () => {
  it('deletes a session', returnsStatus(200, () =>
    testRequest('DELETE', `${url}/deletable`, authHeaders())));
});
