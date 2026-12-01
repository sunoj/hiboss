// Applies a channel's active templates to one message's displayed embeds and writes the records.
// Exports ActiveTemplate, RecordMatch, activeTemplates, matchRecords, recordStamps, recordStatements.
// Record inserts join the message's atomic batch; a repeated identity inserts nothing and counts once.
import type { ChannelRecordStamp } from '../integrations/channel-class';
import type { DisplayedEmbed } from './displayed';
import { extractRecord, type ExtractedRecord } from './extract';
import { parseSpec, type TemplateSpec } from './spec';

export interface ActiveTemplate { id: string; spec: TemplateSpec }
export interface RecordMatch { template: string; embed: number; record: ExtractedRecord }

export const SERIES_PER_DAY = 24;
export const OTHER_SERIES = 'Other';
const STAMP_VALUE_MAX = 120;
const STAMP_COLUMNS_MAX = 8;

/** Parses a stored spec; a row that no longer validates reads as no template. */
export function storedSpec(json: string): TemplateSpec | null {
  try {
    const parsed = parseSpec(JSON.parse(json));
    return 'spec' in parsed ? parsed.spec : null;
  } catch {
    return null;
  }
}

/** One indexed read: the channel's active templates in creation order (at most 8 can be active). */
export async function activeTemplates(db: D1Database, session: string): Promise<ActiveTemplate[]> {
  const { results } = await db.prepare(`SELECT id, spec FROM channel_templates
    WHERE session_id = ? AND status = 'active' ORDER BY created_at, id LIMIT 8`)
    .bind(session).all<{ id: string; spec: string }>();
  return results.flatMap((row) => {
    const spec = storedSpec(row.spec);
    return spec ? [{ id: row.id, spec }] : [];
  });
}

/** Per embed, the first template that reads it wins. */
export function matchRecords(templates: ActiveTemplate[], embeds: DisplayedEmbed[], receivedAt: string): RecordMatch[] {
  const matches: RecordMatch[] = [];
  embeds.forEach((embed, index) => {
    for (const template of templates) {
      const record = extractRecord(template.spec, embed, receivedAt);
      if (record) { matches.push({ template: template.id, embed: index, record }); break; }
    }
  });
  return matches;
}

/** The stamp's columns hold displayed values, each bounded, so the message metadata stays small. */
export function recordStamps(matches: RecordMatch[]): ChannelRecordStamp[] {
  return matches.map(({ template, embed, record }) => ({
    template, embed, units: record.units,
    columns: Object.fromEntries(Object.entries(record.columns).slice(0, STAMP_COLUMNS_MAX)
      .map(([name, value]) => [name, value.slice(0, STAMP_VALUE_MAX)])),
  }));
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}

/** The stored key: a digest, so a sender cannot grow the primary key. No identity: message id + embed. */
export function identityKey(match: RecordMatch, messageId: string): Promise<string> {
  return sha256(match.record.identity ?? `${messageId}\u001f${match.embed}`);
}

// A new series name on a day that already has 24 counts under "Other"; known names keep their row.
const INSERT_RECORD = `INSERT INTO channel_records
  (session_id, template_id, identity, message_id, hour, series, value_units)
  VALUES (?, ?, ?, ?, ?, CASE
    WHEN EXISTS (SELECT 1 FROM channel_record_hours WHERE session_id = ? AND template_id = ?
      AND hour BETWEEN ? AND ? AND series = ?)
    OR (SELECT COUNT(DISTINCT series) FROM channel_record_hours WHERE session_id = ? AND template_id = ?
      AND hour BETWEEN ? AND ? AND series <> '${OTHER_SERIES}') < ${SERIES_PER_DAY}
    THEN ? ELSE '${OTHER_SERIES}' END, ?)
  ON CONFLICT(session_id, template_id, identity) DO NOTHING`;

export async function recordStatements(db: D1Database, session: string, messageId: string,
  matches: RecordMatch[]): Promise<D1PreparedStatement[]> {
  return Promise.all(matches.map(async (match) => {
    const { hour, series, units } = match.record;
    const day = hour.slice(0, 10);
    const [first, last] = [`${day}T00`, `${day}T23`];
    return db.prepare(INSERT_RECORD).bind(session, match.template, await identityKey(match, messageId),
      messageId, hour, session, match.template, first, last, series,
      session, match.template, first, last, series, units);
  }));
}
