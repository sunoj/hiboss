// Boss access to an integration channel's templates and records.
// Exports ChannelContext, channelOf, canWriteTemplates and bossOnly; depends on dual auth.
// A boss sees only channels of agents they can see (404 otherwise); writes need admin or manager.
import type { Context, Next } from 'hono';
import type { Env } from '../types';
import { dualAuth, getBossId, getBossRole, isBossAuth } from '../middleware/auth';
import type { ChannelRef } from '../records/history';

export type ChannelContext = Context<{ Bindings: Env }>;

/**
 * Boss authentication only, and nothing here is cached. Sibling routers on /api/sessions usually
 * authenticated the request already; the credential is looked up again only when none did.
 */
export async function bossOnly(c: ChannelContext, next: Next): Promise<Response | void> {
  if (!isBossAuth(c)) {
    const denied = await dualAuth(c as Parameters<typeof dualAuth>[0], async () => {});
    if (denied) return denied;
  }
  if (!isBossAuth(c)) return c.text('boss authentication required', 403);
  c.header('Cache-Control', 'private, no-store');
  await next();
}

/**
 * The session of an integration the boss can see, or null: an agent conversation has no templates.
 * Same rule as getAccessibleAgentIds (admins see every agent, others their granted ones), in one read.
 */
export async function channelOf(c: ChannelContext): Promise<ChannelRef | null> {
  const row = await c.env.DB.prepare(`SELECT s.id, s.agent_id FROM sessions s JOIN api_keys a ON a.id = s.agent_id
    WHERE s.id = ? AND a.kind = 'integration' AND (? = 'admin'
      OR EXISTS (SELECT 1 FROM boss_agent_access g WHERE g.boss_id = ? AND g.agent_id = s.agent_id))`)
    .bind(c.req.param('id') ?? '', getBossRole(c), getBossId(c)).first<{ id: string; agent_id: string }>();
  return row ? { session: row.id, agent: row.agent_id } : null;
}

export function canWriteTemplates(c: ChannelContext): boolean {
  const role = getBossRole(c);
  return role === 'admin' || role === 'manager';
}
