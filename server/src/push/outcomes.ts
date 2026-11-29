// Durable per-device push outcomes for message alerts, so a missed notification is traceable.
// Exports recordPushOutcome, readPushOutcomes and sweepPushOutcomes.
// Depends on D1 only; callers pass reasons already redacted of device credentials.
import type { Env } from '../types';

export interface PushOutcomeInput {
  messageId: string;
  bossId: string;
  environment: string;
  transport: string;
  ok: boolean;
  reason: string | null;
  pruned: boolean;
}

export interface PushOutcome {
  environment: string;
  transport: string;
  ok: boolean;
  reason: string | null;
  pruned: boolean;
  at: string;
}

interface PushOutcomeRow {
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
    await env.DB.prepare(`INSERT INTO push_outcomes (message_id, boss_id, environment, transport, ok, reason, pruned)
      VALUES (?, ?, ?, ?, ?, ?, ?)`)
      .bind(input.messageId, input.bossId, input.environment, input.transport,
        input.ok ? 1 : 0, input.reason, input.pruned ? 1 : 0)
      .run();
  } catch {
    console.warn('Push outcome not recorded');
  }
}

export async function readPushOutcomes(env: Env, messageId: string): Promise<PushOutcome[]> {
  const rows = await env.DB.prepare(`SELECT environment, transport, ok, reason, pruned, created_at
    FROM push_outcomes WHERE message_id = ? ORDER BY created_at, rowid LIMIT 50`)
    .bind(messageId)
    .all<PushOutcomeRow>();
  return (rows.results ?? []).map((row) => ({ environment: row.environment, transport: row.transport,
    ok: row.ok === 1, reason: row.reason, pruned: row.pruned === 1, at: row.created_at }));
}

export async function sweepPushOutcomes(env: Env, now: string): Promise<void> {
  await env.DB.prepare("DELETE FROM push_outcomes WHERE created_at < datetime(?, '-30 days')").bind(now).run();
}
