// Boss reply, forwarding, and session-command HTTP regression tests.
// Uses the authenticated Worker API, seeded D1 messages, and mocked provider fetch.
import { testRequest, returnsStatus, testJson } from '../test-request';
import { env, SELF } from 'cloudflare:test';
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { seedDatabase, getTestAgentId, authHeaders, seedBossToken } from '../test-helpers';
const BOSS_TOKEN = `hb_boss_${"cd".repeat(16)}`;
beforeAll(async () => {
  await seedDatabase();
  await seedBossToken('API Boss', 'admin', BOSS_TOKEN);
  for (const [id, body, priority] of [['boss-api-msg-1', 'Hello from agent', 'normal'], ['boss-api-msg-2', 'Deploy completed successfully', 'high']]) {
    await env.DB.prepare("INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority) VALUES (?, ?, 'agent_to_boss', 'async', 'api', ?, 'sent', ?)")
      .bind(id, getTestAgentId(), body, priority).run();
  }
});
afterEach(() => { vi.restoreAllMocks(); vi.unstubAllGlobals(); });
function bossHeaders(): Record<string, string> {
  return { Authorization: `Bearer ${BOSS_TOKEN}`, 'Content-Type': 'application/json' };
}

describe('POST /api/boss/messages/:id/reply', () => {
  it('boss replies to agent message', async () => {
    const data = await testJson(201,
      testRequest('POST', 'http://localhost/api/boss/messages/boss-api-msg-1/reply',
        bossHeaders(), { body: 'Good work!' })) as { direction: string; reply_to: string; body: string };
    expect(data.direction).toBe('boss_to_agent');
    expect(data.reply_to).toBe('boss-api-msg-1');
    expect(data.body).toBe('Good work!');
  });

});

describe('POST /api/boss/messages/:id/reply', () => {
  it('scopes the reply to the parent message\'s session (conversation affinity)', async () => {
    // Two live sessions under the same agent; the boss replies to a message
    // authored by session A. The reply must be targeted at session A only, so
    // session B never drains it (the mis-routing regression).
    for (const sid of ['affinity-sess-a', 'affinity-sess-b']) {
      await env.DB.prepare(
        "INSERT INTO sessions (id, agent_id, label, status) VALUES (?, ?, ?, 'working')"
      ).bind(sid, getTestAgentId(), sid).run();
    }
    await env.DB.prepare(
      "INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority, session_id) VALUES (?, ?, 'agent_to_boss', 'async', 'api', ?, 'sent', 'normal', ?)"
    ).bind('affinity-parent', getTestAgentId(), 'Question from session A', 'affinity-sess-a').run();

    const res = await testRequest('POST', 'http://localhost/api/boss/messages/affinity-parent/reply',
      bossHeaders(), { body: 'Do the two immediate fixes' });
    expect(res.status).toBe(201);
    const reply = await res.json() as { id: string; target_session_id: string | null };
    expect(reply.target_session_id).toBe('affinity-sess-a');
    const event = await env.DB.prepare('SELECT session_id, message_id FROM session_events WHERE message_id = ?').bind(reply.id).first<{ session_id: string; message_id: string }>();
    expect(event).toEqual({ session_id: 'affinity-sess-a', message_id: reply.id });

    // Session A sees it as unread; session B does not.
    const unreadFor = async (sid: string) => {
      const r = await testRequest('GET',
        `https://test.local/api/messages?unread=true&direction=boss_to_agent&target_session=${sid}`,
        authHeaders());
      const body = await r.json() as { messages: { id: string }[] };
      return body.messages.some((m) => m.id === reply.id);
    };
    expect(await unreadFor('affinity-sess-a')).toBe(true);
    expect(await unreadFor('affinity-sess-b')).toBe(false);
  });

});

describe('POST /api/boss/messages/:id/reply', () => {
  it('rejects empty reply body', returnsStatus(400, () =>
    testRequest('POST', 'http://localhost/api/boss/messages/boss-api-msg-2/reply',
      bossHeaders(), { body: '' })));

  it('returns 404 for unknown parent', returnsStatus(404, () =>
    testRequest('POST', 'http://localhost/api/boss/messages/nonexistent/reply',
      bossHeaders(), { body: 'Reply' })));

});

describe('GET /api/boss/sessions', () => {
  it('lists sessions for accessible agents', async () => {
    // Register a session first
    await env.DB.prepare(
      "INSERT OR REPLACE INTO sessions (id, agent_id, label, status, last_seen_at) VALUES (?, ?, ?, ?, datetime('now'))"
    ).bind('boss-sess-1', getTestAgentId(), 'test-session', 'working').run();

    const res = await SELF.fetch('http://localhost/api/boss/sessions', { headers: bossHeaders() });
    expect(res.status).toBe(200);
    const data = await res.json() as { sessions: unknown[] };
    expect(data.sessions).toBeInstanceOf(Array);
  });
});

