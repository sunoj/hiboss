// Predecessor resolution for panel publication.
// Exports resolvePredecessor: an explicit supersedesPanelId, or the latest ended same-task panel.
// Dependencies: D1 panels table.

const ENDED_STATES = ['completed', 'failed', 'cancelled', 'lost'];

export interface PredecessorScope {
  readonly agentId: string;
  readonly targetBossId: string;
  readonly taskKey: string;
}

export type PredecessorResult = { ok: true; panelId: string | null } | { ok: false; message: string };

interface PredecessorRow {
  readonly target_boss_id: string;
  readonly lifecycle_json: string;
}

/** An explicit predecessor must be the agent's own ended panel for the same boss. */
async function explicitPredecessor(db: D1Database, scope: PredecessorScope, panelId: unknown): Promise<PredecessorResult> {
  if (typeof panelId !== 'string') return { ok: false, message: 'Invalid predecessor' };
  const row = await db.prepare('SELECT target_boss_id, lifecycle_json FROM panels WHERE panel_id = ? AND agent_id = ?')
    .bind(panelId, scope.agentId).first<PredecessorRow>();
  const ended = row !== null && ENDED_STATES.includes(JSON.parse(row.lifecycle_json).taskState);
  return row !== null && ended && row.target_boss_id === scope.targetBossId
    ? { ok: true, panelId }
    : { ok: false, message: 'Predecessor must be an ended panel for the same boss' };
}

/** The most recently created ended panel of the same task; a running or paused one is not linked. */
async function latestEndedExecution(db: D1Database, scope: PredecessorScope): Promise<string | null> {
  const placeholders = ENDED_STATES.map(() => '?').join(', ');
  const row = await db.prepare(`SELECT panel_id FROM panels
    WHERE agent_id = ? AND target_boss_id = ? AND task_key = ?
      AND json_extract(lifecycle_json, '$.taskState') IN (${placeholders})
    ORDER BY created_at DESC, panel_id DESC LIMIT 1`)
    .bind(scope.agentId, scope.targetBossId, scope.taskKey, ...ENDED_STATES).first<{ panel_id: string }>();
  return row?.panel_id ?? null;
}

export async function resolvePredecessor(db: D1Database, scope: PredecessorScope, explicit: unknown): Promise<PredecessorResult> {
  if (explicit !== undefined) return explicitPredecessor(db, scope, explicit);
  return { ok: true, panelId: await latestEndedExecution(db, scope) };
}
