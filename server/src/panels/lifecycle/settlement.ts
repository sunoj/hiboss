// Selects panels for server-authored endings and dispatches them to their owning room.
// The room serializes each candidate with producer activity before committing.

import type { Env } from '../../types';
import { panelTargetAccessSql } from '../access';
import type { LostReason } from './types';

interface Candidate { session_id?: string; panel_id: string; target_boss_id: string; reason: LostReason }

export const silentSession = `NOT EXISTS (SELECT 1 FROM sessions s WHERE s.id = panels.session_id
  AND s.agent_id = panels.agent_id AND s.last_seen_at >= datetime('now', '-1 day'))`;
export const blockingRequest = `EXISTS (SELECT 1 FROM interaction_requests r WHERE r.panel_id = panels.panel_id
  AND r.blocking = 1 AND r.state = 'open' AND (r.expires_at IS NULL OR r.expires_at > strftime('%Y-%m-%dT%H:%M:%fZ', 'now')))`;

async function dispatch(env: Env, query: D1PreparedStatement, sweep = false): Promise<void> {
  const { results } = await query.all<Candidate>();
  for (const row of results) {
    const reason = row.reason;
    try {
      if (!env.PANEL_ROOM) throw new Error('Missing PanelRoom');
      const room = env.PANEL_ROOM.get(env.PANEL_ROOM.idFromName(row.target_boss_id));
      const response = await room.fetch(new Request('https://panel-room.internal/__settle', {
        method: 'POST', body: JSON.stringify({ panelId: row.panel_id, reason, sweep, sessionId: row.session_id }),
      }));
      if (!response.ok) throw new Error('Settlement failed');
    } catch {
      console.error('Failed to settle panel', row.panel_id, reason);
    }
  }
}

export async function settleSession(env: Env, agent: string, session: string): Promise<void> {
  try {
    await dispatch(env, env.DB.prepare(`SELECT panel_id, session_id, target_boss_id, 'session_ended' AS reason FROM panels
      WHERE agent_id = ? AND session_id = ? AND json_extract(lifecycle_json, '$.taskState')
      IN ('running', 'paused')`).bind(agent, session));
  } catch {
    console.error('Failed to select ended session panels');
  }
}

export async function settleSilentPanels(env: Env): Promise<void> {
  const dayAgo = new Date(Date.now() - 86_400_000).toISOString();
  const ended = `((s.id IS NULL OR s.status = 'completed')
    AND json_extract(lifecycle_json, '$.lostAt') IS NULL)`;
  await dispatch(env, env.DB.prepare(`SELECT panels.panel_id, panels.target_boss_id,
    CASE WHEN ${ended} THEN 'session_ended' ELSE 'no_contact' END AS reason
    FROM panels LEFT JOIN sessions s ON s.id = panels.session_id AND s.agent_id = panels.agent_id
    WHERE json_extract(lifecycle_json, '$.taskState') IN ('running', 'paused')
    AND max(COALESCE(json_extract(lifecycle_json, '$.lastObservedAt'), ''),
      COALESCE(json_extract(lifecycle_json, '$.lastContactAt'), '')) < ?
    AND ${panelTargetAccessSql('panels')} AND (${ended} OR
      (json_extract(lifecycle_json, '$.taskState') = 'running' AND panels.created_at < ?
      AND (s.last_seen_at IS NULL OR s.last_seen_at < datetime('now', '-1 day'))
      AND NOT ${blockingRequest}))
    ORDER BY panels.created_at LIMIT 50`).bind(dayAgo, dayAgo), true);
}
