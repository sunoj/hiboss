// Agent-facing requests for one human-approved integration. Claims cannot change the approved parameters.
// The boss reply path records the decision atomically, and creation consumes it in the provisioning batch.
import { Hono } from 'hono';
import { apiAuth, getAgentId } from '../middleware/auth';
import { agentApiMetadata } from '../message-security/provenance';
import { agentRequiresSignature } from '../message-security';
import { checkRateLimit } from '../routes/message-helpers';
import { persistSend, finishSend } from '../routes/message-send';
import type { SendInput } from '../routes/message-send-input';
import type { SendTarget } from '../routes/message-send-target';
import type { Env } from '../types';
import { createIntegration, type PriorityCap } from './repository';
import { webhookPath } from './credentials';
import { ownsSession } from '../projects';

const routes = new Hono<{ Bindings: Env }>();
routes.use('*', apiAuth);
routes.use('*', async (c, next) => { await next(); c.header('Cache-Control', 'no-store'); });
const target: SendTarget = { direction: 'agent_to_boss', targetAgentId: null,
  targetSessionId: null, targetSession: null, targetWarning: null };

routes.post('/', async (c) => {
  const actor = getAgentId(c);
  const body = await c.req.json<Record<string, unknown>>().catch(() => null);
  const name = typeof body?.name === 'string' ? body.name.trim() : '';
  const cap = body?.priority_cap ?? 'low';
  if (!/^[\p{L}\p{N}][\p{L}\p{N} _.-]{0,79}$/u.test(name)) return c.text('invalid channel name', 400);
  if (cap !== 'low' && cap !== 'normal' && cap !== 'high') return c.text('invalid priority', 400);
  const session = typeof body?.session_id === 'string' ? body.session_id : null;
  if (!await ownsSession(c.env.DB, session, actor)) return c.text('invalid session', 403);
  // The question is written by the server, so there is nothing for a signing agent to sign; a
  // signing agent's bearer key alone must not be able to ask for a webhook (as group broadcast).
  if (await agentRequiresSignature(c.env, actor)) {
    return c.text('channel requests are unavailable to a signing agent; ask the boss to create the channel', 409);
  }
  const taken = await c.env.DB.prepare('SELECT 1 FROM api_keys WHERE name = ?').bind(name).first();
  if (taken) return c.text('a channel or agent with this name exists', 409);
  const limit = await c.env.DB.prepare('SELECT rate_limit FROM api_keys WHERE id = ?')
    .bind(actor).first<number>('rate_limit');
  if (limit && await checkRateLimit(c.env, actor, limit)) return c.text('request rate exceeded', 429);
  const options = ['Approve', 'Decline'];
  const input: SendInput = {
    agentId: actor, body: `Create channel “${name}” with ${cap} notification priority?`,
    payload: { timeout: 3600 }, mode: 'blocking', priority: 'normal', options,
    // The requesting agent's provenance, not the system's: the boss sees who is asking.
    metadata: { ...agentApiMetadata(actor), options, ask_deadline: true, content:
      'Approval lets the requesting agent claim one send-only Discord webhook for this channel.' },
    messageType: 'channel_create_request', sessionId: session, toAgent: null, fileUrl: undefined,
    idempotencyKey: null, clientMetadata: null, timeout: 3600,
  };
  const msg = await persistSend(c, input, target, (id) => [c.env.DB.prepare(`INSERT INTO channel_requests
    (id, requester, name, priority, expires) VALUES (?, ?, ?, ?, unixepoch() + 3600)`)
    .bind(id, actor, name, cap)]);
  if (msg instanceof Response) return msg;
  return finishSend(c, input, target, msg);
});

routes.post('/:id/claim', async (c) => {
  const id = c.req.param('id');
  const actor = getAgentId(c);
  const row = await c.env.DB.prepare(`SELECT name, priority, decision, webhook_id, expires <= unixepoch() AS expired
    FROM channel_requests WHERE id = ? AND requester = ?`).bind(id, actor)
    .first<{ name: string; priority: PriorityCap; decision: string | null; webhook_id: string | null; expired: number }>();
  if (!row) return c.text('not found', 404);
  if (row.webhook_id) return c.text('already claimed', 409);
  if (row.expired) return c.text('request expired', 410);
  if (row.decision !== 'Approve') return c.text(row.decision === 'Decline' ? 'request declined' : 'awaiting approval', 409);
  const created = await createIntegration(c.env.DB, row.name, row.priority, actor, id);
  if (!created) return c.text('channel exists or request already consumed', 409);
  const { webhook, ...integration } = created;
  const url = new URL(webhookPath(webhook.id, webhook.token), c.req.url).toString();
  return c.json({ ...integration, webhook: { id: webhook.id, url } }, 201);
});

export default routes;
