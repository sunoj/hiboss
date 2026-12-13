// Reads request heads, immutable revisions, and recoverable answer delivery records.
// Exports scoped request queries and response builders; no writes or synthetic answers.
// Dependencies: D1, panel access checks, and request domain contracts.

import { panelTargetAccessSql } from '../access';
import { authorize, readRecord } from '../lifecycle/repository';
import { PanelFault } from '../lifecycle/types';
import type { Questionnaire, RequestRow, SubmissionRow } from './types';

export async function requestRow(db: D1Database, id: string, identity: string, role: 'producer' | 'subscriber'): Promise<RequestRow> {
  const row = await db.prepare('SELECT * FROM interaction_requests WHERE request_id = ?').bind(id).first<RequestRow>();
  if (!row) throw new PanelFault('not_found', 404);
  await authorize(db, await readRecord(db, row.panel_id), identity, role);
  return row;
}
export async function requireTargetBoss(db: D1Database, row: RequestRow, bossId: string): Promise<void> {
  const target = await db.prepare('SELECT 1 FROM panels WHERE panel_id = ? AND target_boss_id = ?').bind(row.panel_id, bossId).first();
  if (!target) throw new PanelFault('permission_denied', 403, 'only the panel target boss can answer this questionnaire');
}
export async function definition(db: D1Database, row: RequestRow, revision = row.revision): Promise<Questionnaire> {
  const result = await db.prepare('SELECT definition_json FROM interaction_revisions WHERE request_id = ? AND revision = ?').bind(row.request_id, revision).first<{ definition_json: string }>();
  if (!result) throw new PanelFault('not_found', 404);
  return JSON.parse(result.definition_json) as Questionnaire;
}
export function requireOpen(row: RequestRow, revision = row.revision): void {
  if (row.state !== 'open') throw new PanelFault('request_resolved');
  if (row.revision !== revision) throw new PanelFault('revision_conflict');
  if (row.expires_at && Date.parse(row.expires_at) <= Date.now()) throw new PanelFault('request_expired');
}
export async function submissionRow(db: D1Database, id: string): Promise<SubmissionRow | null> {
  return db.prepare('SELECT s.*, d.acknowledged_at FROM interaction_submissions s JOIN interaction_deliveries d USING (submission_id) WHERE s.submission_id = ?').bind(id).first<SubmissionRow>();
}
export function submissionResponse(row: Receipt): Record<string, unknown> {
  return { submissionId: row.submission_id, requestId: row.request_id, requestRevision: row.revision, bossId: row.boss_id,
    answers: JSON.parse(row.answers_json) as unknown, provenance: JSON.parse(row.provenance_json) as unknown,
    acceptedAt: row.accepted_at, delivery: row.acknowledged_at ? 'delivered' : 'pending' };
}
type Receipt = Omit<SubmissionRow, 'payload_hash'>;

function response(row: RequestRow, revision: number, form: Questionnaire, submitted: Receipt | null) {
  const expired = row.state === 'open' && row.expires_at && Date.parse(row.expires_at) <= Date.now();
  return {
    requestId: row.request_id, panelId: row.panel_id, requestRevision: row.revision,
    definitionRevision: revision, state: expired ? 'expired' : row.state, expiresAt: row.expires_at,
    withdrawalReason: row.withdrawal_reason, createdAt: row.created_at, definition: form,
    submission: submitted ? submissionResponse(submitted) : null,
  };
}

export async function requestResponse(db: D1Database, row: RequestRow, revision = row.revision) {
  const submitted = row.submission_id ? await submissionRow(db, row.submission_id) : null;
  return response(row, revision, await definition(db, row, revision), submitted);
}

type ListedRequest = RequestRow & { definition_json: string | null } & (
  | { receipt_id: null }
  | (Omit<Receipt, 'submission_id' | 'revision'> & { receipt_id: string; answer_revision: number })
);

// Authorization precedes this read. Keep unresolved rows and require a delivery for every receipt.
export async function listRequests(db: D1Database, panelId: string) {
  const rows = await db.prepare(`SELECT r.*, v.definition_json, s.submission_id AS receipt_id,
      s.revision AS answer_revision, s.boss_id, s.answers_json, s.provenance_json, s.accepted_at,
      d.acknowledged_at
    FROM interaction_requests r
    LEFT JOIN interaction_revisions v ON v.request_id = r.request_id AND v.revision = r.revision
    LEFT JOIN interaction_deliveries d ON d.submission_id = r.submission_id
    LEFT JOIN interaction_submissions s ON s.submission_id = d.submission_id AND s.request_id = r.request_id
    WHERE r.panel_id = ? ORDER BY r.created_at, r.request_id`).bind(panelId).all<ListedRequest>();
  const requests = rows.results.map(row => {
    if (row.definition_json === null) throw new PanelFault('not_found', 404);
    const submitted = row.receipt_id ? {
      ...row, submission_id: row.receipt_id, revision: row.answer_revision,
    } : null;
    return response(row, row.revision, JSON.parse(row.definition_json) as Questionnaire, submitted);
  });
  const needsInput = rows.results.some((row, index) =>
    row.blocking === 1 && requests[index].state === 'open');
  return { requests, needsInput };
}

// Every mutation rechecks current panel access and task state inside its D1 statement.
export const ACTIVE_PANEL = `SELECT 1 FROM panels p WHERE p.panel_id = interaction_requests.panel_id
  AND json_extract(p.lifecycle_json, '$.taskState') IN ('running', 'paused')
  AND ${panelTargetAccessSql('p')}`;
