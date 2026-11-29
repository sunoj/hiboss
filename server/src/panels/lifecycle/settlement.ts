// Selects panels for server-authored endings and dispatches them to their owning room.
// The room serializes each candidate with producer activity before committing.

import type { Env } from '../../types';
import type { LostReason } from './types';

interface Candidate { panel_id: string; target_boss_id: string }

export const silentSession = `NOT EXISTS (SELECT 1 FROM sessions s WHERE s.id = panels.session_id
  AND s.agent_id = panels.agent_id AND julianday(s.last_seen_at) >= julianday('now', '-1 day'))`;
export const blockingRequest = `EXISTS (SELECT 1 FROM interaction_requests r WHERE r.panel_id = panels.panel_id
  AND r.blocking = 1 AND r.state = 'open' AND (r.expires_at IS NULL OR julianday(r.expires_at) > julianday('now')))`;

async function dispatch(env: Env, query: D1PreparedStatement, reason: LostReason): Promise<void> {
  const { results } = await query.all<Candidate>();
  for (const row of results) {
    try {
      if (!env.PANEL_ROOM) throw new Error('Missing PanelRoom');
      const room = env.PANEL_ROOM.get(env.PANEL_ROOM.idFromName(row.target_boss_id));
      const response = await room.fetch(new Request('https://panel-room.internal/__settle', {
        method: 'POST', body: JSON.stringify({ panelId: row.panel_id, reason }),
      }));
      if (!response.ok) throw new Error('Settlement failed');
    } catch {
      console.error('Failed to settle panel', row.panel_id, reason);
    }
  }
}

export async function settleSession(env: Env, agent: string, session: string): Promise<void> {
  try {
    await dispatch(env, env.DB.prepare(`SELECT panel_id, target_boss_id FROM panels
      WHERE agent_id = ? AND session_id = ? AND json_extract(lifecycle_json, '$.taskState')
      IN ('running', 'paused')`).bind(agent, session), 'session_ended');
  } catch {
    console.error('Failed to select ended session panels');
  }
}

export async function settleSilentPanels(env: Env): Promise<void> {
  await dispatch(env, env.DB.prepare(`SELECT panel_id, target_boss_id FROM panels
    WHERE json_extract(lifecycle_json, '$.taskState') = 'running'
    AND julianday(created_at) < julianday('now', '-1 day')
    AND ${silentSession} AND NOT ${blockingRequest} ORDER BY random() LIMIT 50`), 'no_contact');
}
