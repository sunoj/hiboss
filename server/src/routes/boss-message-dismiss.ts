// Closes an open ask to the boss without choosing an option: skipped, none fit, or obsolete.
// Exports the router for POST /messages/:id/dismiss, mounted beside the boss reply route.
// Depends on boss auth, reply signing, the single-answer claim and the resolution fan-out.

import { Hono } from 'hono';
import type { Env, MessageRow } from '../types';
import { isDecisionAnswerable } from '../decision-answerability';
import { bossAuth, getBossId, getBossName, getBossRole, getBossTokenId, getClientId } from '../middleware/auth';
import { authenticateBossReply } from '../message-security';
import { stampAnsweredBy } from '../answered-by';
import { createMessageId } from '../session-events';
import { notifyAgentCallback } from '../notify';
import { logAudit } from '../audit';
import { persistOptionReply } from './boss-option-reply';
import { deferredAnnounce } from '../push/resolution';
import { MESSAGE_METADATA_OBJECT_SQL } from './message-reactions';
import { mapMessageRow, replyTargetSession } from './message-helpers';
import { DISMISS_BODIES, parseDismissReason, type DismissReason } from '../ask-dismissal';
import { type BossContext, findDuplicate, findParent, isWebhookMessage } from './boss-message-reply';

const routes = new Hono<{ Bindings: Env }>({});
// Scoped to its path: mounted at /api/boss, a '*' middleware would authenticate every boss request twice.
routes.use('/messages/:id/dismiss', bossAuth);
routes.post('/messages/:id/dismiss', handleDismiss);

async function handleDismiss(c: BossContext): Promise<Response> {
  if (getBossRole(c) === 'viewer') return c.text('viewer cannot send messages', 403);
  const parent = await findParent(c);
  if (!parent) return c.text('not found', 404);
  // 422, not 409: clients read 409 as "answered elsewhere" and would close the card.
  if (!isDismissableAsk(parent)) return c.text('only an ask to the boss can be dismissed', 422);
  const request = await parseRequest(c);
  if (!request) return c.text('reason must be skip, none_fit or not_applicable', 400);
  const body = DISMISS_BODIES[request.reason];
  const bossId = getBossId(c);
  const authenticated = await authenticateBossReply({
    env: c.env, bossId, bossName: getBossName(c), tokenId: getBossTokenId(c),
    parentMessageId: parent.id, body, signedMessage: request.signedMessage, dismiss: request.reason,
  });
  if (!authenticated.ok) return c.text(authenticated.error, authenticated.status);
  if (authenticated.value.body !== body) return c.text('signed message does not match request', 401);
  const duplicate = await findDuplicate(c.env, parent.agent_id, authenticated.value.idempotencyKey);
  if (duplicate) return c.json(mapMessageRow(duplicate));
  if (!await isDecisionAnswerable(c.env, parent.id)) return c.text('decision no longer open', 409);
  const stamped = await stampAnsweredBy(c.env, bossId, getClientId(c), authenticated.value.provenance);
  const target = replyTargetSession(parent);
  const claim = await persistOptionReply(c.env, parent, body, true,
    `INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority, reply_to,
       idempotency_key, metadata, target_session_id)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING *`,
    [createMessageId(), parent.agent_id, 'boss_to_agent', 'async', 'api', body, 'sent', 'normal', parent.id,
      authenticated.value.idempotencyKey, JSON.stringify({ ...stamped, dismissed: request.reason }), target],
    target, { announce: deferredAnnounce(c.executionCtx), dismissed: true });
  if (claim.kind === 'resolved') return c.text('decision no longer open', 409);
  if (claim.kind !== 'claimed') return c.text('failed to persist', 500);
  // Awaited so a client refetching on the resolution push already sees the marker.
  await markDismissed(c.env, parent.id, request.reason).catch(() => {});
  c.executionCtx.waitUntil(notifyAgentCallback(c.env, parent.agent_id, claim.reply));
  c.executionCtx.waitUntil(logAudit(c.env, 'boss', bossId, 'message.dismiss', 'message', parent.id, getBossName(c)));
  return c.json(mapMessageRow(claim.reply), 201);
}

/** A boss ask: options or blocking. A channel request takes only Approve or Decline. */
function isDismissableAsk(parent: MessageRow): boolean {
  if (parent.direction !== 'agent_to_boss' || parent.type === 'channel_create_request') return false;
  if (isWebhookMessage(parent)) return false;
  return parent.mode === 'blocking' || hasOptions(parent.metadata);
}

function hasOptions(metadata: string | null): boolean {
  try {
    const options = (JSON.parse(metadata ?? 'null') as { options?: unknown } | null)?.options;
    return Array.isArray(options) && options.length > 0;
  } catch { return false; }
}

async function parseRequest(c: BossContext): Promise<{ reason: DismissReason; signedMessage?: unknown } | null> {
  try {
    const value = await c.req.json<unknown>();
    if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
    const record = value as Record<string, unknown>;
    const reason = parseDismissReason(record.reason);
    if (!reason) return null;
    return { reason, ...(record.signed_message !== undefined ? { signedMessage: record.signed_message } : {}) };
  } catch {
    return null;
  }
}

/** The ask is resolved with no selected option, so clients show it dismissed, not answered. */
async function markDismissed(env: Env, parentId: string, reason: DismissReason): Promise<void> {
  await env.DB.prepare(`UPDATE messages SET metadata = json_remove(json_set(${MESSAGE_METADATA_OBJECT_SQL},
      '$.options_resolved', json('true'), '$.dismissed', ?), '$.actions'), updated_at = datetime('now')
    WHERE id = ?`).bind(reason, parentId).run();
}

export const bossMessageDismissRouter = routes;
