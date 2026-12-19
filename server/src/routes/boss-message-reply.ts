// Handles boss replies with optional paired-device signature enforcement.
// Exports a focused router mounted before the broader boss API router.
// Depends on boss auth, access checks, message options, and provenance verification.

import { Hono, type Context } from 'hono';
import type { Env, MessageRow } from '../types';
import { OPEN_MESSAGE_STATUS } from '../message-status';
import { isDecisionAnswerable, isDecisionReply } from '../decision-answerability';
import {
  bossAuth, getBossId, getBossName, getBossRole, getBossTokenId, getClientId,
} from '../middleware/auth';
import { authenticateBossReply } from '../message-security';
import { stampAnsweredBy } from '../answered-by';
import { createMessageId } from '../session-events';
import { notifyAgentCallback } from '../notify';
import { logAudit } from '../audit';
import { persistOptionReply, type OptionClaimResult } from './boss-option-reply';
import { deferredAnnounce, type Announce } from '../push/resolution';
import { withdrawResolvedOptions } from './message-options';
import { getAccessibleAgentIds } from './boss-api';
import { findMessageByIdPrefix } from './id-prefix';
import { mapMessageRow, replyTargetSession } from './message-helpers';
import { askFormOf, validateFormAnswers } from './message-form';

export type BossContext = Context<{ Bindings: Env }>;
const routes = new Hono<{ Bindings: Env }>({});
routes.use('*', bossAuth);
routes.post('/messages/:id/reply', handleReply);

async function handleReply(c: BossContext): Promise<Response> {
  const role = getBossRole(c);
  if (role === 'viewer') return c.text('viewer cannot send messages', 403);
  const parent = await findParent(c);
  if (!parent) return c.text('not found', 404);
  if (isWebhookMessage(parent)) return c.text('a webhook integration does not read replies', 409);
  const payload = await parsePayload(c);
  if (!payload?.body) return c.text('body is required', 400);
  if (parent.type === 'channel_create_request') {
    if (role !== 'admin') return c.text('administrator approval required', 403);
    if (!['Approve', 'Decline'].includes(payload.body)) return c.text('select an offered decision', 400);
  }
  const answers = formAnswers(parent, payload.answers);
  if (!answers.ok) return c.text(answers.error, answers.status);
  const bossId = getBossId(c);
  const authenticated = await authenticateBossReply({
    env: c.env, bossId, bossName: getBossName(c), tokenId: getBossTokenId(c),
    parentMessageId: parent.id, body: payload.body, signedMessage: payload.signedMessage,
    answers: answers.value,
  });
  if (!authenticated.ok) return c.text(authenticated.error, authenticated.status);
  const duplicate = await findDuplicate(c.env, parent.agent_id, authenticated.value.idempotencyKey);
  if (duplicate) return c.json(mapMessageRow(duplicate));
  if (!await isDecisionAnswerable(c.env, parent.id)) return c.text('decision no longer open', 409);
  const stamped = await stampAnsweredBy(c.env, bossId, getClientId(c), authenticated.value.provenance);
  const provenance = answers.value === undefined ? stamped : { ...stamped, answers: answers.value };
  const optionClaim = await insertReply(c.env, parent, { ...authenticated.value, provenance },
    deferredAnnounce(c.executionCtx), answers.value !== undefined,
    parent.type === 'channel_create_request' ? bossId : undefined);
  if (optionClaim.kind === 'resolved') return c.text('decision no longer open', 409);
  if (optionClaim.kind === 'form_required') return c.text(FORM_REQUIRED, 409);
  if (optionClaim.kind === 'failed' || optionClaim.kind === 'invalid_choice') return c.text('failed to persist', 500);
  finishReply(c, parent, optionClaim.reply, optionClaim.kind, bossId, getBossName(c));
  return c.json(mapMessageRow(optionClaim.reply), 201);
}

const FORM_REQUIRED = 'this question needs a form answer; update HiBoss to answer it';

/**
 * A form ask takes only a validated `answers` value (409 without one, so a client that cannot
 * render the form cannot answer it in text); any other message refuses `answers`.
 */
function formAnswers(parent: MessageRow, raw: unknown):
  { ok: true; value: unknown } | { ok: false; status: 400 | 409; error: string } {
  const form = askFormOf(parent.metadata);
  if (!form) return raw === undefined ? { ok: true, value: undefined } : { ok: false, status: 400, error: 'this message takes no form answer' };
  if (raw === undefined) return { ok: false, status: 409, error: FORM_REQUIRED };
  const valid = validateFormAnswers(form, raw);
  return valid.ok ? { ok: true, value: valid.value } : { ok: false, status: 400, error: valid.error };
}

/** Webhook posts come from a key-less integration, so a reply would never be read. */
export function isWebhookMessage(message: MessageRow): boolean {
  try {
    return (JSON.parse(message.metadata ?? 'null') as { source?: unknown } | null)?.source === 'webhook';
  } catch { return false; }
}

export async function findParent(c: BossContext): Promise<MessageRow | null> {
  const bossId = getBossId(c);
  const agentIds = await getAccessibleAgentIds(c.env, bossId, getBossRole(c));
  const id = c.req.param('id') ?? '';
  const row = await findMessageByIdPrefix(c.env.DB, id);
  return row && agentIds.includes(row.agent_id) ? row : null;
}

async function parsePayload(c: BossContext): Promise<{
  body: string;
  signedMessage?: unknown;
  answers?: unknown;
} | null> {
  try {
    const value = await c.req.json<unknown>();
    if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
    const record = value as Record<string, unknown>;
    const body = typeof record.body === 'string' ? record.body.trim() : '';
    return { body, ...(record.signed_message !== undefined
      ? { signedMessage: record.signed_message } : {}),
    ...(record.answers !== undefined ? { answers: record.answers } : {}) };
  } catch {
    return null;
  }
}

export async function findDuplicate(
  env: Env,
  agentId: string,
  idempotencyKey: string | null,
): Promise<MessageRow | null> {
  if (!idempotencyKey) return null;
  return env.DB.prepare(
    'SELECT * FROM messages WHERE agent_id = ? AND idempotency_key = ?',
  ).bind(agentId, idempotencyKey).first<MessageRow>();
}

async function insertReply(
  env: Env,
  parent: MessageRow,
  authenticated: { body: string; idempotencyKey: string | null; provenance: Record<string, unknown> },
  announce: Announce,
  formAnswered: boolean,
  channelBoss?: string,
): Promise<OptionClaimResult> {
  const targetSession = replyTargetSession(parent);
  return persistOptionReply(
    env,
    parent,
    authenticated.body,
    true,
    `INSERT INTO messages
       (id, agent_id, direction, mode, channel, body, status, priority, reply_to,
        idempotency_key, metadata, target_session_id)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING *`,
    [createMessageId(), parent.agent_id, 'boss_to_agent', 'async', 'api',
      authenticated.body, 'sent', 'normal', parent.id, authenticated.idempotencyKey,
      JSON.stringify(authenticated.provenance), targetSession],
    targetSession,
    { announce, formAnswered, channelBoss },
  );
}

function finishReply(
  c: BossContext,
  parent: MessageRow,
  inserted: MessageRow,
  optionKind: 'not_option' | 'claimed',
  bossId: string,
  bossName: string,
): void {
  // A reply that is not a decision under isDecisionReply is stored and leaves the parent open.
  if (optionKind === 'not_option' && isDecisionReply(parent, inserted)) c.executionCtx.waitUntil(
    c.env.DB.prepare(`UPDATE messages SET status = 'replied', updated_at = datetime('now') WHERE id = ? AND ${OPEN_MESSAGE_STATUS}`)
      .bind(parent.id).run(),
  );
  if (optionKind === 'claimed') {
    c.executionCtx.waitUntil(withdrawResolvedOptions(c.env, parent, inserted.body).catch(() => {}));
  }
  c.executionCtx.waitUntil(notifyAgentCallback(c.env, parent.agent_id, inserted));
  c.executionCtx.waitUntil(
    logAudit(c.env, 'boss', bossId, 'message.reply', 'message', parent.id, bossName),
  );
}

export const bossMessageReplyRouter = routes;
