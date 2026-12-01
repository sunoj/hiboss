// Discord-compatible Execute Webhook endpoint: a sender swaps discord.com for the HiBoss host.
// Exports the router mounted at /api/webhooks and /api/v{n}/webhooks for /{id}/{token}.
// Dependencies: Hono, webhook credentials, the shared send core, and the Discord payload helpers.
import { Hono, type Context } from 'hono';
import { cacheSenderAvatar } from './avatar';
import { classifyChannel } from './channel-class';
import type { Env, Priority } from '../types';
import { finishSend, persistSend } from '../routes/message-send';
import { type SendInput } from '../routes/message-send-input';
import type { SendTarget } from '../routes/message-send-target';
import { webhookProvenance } from '../message-security/provenance';
import { DEFAULT_RATE_LIMIT, findWebhook, reserveRateSlot, type WebhookCredential } from './credentials';
import { INVALID_BODY, SUPPRESS_NOTIFICATIONS, type DiscordError, type DiscordPayload } from './discord-payload';
import { renderDiscordMessage } from './discord-render';
import { listWebhookFiles, readWebhookBody, type WebhookBody } from './webhook-body';
import { displayedEmbeds } from '../records/displayed';
import { cutChars } from '../records/extract';
import { arrivalRecords, recordStamps, recordStatements } from '../records/ingest';

const router = new Hono<{ Bindings: Env }>({});
// Responses can echo the URL's token (GET); nothing here may be cached by a proxy.
router.use('*', async (c, next) => { await next(); c.header('Cache-Control', 'no-store'); });
const PATH = '/:id{[0-9]{17,20}}/:token{[A-Za-z0-9_-]{1,128}}';
const UNKNOWN_WEBHOOK: DiscordError = { status: 404, code: 10015, message: 'Unknown Webhook' };
const TARGET: SendTarget = { targetAgentId: null, targetSessionId: null, direction: 'agent_to_boss',
  targetWarning: null, targetSession: null };

type WebhookContext = Context<{ Bindings: Env }>;

function discordError(c: WebhookContext, error: DiscordError): Response {
  return c.json({ message: error.message, code: error.code }, error.status);
}

async function authenticate(c: WebhookContext): Promise<WebhookCredential | null> {
  return findWebhook(c.env.DB, c.req.param('id') ?? '', c.req.param('token') ?? '');
}

router.get(PATH, async (c) => {
  const credential = await authenticate(c);
  if (!credential) return discordError(c, UNKNOWN_WEBHOOK);
  return c.json({ id: credential.id, type: 1, name: credential.label, avatar: null, channel_id: null,
    guild_id: null, application_id: null, token: c.req.param('token') });
});

/** Credentials and quota come first, so an unknown or throttled sender never makes the body be read. */
router.post(PATH, async (c) => {
  const credential = await authenticate(c);
  if (!credential) return discordError(c, UNKNOWN_WEBHOOK);
  if (!await reserveRateSlot(c.env.DB, credential.agent_id, limitOf(credential))) return rateLimited(c, credential);
  const body = await readWebhookBody(c.req.raw);
  if ('status' in body) return discordError(c, body);
  return deliver(c, credential, body);
});

function limitOf(credential: WebhookCredential): number {
  return credential.rate_limit ?? DEFAULT_RATE_LIMIT;
}

router.on(['PUT', 'PATCH', 'DELETE'], PATH, (c) =>
  discordError(c, { status: 405, code: 0, message: '405: Method Not Allowed' }));

function rateLimited(c: WebhookContext, credential: WebhookCredential): Response {
  // The window is the last minute of messages, so a minute always clears it.
  c.header('Retry-After', '60');
  c.header('X-RateLimit-Limit', String(limitOf(credential)));
  c.header('X-RateLimit-Remaining', '0');
  c.header('X-RateLimit-Reset-After', '60');
  c.header('X-RateLimit-Bucket', credential.id);
  c.header('X-RateLimit-Scope', 'user');
  return c.json({ message: 'You are being rate limited.', retry_after: 60, global: false }, 429);
}

function priorityOf(credential: WebhookCredential, payload: DiscordPayload): Priority {
  return payload.flags & SUPPRESS_NOTIFICATIONS ? 'low' : credential.priority_cap;
}

async function deliver(c: WebhookContext, credential: WebhookCredential, body: WebhookBody): Promise<Response> {
  const { payload } = body;
  const rendered = renderDiscordMessage(payload, credential.agent_name, listWebhookFiles(body.files));
  const priority = priorityOf(credential, payload);
  // Templates read the embeds as displayed, exactly as the activation backfill reads them back.
  const embeds = displayedEmbeds(rendered.richContent, rendered.title);
  const { matched, fresh: records } = await arrivalRecords(c.env.DB, credential.session_id, embeds,
    new Date().toISOString());
  const metadata: Record<string, unknown> = { content: rendered.content,
    ...webhookProvenance(credential.agent_id, credential.id) };
  metadata.rich_content = rendered.richContent;
  if (payload.threadName) metadata.webhook = { thread_name: payload.threadName };
  const suppressed = (payload.flags & SUPPRESS_NOTIFICATIONS) !== 0;
  // Every matched embed reads as a record, even a repeat that is not counted or stamped again.
  const channel = classifyChannel(payload.embeds, recordStamps(records), suppressed,
    matched.map((match) => match.embed));
  if (channel) metadata.channel = channel;
  const input: SendInput = {
    agentId: credential.agent_id, payload: {}, body: rendered.title, idempotencyKey: null,
    mode: 'async', priority, fileUrl: undefined, messageType: 'text',
    sessionId: credential.session_id, toAgent: null, options: undefined,
    metadata, clientMetadata: null, timeout: null,
    integration: true,
  };
  const inserted = await persistSend(c, input, TARGET, (id) =>
    recordStatements(c.env.DB, credential.session_id, id, records));
  if (inserted instanceof Response) return discordError(c, { ...INVALID_BODY, message: 'Message not stored' });
  const finished = await finishSend(c, input, TARGET, inserted);
  if (finished.status >= 400) return finished;
  if (payload.avatarUrl) {
    c.executionCtx.waitUntil(cacheSenderAvatar(c.env, credential.agent_id, payload.avatarUrl, c.req.url)
      .catch((error) => console.error('webhook avatar cache failed', error)));
  }
  await touch(c.env, credential, rendered.title);
  if (!isTruthy(c.req.query('wait'))) return c.body(null, 204);
  return c.json({ id: inserted.id, type: 0, channel_id: null, content: payload.content ?? '',
    embeds: [], attachments: [], timestamp: inserted.created_at, webhook_id: credential.id,
    author: { id: credential.id, username: credential.label, bot: true } });
}

function isTruthy(value: string | undefined): boolean {
  return value === 'true' || value === 'True' || value === '1';
}

/** Shows the latest alert on the integration's session; usage is stamped at most once a minute. */
async function touch(env: Env, credential: WebhookCredential, title: string): Promise<void> {
  const statements = [env.DB.prepare(`UPDATE sessions SET status_text = ?, last_seen_at = datetime('now')
    WHERE id = ? AND agent_id = ?`).bind(cutChars(title, 100), credential.session_id, credential.agent_id)];
  const last = credential.last_used_at ? Date.parse(`${credential.last_used_at}Z`) : 0;
  if (Date.now() - last > 60_000) {
    statements.push(env.DB.prepare(`UPDATE agent_webhooks SET last_used_at = datetime('now') WHERE id = ?`)
      .bind(credential.id));
  }
  await env.DB.batch(statements);
}

export default router;
