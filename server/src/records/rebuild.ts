// Rebuilds a channel's last 24 hours after its templates change (activation, a new spec, disabling or
// deleting): per channel, first match across every active template, exactly as arrival applies them.
// Exports rebuildWindow, stampFor and the window limits; reads at most 500 messages.
// Re-runnable: it first clears the window (up to the newest message read) for every active template (and
// the changed one), then reinserts.
// Each message's record inserts and its restamp commit in the same batch; records older than the window,
// and messages older than the window, are left as they are.
import { classifyChannel, type ChannelClass } from '../integrations/channel-class';
import { recentMessages, type ChannelRef, type StoredMessage } from './history';
import {
  dropRepeats, loadActiveTemplates, matchRecords, OTHER_SERIES, planRecords, recordStamps, recordStatements,
  type ActiveTemplate, type PlannedRecord, type RecordMatch,
} from './ingest';

export const BACKFILL_HOURS = 24;
export const BACKFILL_MESSAGES = 500;
const BATCH = 50;
const HOUR = 3_600_000;

/**
 * The rebuilt window: records from `hour` on, of messages at or after (`createdAt`, `rowid`) and at or
 * before the newest message read (`newestAt`, `newestRowid`; '' and -1 when none was read, so none is).
 */
interface Window { hour: string; day: string; createdAt: string; rowid: number; newestAt: string; newestRowid: number }

function parseStamp(json: string | null): Record<string, unknown> | null {
  if (!json) return null;
  try {
    const value: unknown = JSON.parse(json);
    return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : null;
  } catch {
    return null;
  }
}

/**
 * The stamp the message should carry now, or undefined to leave it alone. Only a message that has or had
 * records changes: alert and status stamps written at arrival without records stay as they are.
 * `matched` is every embed a template read (a repeat included); `stamped` the records the message holds.
 */
export function stampFor(message: StoredMessage, matched: RecordMatch[],
  stamped: RecordMatch[] = matched): ChannelClass | null | undefined {
  const previous = parseStamp(message.channel);
  if (!matched.length && previous?.kind !== 'record' && !Array.isArray(previous?.records)) return undefined;
  return classifyChannel(message.embeds, recordStamps(stamped), previous?.suppressed === true,
    matched.map((match) => match.embed));
}

function restamp(db: D1Database, id: string, stamp: ChannelClass | null): D1PreparedStatement {
  return stamp
    ? db.prepare(`UPDATE messages SET metadata = json_set(metadata, '$.channel', json(?)) WHERE id = ?`)
      .bind(JSON.stringify(stamp), id)
    : db.prepare(`UPDATE messages SET metadata = json_remove(metadata, '$.channel') WHERE id = ?`).bind(id);
}

/**
 * Per template: the window's records of reprocessed messages, then hourly totals and admitted series
 * recomputed from the records that remain (older hours, and messages outside the window).
 */
function clearStatements(db: D1Database, session: string, template: string, window: Window): D1PreparedStatement[] {
  const scope = 'template_id = ?1 AND session_id = ?2';
  return [
    db.prepare(`DELETE FROM channel_records WHERE ${scope} AND hour >= ?3 AND NOT EXISTS (SELECT 1 FROM messages m
      WHERE m.id = channel_records.message_id AND (m.created_at < ?4 OR (m.created_at = ?4 AND m.rowid < ?5)
        OR m.created_at > ?6 OR (m.created_at = ?6 AND m.rowid > ?7)))`)
      .bind(template, session, window.hour, window.createdAt, window.rowid, window.newestAt, window.newestRowid),
    db.prepare(`DELETE FROM channel_record_hours WHERE ${scope} AND hour >= ?3`).bind(template, session, window.hour),
    db.prepare(`INSERT INTO channel_record_hours (session_id, template_id, hour, series, events, valued, value_units)
      SELECT ?2, ?1, hour, series, COUNT(*), COUNT(value_units), COALESCE(SUM(value_units), 0)
      FROM channel_records WHERE ${scope} AND hour >= ?3 GROUP BY hour, series`).bind(template, session, window.hour),
    db.prepare(`DELETE FROM channel_record_series WHERE ${scope} AND day >= ?3`).bind(template, session, window.day),
    db.prepare(`INSERT OR IGNORE INTO channel_record_series (session_id, template_id, day, series)
      SELECT DISTINCT ?2, ?1, substr(hour, 1, 10), series FROM channel_records
      WHERE ${scope} AND hour >= ?3 AND series <> '${OTHER_SERIES}'`).bind(template, session, `${window.day}T00`),
  ];
}

/** Window start on an hour boundary; when the read hit its limit, the oldest message read bounds it. */
function windowOf(start: string, messages: StoredMessage[]): Window {
  const oldest = messages.length === BACKFILL_MESSAGES ? messages[messages.length - 1].position : undefined;
  const newest = messages[0]?.position;
  return { hour: start.slice(0, 13), day: start.slice(0, 10),
    createdAt: oldest?.createdAt ?? start.slice(0, 19).replace('T', ' '), rowid: oldest?.rowid ?? 0,
    newestAt: newest?.createdAt ?? '', newestRowid: newest?.rowid ?? -1 };
}

/**
 * Oldest first; a repeated identity (stored before the window, or earlier in it) is neither counted nor
 * stamped. A record the message itself still holds (kept because its hour is before the window) is stamped.
 */
async function messageGroups(db: D1Database, channel: ChannelRef, messages: StoredMessage[],
  templates: ActiveTemplate[]): Promise<D1PreparedStatement[][]> {
  const planned = await Promise.all(messages.map(async (message) =>
    (await planRecords(matchRecords(templates, message.embeds, message.receivedAt)))
      .map((item): PlannedRecord => ({ ...item, message: message.id }))));
  const sorted = await dropRepeats(db, channel.session, planned.flat());
  const fresh = new Set(sorted.fresh);
  const stamped = new Set([...sorted.fresh, ...sorted.own]);
  const groups: D1PreparedStatement[][] = [];
  for (const [index, message] of messages.entries()) {
    const stamp = stampFor(message, planned[index], planned[index].filter((item) => stamped.has(item)));
    if (stamp === undefined) continue;
    const statements = await recordStatements(db, channel.session, message.id,
      planned[index].filter((item) => fresh.has(item)));
    const unchanged = JSON.stringify(stamp) === JSON.stringify(parseStamp(message.channel));
    groups.push(unchanged ? statements : [...statements, restamp(db, message.id, stamp)]);
  }
  return groups;
}

/** Batches of about BATCH statements that never split one message's statements. */
async function runGroups(db: D1Database, groups: D1PreparedStatement[][]): Promise<void> {
  let batch: D1PreparedStatement[] = [];
  for (const group of groups) {
    if (batch.length && batch.length + group.length > BATCH) {
      await db.batch(batch);
      batch = [];
    }
    batch.push(...group);
  }
  if (batch.length) await db.batch(batch);
}

/** `changed` is a template leaving the active set (disabled), whose window is cleared too. Returns messages read. */
export async function rebuildWindow(db: D1Database, channel: ChannelRef, changed: string | null = null,
  now = Date.now()): Promise<number> {
  const start = new Date(Math.floor((now - BACKFILL_HOURS * HOUR) / HOUR) * HOUR).toISOString();
  const [templates, messages] = await Promise.all([loadActiveTemplates(db, channel.session),
    recentMessages(db, channel, BACKFILL_MESSAGES, start.slice(0, 19).replace('T', ' '))]);
  const window = windowOf(start, messages);
  // The clear is bounded by the newest message read, not run before the read: the window's oldest bound
  // depends on what the read returns (its 500-message cap), and a message arriving after the read keeps
  // the record its arrival wrote, which the recomputed hourly totals then count.
  const cleared = new Set([...templates.map((template) => template.id), ...(changed ? [changed] : [])]);
  if (cleared.size) await db.batch([...cleared].flatMap((id) => clearStatements(db, channel.session, id, window)));
  await runGroups(db, await messageGroups(db, channel, messages.reverse(), templates));
  return messages.length;
}
