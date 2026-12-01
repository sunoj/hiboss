// Applies a channel's active templates to one message's displayed embeds and writes the records.
// Exports ActiveTemplate, RecordMatch, PlannedRecord, SortedRecords, ArrivalRecords, activeTemplates, loadActiveTemplates, matchRecords,
// recordStamps, planRecords, dropRepeats, arrivalRecords and recordStatements. Record inserts join the message's atomic batch and can
// never fail it: each inserts only while its template is still active, and a repeated identity inserts nothing.
import type { ChannelRecordStamp } from '../integrations/channel-class';
import type { DisplayedEmbed } from './displayed';
import { cutChars, extractRecord, type ExtractedRecord } from './extract';
import { parseSpec, type TemplateSpec } from './spec';

export interface ActiveTemplate { id: string; spec: TemplateSpec }
export interface RecordMatch { template: string; embed: number; record: ExtractedRecord }
/**
 * A match with its stored key; null until the message id is known (no identity: message id + embed).
 * `message` is set when the message is already stored (a rebuild), so its own stored record is recognised.
 */
export interface PlannedRecord extends RecordMatch { key: string | null; message?: string }
/** `fresh` records are inserted and stamped; `own` ones are already stored for the same message: stamped only. */
export interface SortedRecords { fresh: PlannedRecord[]; own: PlannedRecord[] }
/** Arrival: every match (each read embed is an event, not an alert) and the new records among them. */
export interface ArrivalRecords { matched: RecordMatch[]; fresh: PlannedRecord[] }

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

/**
 * One indexed read: the channel's active templates in creation order (at most 8 can be active). A failed
 * read (such as a table or column missing while a deploy waits for its migration) reads as no templates.
 */
export async function activeTemplates(db: D1Database, session: string): Promise<ActiveTemplate[]> {
  try {
    return await loadActiveTemplates(db, session);
  } catch (error) {
    console.warn('channel templates unavailable', error instanceof Error ? error.message : error);
    return [];
  }
}

/** The same read, failing loudly: a rebuild must not mistake an error for "no templates" and unstamp history. */
export async function loadActiveTemplates(db: D1Database, session: string): Promise<ActiveTemplate[]> {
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
      .map(([name, value]) => [name, cutChars(value, STAMP_VALUE_MAX)])),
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

/** Matches with their keys; one without identity is keyed at insert, from the new message id. */
export async function planRecords(matches: RecordMatch[]): Promise<PlannedRecord[]> {
  return Promise.all(matches.map(async (match) =>
    ({ ...match, key: match.record.identity === null ? null : await identityKey(match, '') })));
}

const PAIRS_PER_READ = 45; // two bound values each, under D1's 100 per statement

/** One indexed read per 45 identities, in one batch: stored identity → the message that holds it. */
async function storedOwners(db: D1Database, session: string, keyed: PlannedRecord[]): Promise<Map<string, string>> {
  const reads: D1PreparedStatement[] = [];
  for (let index = 0; index < keyed.length; index += PAIRS_PER_READ) {
    const chunk = keyed.slice(index, index + PAIRS_PER_READ);
    reads.push(db.prepare(`SELECT template_id, identity, message_id FROM channel_records WHERE session_id = ? AND (${
      chunk.map(() => '(template_id = ? AND identity = ?)').join(' OR ')})`)
      .bind(session, ...chunk.flatMap((item) => [item.template, item.key])));
  }
  const stored = reads.length
    ? await db.batch<{ template_id: string; identity: string; message_id: string }>(reads) : [];
  return new Map(stored.flatMap((result) => result.results)
    .map((row) => [`${row.template_id}\u001f${row.identity}`, row.message_id]));
}

/**
 * Sorts planned records (in order) so a repeated delivery is neither counted nor stamped again. A stored
 * identity is a repeat, unless it is stored for the planned record's own message: that one is stamped
 * (once) and not inserted again. An identity planned earlier in the list is a repeat too.
 */
export async function dropRepeats(db: D1Database, session: string, planned: PlannedRecord[]): Promise<SortedRecords> {
  const owners = await storedOwners(db, session, planned.filter((item) => item.key !== null));
  const sorted: SortedRecords = { fresh: [], own: [] };
  const claimed = new Set<string>();
  for (const item of planned) {
    if (item.key === null) { sorted.fresh.push(item); continue; }
    const id = `${item.template}\u001f${item.key}`;
    const owner = owners.get(id);
    if (owner !== undefined) {
      // Only the holder claims it: an earlier repeat from another message must not take the stamp.
      if (owner === item.message && !claimed.has(`own\u001f${id}`)) {
        sorted.own.push(item);
        claimed.add(`own\u001f${id}`);
      }
      continue;
    }
    if (!claimed.has(id)) sorted.fresh.push(item);
    claimed.add(id);
  }
  return sorted;
}

/** Arrival: the matches and the new records one message adds. Never throws, so a template problem never costs the message. */
export async function arrivalRecords(db: D1Database, session: string, embeds: DisplayedEmbed[],
  receivedAt: string): Promise<ArrivalRecords> {
  if (!embeds.length) return { matched: [], fresh: [] };
  let matched: ArrivalRecords['matched'] = [];
  try {
    const templates = await activeTemplates(db, session);
    if (!templates.length) return { matched: [], fresh: [] };
    matched = matchRecords(templates, embeds, receivedAt);
    return { matched, fresh: (await dropRepeats(db, session, await planRecords(matched))).fresh };
  } catch (error) {
    // What matched stays "read" even if the repeat lookup failed, so a coloured record is not an alert.
    console.warn('channel records skipped', error instanceof Error ? error.message : error);
    return { matched, fresh: [] };
  }
}

// The hour comes from the stored row (an embed timestamp counts only within 48 h of it). A new series name
// on a day that already admitted 24 counts under "Other"; admitted names live in channel_record_series.
// Nothing is inserted unless the template is still active, so a template deleted or disabled meanwhile
// costs this record, never the message's batch.
const INSERT_RECORD = `WITH placed AS (
    SELECT CASE WHEN abs(julianday(?1) - julianday(m.created_at)) <= 2.0 THEN strftime('%Y-%m-%dT%H', ?1)
      ELSE strftime('%Y-%m-%dT%H', m.created_at) END AS hour
    FROM messages m WHERE m.id = ?2)
  INSERT INTO channel_records (session_id, template_id, identity, message_id, hour, series, value_units)
  SELECT ?3, ?4, ?5, ?2, placed.hour, CASE
    WHEN EXISTS (SELECT 1 FROM channel_record_series s WHERE s.session_id = ?3 AND s.template_id = ?4
      AND s.day = substr(placed.hour, 1, 10) AND s.series = ?6)
    OR (SELECT COUNT(*) FROM channel_record_series s WHERE s.session_id = ?3 AND s.template_id = ?4
      AND s.day = substr(placed.hour, 1, 10)) < ${SERIES_PER_DAY}
    THEN ?6 ELSE '${OTHER_SERIES}' END, ?7
  FROM placed
  WHERE EXISTS (SELECT 1 FROM channel_templates t WHERE t.id = ?4 AND t.session_id = ?3 AND t.status = 'active')
  ON CONFLICT(session_id, template_id, identity) DO NOTHING`;

export async function recordStatements(db: D1Database, session: string, messageId: string,
  planned: PlannedRecord[]): Promise<D1PreparedStatement[]> {
  return Promise.all(planned.map(async (item) => db.prepare(INSERT_RECORD).bind(item.record.at, messageId, session,
    item.template, item.key ?? await identityKey(item, messageId), item.record.series, item.record.units)));
}
