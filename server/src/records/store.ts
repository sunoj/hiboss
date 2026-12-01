// Channel template rows: list, read, create, update and delete, with the per-channel limits.
// Exports TemplateRow, TemplateStatus, TemplateSource, the limits and the row functions; D1 only.
// The active limit is checked in the same statement that activates, so two boss writes cannot pass it.
import type { TemplateSpec } from './spec';

export type TemplateStatus = 'proposed' | 'active' | 'disabled';
export type TemplateSource = 'ai' | 'boss' | 'agent';
export const TEMPLATE_STATUSES: TemplateStatus[] = ['proposed', 'active', 'disabled'];
export const MAX_ACTIVE = 8;
/** Every row a channel can hold, proposed and disabled included, so a channel's templates stay bounded. */
export const MAX_TEMPLATES = 32;

export interface TemplateRow {
  id: string;
  session_id: string;
  name: string;
  spec: string;
  status: TemplateStatus;
  source: TemplateSource;
  created_at: string;
  updated_at: string;
}

const COLUMNS = 'id, session_id, name, spec, status, source, created_at, updated_at';
const NOW = "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')";

export async function listTemplates(db: D1Database, session: string): Promise<TemplateRow[]> {
  const { results } = await db.prepare(`SELECT ${COLUMNS} FROM channel_templates WHERE session_id = ?
    ORDER BY created_at, id LIMIT ${MAX_TEMPLATES}`).bind(session).all<TemplateRow>();
  return results;
}

export async function getTemplate(db: D1Database, session: string, id: string): Promise<TemplateRow | null> {
  return db.prepare(`SELECT ${COLUMNS} FROM channel_templates WHERE id = ? AND session_id = ?`)
    .bind(id, session).first<TemplateRow>();
}

/** Null when the channel already holds MAX_TEMPLATES rows. New rows are always proposed. */
export async function createTemplate(db: D1Database, session: string, spec: TemplateSpec,
  source: TemplateSource): Promise<TemplateRow | null> {
  return db.prepare(`INSERT INTO channel_templates (id, session_id, name, spec, status, source)
    SELECT ?, ?, ?, ?, 'proposed', ? WHERE (SELECT COUNT(*) FROM channel_templates WHERE session_id = ?) < ?
    RETURNING ${COLUMNS}`)
    .bind(crypto.randomUUID(), session, spec.name, JSON.stringify(spec), source, session, MAX_TEMPLATES)
    .first<TemplateRow>();
}

/** An agent's spec replaces its own proposed template of the same name, or becomes a new one. */
export async function upsertAgentTemplate(db: D1Database, session: string, spec: TemplateSpec): Promise<TemplateRow | null> {
  const replaced = await db.prepare(`UPDATE channel_templates SET name = ?, spec = ?, updated_at = ${NOW}
    WHERE id = (SELECT id FROM channel_templates WHERE session_id = ? AND source = 'agent'
      AND status = 'proposed' AND lower(name) = lower(?) ORDER BY created_at LIMIT 1)
    RETURNING ${COLUMNS}`).bind(spec.name, JSON.stringify(spec), session, spec.name).first<TemplateRow>();
  return replaced ?? createTemplate(db, session, spec, 'agent');
}

/**
 * Writes the new spec and status. Null when the row is gone, when `expected` is set and the row's
 * updated_at differs (the boss confirmed another version), or when activating would make more than
 * MAX_ACTIVE active templates in the channel. With `specChanged`, every record the old spec made is
 * dropped in the same transaction, and only if the update happened.
 */
export async function updateTemplate(db: D1Database, row: TemplateRow, spec: TemplateSpec,
  status: TemplateStatus, expected: string | null, specChanged: boolean): Promise<TemplateRow | null> {
  const json = JSON.stringify(spec);
  const update = db.prepare(`UPDATE channel_templates SET name = ?, spec = ?, status = ?, updated_at = ${NOW}
    WHERE id = ? AND session_id = ? AND (? IS NULL OR updated_at = ?) AND (? <> 'active' OR (SELECT COUNT(*)
      FROM channel_templates WHERE session_id = ? AND status = 'active' AND id <> ?) < ?)
    RETURNING ${COLUMNS}`)
    .bind(spec.name, json, status, row.id, row.session_id, expected, expected, status, row.session_id, row.id, MAX_ACTIVE);
  const drop = specChanged ? deleteRecordStatements(db, row.session_id, row.id, json) : [];
  const [updated] = await db.batch<TemplateRow>([update, ...drop]);
  return updated.results[0] ?? null;
}

/**
 * The template's records, hourly totals and admitted series; the caller batches them with what comes next.
 * With `ifSpec`, only while the row holds that spec (the update before it in the batch happened).
 */
export function deleteRecordStatements(db: D1Database, session: string, id: string,
  ifSpec: string | null = null): D1PreparedStatement[] {
  const guard = ifSpec === null ? '' : ' AND EXISTS (SELECT 1 FROM channel_templates WHERE id = ?2 AND spec = ?3)';
  return ['channel_record_hours', 'channel_record_series', 'channel_records'].map((table) =>
    db.prepare(`DELETE FROM ${table} WHERE session_id = ?1 AND template_id = ?2${guard}`)
      .bind(session, id, ...(ifSpec === null ? [] : [ifSpec])));
}

export async function deleteTemplate(db: D1Database, session: string, id: string): Promise<void> {
  await db.batch([...deleteRecordStatements(db, session, id),
    db.prepare('DELETE FROM channel_templates WHERE id = ? AND session_id = ?').bind(id, session)]);
}
