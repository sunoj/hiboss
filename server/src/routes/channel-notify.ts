// Per-boss notify level for one integration channel: GET and PUT /api/sessions/:id/notify.
// Exports channelNotifyRouter, mounted at /api/sessions beside the session event routes.
// Depends on dual auth (boss only), session visibility, and the push gate's level parser.
import { Hono } from 'hono';
import type { Env } from '../types';
import { dualAuth, getBossId, isBossAuth } from '../middleware/auth';
import { logAudit } from '../audit';
import { NOTIFY_LEVELS, notifyLevel } from '../push/channel-notify';
import { visibleSessionId } from './session-events';

const routes = new Hono<{ Bindings: Env }>({});
routes.use('/:id/notify', dualAuth);
routes.use('/:id/notify', async (c, next) => {
  if (!isBossAuth(c)) return c.text('boss authentication required', 403);
  c.header('Cache-Control', 'private, no-store');
  await next();
});

/** Only an integration's session has a level; an agent conversation keeps the priority tiers. */
async function integrationSession(c: Parameters<typeof visibleSessionId>[0]): Promise<string | null> {
  const session = await visibleSessionId(c);
  if (!session) return null;
  const row = await c.env.DB.prepare(`SELECT s.id FROM sessions s JOIN api_keys a ON a.id = s.agent_id
    WHERE s.id = ? AND a.kind = 'integration'`).bind(session).first<{ id: string }>();
  return row?.id ?? null;
}

routes.get('/:id/notify', async (c) => {
  const session = await integrationSession(c);
  if (!session) return c.text('not found', 404);
  const row = await c.env.DB.prepare('SELECT preferences FROM bosses WHERE id = ?')
    .bind(getBossId(c)).first<{ preferences: string | null }>();
  return c.json({ level: notifyLevel(row?.preferences, session) });
});

routes.put('/:id/notify', async (c) => {
  const session = await integrationSession(c);
  if (!session) return c.text('not found', 404);
  const body = await c.req.json<{ level?: unknown }>().catch(() => null);
  const level = NOTIFY_LEVELS.find((value) => value === body?.level);
  if (!level) return c.text(`level must be one of ${NOTIFY_LEVELS.join(', ')}`, 400);
  // One statement, so two concurrent level writes cannot drop each other.
  // Preferences writes elsewhere carry channel_notify over in SQL as well (see boss-preferences.ts).
  await c.env.DB.prepare(`UPDATE bosses SET preferences = json_set(COALESCE(preferences, '{}'), '$.channel_notify',
      json_set(CASE WHEN json_type(preferences, '$.channel_notify') = 'object'
        THEN json_extract(preferences, '$.channel_notify') ELSE '{}' END, '$."' || ? || '"', ?))
    WHERE id = ?`).bind(session, level, getBossId(c)).run();
  c.executionCtx.waitUntil(logAudit(c.env, 'boss', getBossId(c), 'channel.notify', 'session', session, level));
  return c.json({ level });
});

export const channelNotifyRouter = routes;
