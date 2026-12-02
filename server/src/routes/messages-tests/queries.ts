// Message API regression suites extracted to keep each file bounded.
// Registers cases in messages.test.ts; depends on its shared database setup.
import { testRequest, testJson } from '../../test-request';
import { env, SELF } from 'cloudflare:test';
import { beforeAll, describe, expect, it } from 'vitest';
import { authHeaders, getTestAgentId, createAgentAuth } from '../../test-helpers';

describe('GET /api/messages', () => {
  const agent = 'message-filter-fixture';
  let headers: Record<string, string>;

  beforeAll(async () => {
    headers = await createAgentAuth(agent, 'hb_test_message_filter_fixture');
    const insert = env.DB.prepare(`INSERT INTO messages
      (agent_id, id, direction, status, priority, body, mode, created_at)
      VALUES (?, ?, ?, ?, ?, ?, 'async', '2026-01-01 00:00:00')`);
    await env.DB.batch([
      insert.bind(agent, 'filter-c', 'boss_to_agent', 'sent', 'critical', 'Review the deploy'),
      insert.bind(agent, 'filter-b', 'boss_to_agent', 'read', 'high', 'Reviewed the build'),
      insert.bind(agent, 'filter-a', 'agent_to_boss', 'sent', 'normal', 'Finished the deploy'),
      insert.bind(getTestAgentId(), 'filter-foreign', 'agent_to_boss', 'sent', 'high', 'Other deploy'),
    ]);
  });

  it.each([
    { name: 'lists messages for agent', query: '', ids: ['filter-c', 'filter-b', 'filter-a'], total: 3 },
    { name: 'filters by direction', query: 'direction=agent_to_boss', ids: ['filter-a'], total: 1 },
    { name: 'supports unread shortcut', query: 'unread=true', ids: ['filter-c'], total: 1 },
    { name: 'filters by priority', query: 'priority=high,critical', ids: ['filter-c', 'filter-b'], total: 2 },
    { name: 'searches by body text', query: 'search=deploy', ids: ['filter-c', 'filter-a'], total: 2 },
    { name: 'search returns empty for no match', query: 'search=absent', ids: [], total: 0 },
    { name: 'supports limit and offset', query: 'limit=1&offset=1', ids: ['filter-b'], total: 3 },
  ])('$name', async ({ query, ids, total }) => {
    const url = new URL('https://test.local/api/messages');
    url.search = query;
    const data = await testJson(200, SELF.fetch(url, { headers })) as {
      messages: { id: string }[];
      total: number;
    };
    expect(data.messages.map(message => message.id)).toEqual(ids);
    expect(data.total).toBe(total);
  });

  it('includes session context on list rows', async () => {
    await env.DB.prepare(
      "INSERT INTO sessions (id, agent_id, label, branch, status) VALUES (?, ?, ?, ?, 'working')"
    ).bind('list-session-context', getTestAgentId(), 'List Session', 'feat/session-list').run();
    await env.DB.prepare(
      "INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority, session_id) VALUES (?, ?, 'agent_to_boss', 'async', 'api', 'With session context', 'sent', 'normal', ?)"
    ).bind('list-session-context-message', getTestAgentId(), 'list-session-context').run();
    await env.DB.prepare(
      "INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority, session_id) VALUES (?, ?, 'agent_to_boss', 'async', 'api', 'Without session context', 'sent', 'normal', NULL)"
    ).bind('list-null-session-message', getTestAgentId()).run();

    const data = await testJson(200, SELF.fetch('https://test.local/api/messages?limit=100', {
      headers: authHeaders(),
    })) as {
      messages: {
        id: string;
        session_label?: string | null;
        session_branch?: string | null;
        session_status?: string | null;
      }[];
    };
    const sessionMessage = data.messages.find((message) => message.id === 'list-session-context-message');
    expect(sessionMessage?.session_label).toBe('List Session');
    expect(sessionMessage?.session_branch).toBe('feat/session-list');
    expect(sessionMessage?.session_status).toBe('working');

    const nullSessionMessage = data.messages.find((message) => message.id === 'list-null-session-message');
    expect(nullSessionMessage?.session_label).toBeNull();
    expect(nullSessionMessage?.session_branch).toBeNull();
    expect(nullSessionMessage?.session_status).toBeNull();
  });
});

describe('GET /api/messages/:id', () => {
  it('returns message with replies', async () => {
    // Create a message first
    const createRes = await testRequest('POST', 'https://test.local/api/messages', authHeaders(),
      { body: 'For get test' });
    const { id } = await createRes.json() as { id: string };

    const data = await testJson(200, SELF.fetch(`https://test.local/api/messages/${id}`, {
      headers: authHeaders(),
    })) as { id: string; body: string; replies: unknown[] };
    expect(data.id).toBe(id);
    expect(data.body).toBe('For get test');
    expect(data.replies).toBeInstanceOf(Array);
  });

  it('supports short ID prefix', async () => {
    const createRes = await testRequest('POST', 'https://test.local/api/messages', authHeaders(),
      { body: 'Short ID test' });
    const { id } = await createRes.json() as { id: string };
    const prefix = id.slice(0, 8);

    const data = await testJson(200, SELF.fetch(`https://test.local/api/messages/${prefix}`, {
      headers: authHeaders(),
    })) as { id: string };
    expect(data.id).toBe(id);
  });

  it('returns 404 for unknown id', async () => {
    const res = await SELF.fetch('https://test.local/api/messages/nonexistent-id', {
      headers: authHeaders(),
    });
    expect(res.status).toBe(404);
  });
});

describe('POST /api/messages/:id/reply', () => {
  it('creates a reply to a message', async () => {
    // First insert a boss_to_agent message to reply to
    const agentId = getTestAgentId();
    await env.DB.prepare(
      "INSERT INTO messages (id, agent_id, direction, mode, body, status, priority) VALUES (?, ?, 'boss_to_agent', 'async', 'Boss says hi', 'sent', 'normal')"
    ).bind('reply-test-msg', agentId).run();

    const data = await testJson(201,
      testRequest('POST', 'https://test.local/api/messages/reply-test-msg/reply', authHeaders(),
        { body: 'Agent replies' })) as { direction: string; reply_to: string; body: string };
    expect(data.direction).toBe('agent_to_boss');
    expect(data.reply_to).toBe('reply-test-msg');
    expect(data.body).toBe('Agent replies');
  });

  it('rejects empty reply body', async () => {
    await env.DB.prepare(
      "INSERT INTO messages (id, agent_id, direction, mode, body, status, priority) VALUES (?, ?, 'boss_to_agent', 'async', 'Test', 'sent', 'normal')"
    ).bind('reply-empty-msg', getTestAgentId()).run();

    const res = await testRequest('POST', 'https://test.local/api/messages/reply-empty-msg/reply', authHeaders(),
      { body: '' });
    expect(res.status).toBe(400);
  });

  it('returns 404 for unknown parent', async () => {
    const res = await testRequest('POST', 'https://test.local/api/messages/nonexistent/reply', authHeaders(),
      { body: 'Reply to nothing' });
    expect(res.status).toBe(404);
  });

  it('sets target_agent_id on agent-to-agent replies and exposes them to the original sender', async () => {
    const otherHeaders = await createAgentAuth('reply-agent-2', 'hb_test_key_reply_agent_2_000000');
    await env.DB.prepare(
      "INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority, session_id, target_agent_id) VALUES (?, ?, 'agent_to_agent', 'async', 'api', 'Ping', 'sent', 'normal', ?, ?)"
    ).bind('reply-a2a-parent', getTestAgentId(), 'session-a2a-parent', 'reply-agent-2').run();

    const reply = await testJson(201,
      testRequest('POST', 'https://test.local/api/messages/reply-a2a-parent/reply', otherHeaders,
        { body: 'Pong back' })) as { id: string; direction: string; target_agent_id: string | null; target_session_id: string | null };
    expect(reply.direction).toBe('agent_to_agent');
    expect(reply.target_agent_id).toBe(getTestAgentId());
    expect(reply.target_session_id).toBe('session-a2a-parent');

    const storedReply = await env.DB.prepare(
      'SELECT target_agent_id, target_session_id FROM messages WHERE id = ?'
    ).bind(reply.id).first<{ target_agent_id: string | null; target_session_id: string | null }>();
    expect(storedReply?.target_agent_id).toBe(getTestAgentId());
    expect(storedReply?.target_session_id).toBe('session-a2a-parent');

    const senderList = await testJson(200,
      SELF.fetch('https://test.local/api/messages?direction=agent_to_agent', {
        headers: authHeaders(),
      })) as { messages: { id: string; body: string }[] };
    expect(senderList.messages.some((message) => message.id === reply.id && message.body === 'Pong back')).toBe(true);
  });
});
