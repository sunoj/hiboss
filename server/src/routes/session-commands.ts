// Session command routes: an agent registers its list, a boss reads it and sends a signed command.
// Exports agentCommandsRouter (/api/sessions) and bossCommandsRouter (/api/boss).
// Depends on session-commands storage, boss command signatures and the message/event writer.

import { Hono, type Context } from 'hono';
import type { Env, MessageRow } from '../types';
import {
  apiAuth, bossAuth, getAgentId, getBossId, getBossName, getBossRole, getBossTokenId, getClientId,
} from '../middleware/auth';
import { stampAnsweredBy } from '../answered-by';
import { logAudit } from '../audit';
import { isIntegration } from '../integrations/credentials';
import { authenticateBossCommand } from '../message-security';
import { notifyAgentCallback } from '../notify';
import { commandsStatement, MAX_COMMAND_ARGS, parseCommands, readCommands } from '../session-commands';
import { createMessageId, insertMessageWithEvent } from '../session-events';
import { getAccessibleAgentIds } from './boss-api-access';
import { findDuplicate } from './boss-message-reply';
import { mapMessageRow } from './message-helpers';

type AppContext = Context<{ Bindings: Env }>;
interface CommandSession { id: string; agent_id: string; status: string }

const agent = new Hono<{ Bindings: Env }>();
agent.use('/:id/commands', apiAuth);
agent.get('/:id/commands', async (c) => {
  if (!await ownsSession(c)) return c.text('not found', 404);
  return c.json({ commands: await readCommands(c.env.DB, c.req.param('id')) });
});
agent.put('/:id/commands', async (c) => {
  if (!await ownsSession(c)) return c.text('not found', 404);
  const payload = await c.req.json<{ commands?: unknown } | null>().catch(() => null);
  const commands = parseCommands(payload?.commands);
  if (typeof commands === 'string') return c.text(commands, 400);
  await commandsStatement(c.env.DB, c.req.param('id'), commands).run();
  return c.json({ commands });
});

async function ownsSession(c: AppContext): Promise<boolean> {
  return await c.env.DB.prepare('SELECT 1 FROM sessions WHERE id = ? AND agent_id = ?')
    .bind(c.req.param('id'), getAgentId(c)).first() !== null;
}

const boss = new Hono<{ Bindings: Env }>();
boss.use('/sessions/:id/commands', bossAuth);
boss.get('/sessions/:id/commands', async (c) => {
  const session = await accessibleSession(c);
  if (!session) return c.text('not found', 404);
  // Nobody is left to run a command in a completed session.
  const commands = session.status === 'completed' ? [] : await readCommands(c.env.DB, session.id);
  return c.json({ commands });
});

boss.post('/sessions/:id/commands', async (c) => {
  if (getBossRole(c) === 'viewer') return c.text('viewer cannot send commands', 403);
  const session = await accessibleSession(c);
  if (!session) return c.text('not found', 404);
  if (await isIntegration(c.env, session.agent_id)) return c.text('a webhook integration does not read commands', 409);
  const input = await parseInvocation(c);
  if (typeof input === 'string') return c.text(input, 400);
  const bossId = getBossId(c);
  const authenticated = await authenticateBossCommand({
    env: c.env, bossId, bossName: getBossName(c), tokenId: getBossTokenId(c), sessionId: session.id, ...input,
  });
  if (!authenticated.ok) return c.text(authenticated.error, authenticated.status);
  const { body, idempotencyKey, provenance } = authenticated.value;
  // Before the availability checks: a retry must learn that its first attempt was stored.
  const duplicate = await findDuplicate(c.env, session.agent_id, idempotencyKey);
  if (duplicate) return repeated(c, duplicate, session.id, body);
  if (session.status === 'completed') return c.text('session_ended', 409);
  const command = (await readCommands(c.env.DB, session.id)).find(({ name }) => name === input.name);
  if (!command) return c.text('unknown_command', 409);
  if (command.input?.required && !input.args) return c.text(`/${command.name} needs an argument`, 400);
  const stamped = await stampAnsweredBy(c.env, bossId, getClientId(c), provenance);
  const metadata = { ...stamped, command: { name: input.name, args: input.args } };
  const inserted = await insertCommand(c.env, session, body, idempotencyKey, metadata);
  if (!inserted) {
    const winner = await findDuplicate(c.env, session.agent_id, idempotencyKey);
    return winner ? repeated(c, winner, session.id, body) : c.text('failed to persist', 500);
  }
  c.executionCtx.waitUntil(notifyAgentCallback(c.env, session.agent_id, inserted));
  c.executionCtx.waitUntil(logAudit(c.env, 'boss', bossId, 'session.command', 'session', session.id, input.name));
  return c.json(mapMessageRow(inserted), 201);
});

async function accessibleSession(c: AppContext): Promise<CommandSession | null> {
  const agents = await getAccessibleAgentIds(c.env, getBossId(c), getBossRole(c));
  const session = await c.env.DB.prepare('SELECT id, agent_id, status FROM sessions WHERE id = ?')
    .bind(c.req.param('id')).first<CommandSession>();
  return session && agents.includes(session.agent_id) ? session : null;
}

async function parseInvocation(c: AppContext): Promise<{ name: string; args: string; signedMessage: unknown } | string> {
  const payload = await c.req.json<Record<string, unknown> | null>().catch(() => null);
  const name = payload?.name;
  const args = payload?.args ?? '';
  if (typeof name !== 'string' || !name) return 'name is required';
  if (typeof args !== 'string' || args !== args.trim()) return 'args must be a trimmed string';
  if ([...args].length > MAX_COMMAND_ARGS) return `args holds at most ${MAX_COMMAND_ARGS} characters`;
  return { name, args, signedMessage: payload?.signed_message };
}

/** The same signed id returns its stored message; reusing the id for another command is refused. */
function repeated(c: AppContext, stored: MessageRow, sessionId: string, body: string): Response {
  if (stored.target_session_id !== sessionId || stored.body !== body) {
    return c.text('signed message id already used', 409);
  }
  return c.json(mapMessageRow(stored));
}

/** Null when a concurrent retry stored the same signed id first. */
function insertCommand(env: Env, session: CommandSession, body: string, key: string,
  metadata: Record<string, unknown>): Promise<MessageRow | null> {
  return insertMessageWithEvent(env,
    `INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority,
       target_session_id, idempotency_key, metadata)
     VALUES (?, ?, 'boss_to_agent', 'async', 'api', ?, 'sent', 'normal', ?, ?, ?)
     ON CONFLICT DO NOTHING RETURNING *`,
    [createMessageId(), session.agent_id, body, session.id, key, JSON.stringify(metadata)], session.id);
}

export const agentCommandsRouter = agent;
export const bossCommandsRouter = boss;
