// Authenticates a boss's session command; unlike a reply, it has no unsigned form.
// Exports authenticateBossCommand; the signature binds the boss, session, command name and arguments.
// Depends on the shared signed-payload checks in boss-message and the provenance builders.

import type { Env } from '../types';
import { commandBody } from '../session-commands';
import { findSigningKey, verifySignedPayload } from './boss-message';
import { isFresh } from './jws';
import { signedApiMetadata } from './provenance';
import type { AuthenticatedBossMessage } from './types';

export interface CommandAuthenticationInput {
  readonly env: Env;
  readonly bossId: string;
  readonly bossName: string;
  readonly tokenId: string;
  readonly sessionId: string;
  readonly name: string;
  readonly args: string;
  readonly signedMessage: unknown;
}

export type CommandAuthResult =
  | { readonly ok: true; readonly value: AuthenticatedBossMessage & { readonly idempotencyKey: string } }
  | { readonly ok: false; readonly status: 401 | 403; readonly error: string };

export async function authenticateBossCommand(input: CommandAuthenticationInput): Promise<CommandAuthResult> {
  const key = await findSigningKey(input.env, input.tokenId);
  if (!key) return { ok: false, status: 403, error: 'a session command needs a client with a signing key' };
  if (key.boss_id !== input.bossId) return unauthorized('signing key identity mismatch');
  if (typeof input.signedMessage !== 'string' || !input.signedMessage) return unauthorized('signed message required');
  const payload = await verifySignedPayload(input.signedMessage, key);
  if (!payload || payload.action.kind !== 'command') return unauthorized('invalid signed message');
  const body = commandBody(input.name, input.args);
  const matches = payload.boss_id === input.bossId
    && payload.action.session_id === input.sessionId
    && payload.action.name === input.name
    && payload.action.args === input.args
    && payload.body === body;
  if (!matches) return unauthorized('signed message does not match request');
  if (!isFresh(payload.issued_at)) return unauthorized('stale signed message');
  return {
    ok: true,
    value: {
      body,
      idempotencyKey: `sig:${key.id}:${payload.message_id}`,
      provenance: signedApiMetadata(
        { id: input.bossId, name: input.bossName }, input.tokenId, key, input.signedMessage,
      ),
    },
  };
}

function unauthorized(error: string): CommandAuthResult {
  return { ok: false, status: 401, error };
}
