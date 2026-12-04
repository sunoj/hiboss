// Per-boss "handled" state of bot-channel alerts (display state only; notifications never change).
// Exports bossChannelAlertsRouter (GET /api/boss/channel-alerts) and channelAlertsRouter, mounted at
// /api/sessions (POST /:id/alerts/handled, DELETE /:id/alerts/handled/:messageId). Any boss role marks
// its own state on a channel it can see (404 otherwise). Depends on channel access and the alert store.
import { Hono } from 'hono';
import type { Env } from '../types';
import { getBossId, getBossRole } from '../middleware/auth';
import { logAudit } from '../audit';
import { alertEntries, alertOf, visibleChannels } from '../integrations/channel-alerts-query';
import { markAllHandled, markHandled, unmarkHandled } from '../integrations/channel-alerts-write';
import type { ChannelRef } from '../records/history';
import { bossOnly, channelOf, type ChannelContext } from './channel-access';

const BODY_MAX = 1024;

const boss = new Hono<{ Bindings: Env }>({});
boss.use('/', bossOnly);
boss.get('/', async (c) => {
  const channels = await visibleChannels(c.env.DB, getBossId(c), getBossRole(c));
  return c.json({ channels: await alertEntries(c.env.DB, getBossId(c), channels) });
});

const sessions = new Hono<{ Bindings: Env }>({});
for (const path of ['/:id/alerts/handled', '/:id/alerts/handled/*']) sessions.use(path, bossOnly);

type MarkBody = { messageId: string } | { all: true };

async function readMark(c: ChannelContext): Promise<MarkBody | null> {
  const text = await c.req.text().catch(() => '');
  if (!text || text.length > BODY_MAX) return null;
  try {
    const value = JSON.parse(text) as { message_id?: unknown; all?: unknown } | null;
    if (value?.all === true && value.message_id === undefined) return { all: true };
    if (typeof value?.message_id === 'string' && value.message_id && value.all === undefined) {
      return { messageId: value.message_id };
    }
    return null;
  } catch {
    return null;
  }
}

function audit(c: ChannelContext, action: string, type: string, id: string, session: string): void {
  c.executionCtx.waitUntil(logAudit(c.env, 'boss', getBossId(c), `channel.alert.${action}`, type, id, session));
}

async function entry(c: ChannelContext, channel: ChannelRef): Promise<Response> {
  const [value] = await alertEntries(c.env.DB, getBossId(c), [channel]);
  return c.json(value);
}

sessions.post('/:id/alerts/handled', async (c) => {
  const channel = await channelOf(c);
  if (!channel) return c.text('not found', 404);
  const body = await readMark(c);
  if (!body) return c.text('body must be {"message_id": id} or {"all": true}', 400);
  if ('all' in body) {
    if (await markAllHandled(c.env.DB, getBossId(c), channel.session)) {
      audit(c, 'handled_all', 'session', channel.session, channel.session);
    }
    return entry(c, channel);
  }
  const alert = await alertOf(c.env.DB, channel.session, body.messageId);
  if (!alert) return c.text('alert not found in this channel', 404);
  await markHandled(c.env.DB, getBossId(c), channel.session, alert.id);
  audit(c, 'handled', 'message', alert.id, channel.session);
  return entry(c, channel);
});

sessions.delete('/:id/alerts/handled/:messageId', async (c) => {
  const channel = await channelOf(c);
  if (!channel) return c.text('not found', 404);
  const alert = await alertOf(c.env.DB, channel.session, c.req.param('messageId'));
  if (!alert) return c.text('alert not found in this channel', 404);
  await unmarkHandled(c.env.DB, getBossId(c), channel.session, alert);
  audit(c, 'unhandled', 'message', alert.id, channel.session);
  return entry(c, channel);
});

export const bossChannelAlertsRouter = boss;
export const channelAlertsRouter = sessions;
