// Looks up the agent name included in message notifications.
// Reads the display name through the Worker D1 binding.
import type { Env } from '../types';

export async function fetchAgentName(env: Env, agentId: string): Promise<string | null> {
  const row = await env.DB
    .prepare('SELECT name FROM api_keys WHERE id = ?')
    .bind(agentId)
    .first<{ name: string }>();
  return row?.name ?? null;
}
