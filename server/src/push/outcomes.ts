// Durable per-device push outcomes for message alerts, so a missed notification is traceable.
// Exports recordPushOutcome, readPushOutcomes and sweepPushOutcomes.
// Depends on D1 only; callers pass reasons already redacted of device credentials.
import type { Env } from '../types';

export interface PushOutcomeInput {
  messageId: string;
  bossId: string;
  device: string | null;
  environment: string;
  transport: string;
  ok: boolean;
  reason: string | null;
  pruned: boolean;
}

export interface PushOutcome {
  device: string | null;
  environment: string;
  transport: string;
  ok: boolean;
  reason: string | null;
  pruned: boolean;
  at: string;
}

interface PushOutcomeRow {
  device: string | null;
  environment: string;
  transport: string;
  ok: number;
  reason: string | null;
  pruned: number;
  created_at: string;
}

/** Best effort: a failed write never changes whether the push itself succeeded. */
export async function recordPushOutcome(env: Env, input: PushOutcomeInput): Promise<void> {
  try {
    await env.DB.prepare(`INSERT INTO push_outcomes (message_id, boss_id, device, environment, transport, ok, reason, pruned)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
      .bind(input.messageId, input.bossId, input.device, input.environment, input.transport,
        input.ok ? 1 : 0, input.reason, input.pruned ? 1 : 0)
      .run();
  } catch {
    console.warn('Push outcome not recorded');
  }
}

/** The newest 50 outcomes, oldest first. */
export async function readPushOutcomes(env: Env, messageId: string): Promise<PushOutcome[]> {
  const rows = await env.DB.prepare(`SELECT device, environment, transport, ok, reason, pruned, created_at
    FROM push_outcomes WHERE message_id = ? ORDER BY created_at DESC, rowid DESC LIMIT 50`)
    .bind(messageId)
    .all<PushOutcomeRow>();
  return (rows.results ?? []).reverse().map((row) => ({ device: row.device, environment: row.environment,
    transport: row.transport, ok: row.ok === 1, reason: row.reason, pruned: row.pruned === 1, at: row.created_at }));
}

/** The first 8 hex digits of an APNs token; a relay handle or other token is not identified. */
export function devicePrefix(token: string): string | null {
  return /^[0-9a-fA-F]{32,}$/.test(token) ? token.slice(0, 8).toLowerCase() : null;
}

export async function sweepPushOutcomes(env: Env, now: string): Promise<void> {
  await env.DB.prepare("DELETE FROM push_outcomes WHERE created_at < datetime(?, '-30 days')").bind(now).run();
}
