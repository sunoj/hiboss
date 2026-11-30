// Each agent's distinct project slugs, read with one index seek per project instead of a scan of
// every session (an agent can hold tens of thousands of sessions in a handful of projects).
// Exports agentProjectSlugs; depends on D1 and idx_sessions_agent_project (migration 0078).
import type { Env } from '../types';

const LOOSE_SCAN_SQL = `WITH RECURSIVE agents(id) AS (SELECT value FROM json_each(?)),
  seen(agent_id, project_id) AS (
    SELECT a.id, (SELECT s.project_id FROM sessions s INDEXED BY idx_sessions_agent_project WHERE s.agent_id = a.id AND s.project_id IS NOT NULL
      ORDER BY s.project_id LIMIT 1) FROM agents a
    UNION ALL
    SELECT seen.agent_id, (SELECT s.project_id FROM sessions s INDEXED BY idx_sessions_agent_project WHERE s.agent_id = seen.agent_id
      AND s.project_id IS NOT NULL AND s.project_id > seen.project_id ORDER BY s.project_id LIMIT 1)
    FROM seen WHERE seen.project_id IS NOT NULL)
  SELECT seen.agent_id, p.slug FROM seen JOIN projects p ON p.id = seen.project_id`;

/** Sorted slugs per agent id; an agent without project sessions maps to an empty list. */
export async function agentProjectSlugs(env: Env, agentIds: string[]): Promise<Map<string, string[]>> {
  const slugs = new Map(agentIds.map(id => [id, [] as string[]]));
  const rows = await env.DB.prepare(LOOSE_SCAN_SQL).bind(JSON.stringify(agentIds))
    .all<{ agent_id: string; slug: string }>();
  for (const row of rows.results) slugs.get(row.agent_id)?.push(row.slug);
  for (const list of slugs.values()) list.sort();
  return slugs;
}
