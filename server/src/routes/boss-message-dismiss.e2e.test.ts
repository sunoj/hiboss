// HTTP contract for dismissing an ask: closes it once, records no choice, and reaches the agent.
// Covers option, blocking and form asks, invalid reasons, non-ask parents, viewers and late dismissals.
// Depends on the Worker API, seeded D1 sessions and a bearer boss token without a signing key.

import { testRequest, testJson } from '../test-request';
import { env } from 'cloudflare:test';
import { beforeAll, describe, expect, it } from 'vitest';
import { getTestAgentId, seedBossToken, seedDatabase } from '../test-helpers';
import { DISMISS_BODIES } from '../ask-dismissal';

const TOKEN = `hb_boss_dismiss_${'cd'.repeat(8)}`;
const VIEWER = `hb_boss_dismiss_viewer_${'ef'.repeat(8)}`;
const SESSION_ID = 'dismiss-session';
const PAST = new Date(Date.now() - 3_600_000).toISOString();
const FORM = { catalogVersion: 2, input: { type: 'RankedChoice', props: {
  label: 'Order', value: { $bindState: '/form/answer' },
  options: [{ id: 'a', label: 'A' }, { id: 'b', label: 'B' }] } } };

interface StoredReply { id: string; body: string; direction: string; metadata: Record<string, unknown> }

beforeAll(async () => {
  await seedDatabase();
  await seedBossToken('Dismiss Boss', 'admin', TOKEN);
  await seedBossToken('Dismiss Viewer', 'viewer', VIEWER);
  await env.DB.prepare(
    "INSERT INTO sessions (id, agent_id, label, status) VALUES (?, ?, 'Dismissals', 'working')",
  ).bind(SESSION_ID, getTestAgentId()).run();
});

describe('dismissing an ask', () => {
  it('closes an option ask without recording a selected option', async () => {
    const id = await insertAsk({ metadata: { options: ['Set B', 'Set I'], default_option: 'Set B' } });
    const stored = await testJson(201, dismiss(id, 'none_fit')) as StoredReply;
    expect(stored.direction).toBe('boss_to_agent');
    expect(stored.body).toBe(DISMISS_BODIES.none_fit);
    expect(stored.metadata.dismissed).toBe('none_fit');
    const parent = await parentRow(id);
    expect(parent.status).toBe('replied');
    expect(parent.metadata).toMatchObject({ options_resolved: true, dismissed: 'none_fit' });
    expect(parent.metadata).not.toHaveProperty('selected_option');
  });

  it('refuses a second dismissal and a later answer', async () => {
    const id = await insertAsk({ metadata: { options: ['Yes', 'No'] } });
    await testJson(201, dismiss(id, 'skip'));
    const again = await dismiss(id, 'not_applicable');
    expect(again.status).toBe(409);
    const answer = await testRequest('POST', `http://localhost/api/boss/messages/${id}/reply`, headers(TOKEN),
      { body: 'Yes' });
    expect(answer.status).toBe(409);
    expect(await replyCount(id)).toBe(1);
  });

  it('closes a blocking ask and a form ask, which owes no form answer when dismissed', async () => {
    const blocking = await insertAsk({ mode: 'blocking' });
    await testJson(201, dismiss(blocking, 'not_applicable'));
    const form = await insertAsk({ mode: 'blocking', metadata: { form: FORM } });
    const stored = await testJson(201, dismiss(form, 'skip')) as StoredReply;
    expect(stored.metadata).not.toHaveProperty('answers');
  });

  it('rejects an unknown or missing reason', async () => {
    const id = await insertAsk({ metadata: { options: ['Yes'] } });
    expect((await dismiss(id, 'later')).status).toBe(400);
    expect((await testRequest('POST', url(id), headers(TOKEN), {})).status).toBe(400);
    expect(await replyCount(id)).toBe(0);
  });

  it('refuses a message that is not an ask or a channel request (422) and an expired ask (409)', async () => {
    const plain = await insertAsk({});
    const channel = await insertAsk({ type: 'channel_create_request', metadata: { options: ['Approve', 'Decline'] } });
    const expired = await insertAsk({ metadata: { options: ['Yes'] }, expires_at: PAST });
    for (const [id, status] of [[plain, 422], [channel, 422], [expired, 409]] as const) {
      expect((await dismiss(id, 'skip')).status).toBe(status);
      expect(await replyCount(id)).toBe(0);
    }
  });

  it('refuses a viewer', async () => {
    const id = await insertAsk({ metadata: { options: ['Yes'] } });
    expect((await testRequest('POST', url(id), headers(VIEWER), { reason: 'skip' })).status).toBe(403);
  });
});

interface AskFields { mode?: string; metadata?: Record<string, unknown>; expires_at?: string; type?: string }

async function insertAsk(fields: AskFields): Promise<string> {
  const id = crypto.randomUUID().replaceAll('-', '');
  await env.DB.prepare(
    `INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, metadata, expires_at, session_id, type)
     VALUES (?, ?, 'agent_to_boss', ?, 'api', 'Question', 'sent', ?, ?, ?, ?)`,
  ).bind(id, getTestAgentId(), fields.mode ?? 'async', fields.metadata ? JSON.stringify(fields.metadata) : null,
    fields.expires_at ?? null, SESSION_ID, fields.type ?? null).run();
  return id;
}

function url(id: string): string {
  return `http://localhost/api/boss/messages/${id}/dismiss`;
}

function dismiss(id: string, reason: string): Promise<Response> {
  return testRequest('POST', url(id), headers(TOKEN), { reason });
}

function headers(token: string): Record<string, string> {
  return { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
}

async function parentRow(id: string): Promise<{ status: string; metadata: Record<string, unknown> }> {
  const row = await env.DB.prepare('SELECT status, metadata FROM messages WHERE id = ?')
    .bind(id).first<{ status: string; metadata: string }>();
  return { status: row?.status ?? '', metadata: JSON.parse(row?.metadata ?? '{}') as Record<string, unknown> };
}

async function replyCount(id: string): Promise<number> {
  const row = await env.DB.prepare('SELECT COUNT(*) AS n FROM messages WHERE reply_to = ?')
    .bind(id).first<{ n: number }>();
  return row?.n ?? 0;
}
