// Rebuilds a channel's last 24 hours after its active templates change (activation, a new spec,
// disabling or deleting): records for every active template and a fresh metadata.channel stamp.
// Exports rebuildWindow and stampFor; reads at most 500 messages, the same way arrival reads one.
import { classifyChannel, type ChannelClass } from '../integrations/channel-class';
import { recentMessages, type ChannelRef, type StoredMessage } from './history';
import { activeTemplates, matchRecords, recordStamps, recordStatements, type ActiveTemplate,
  type RecordMatch } from './ingest';

export const BACKFILL_HOURS = 24;
export const BACKFILL_MESSAGES = 500;
const BATCH = 50;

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
 * The stamp the message should carry now, or undefined to leave it alone. Only a message that is or
 * was a record changes: alert and status stamps written at arrival stay as they are.
 */
export function stampFor(message: StoredMessage, templates: ActiveTemplate[]):
  { stamp: ChannelClass | null; matches: RecordMatch[] } | undefined {
  const previous = parseStamp(message.channel);
  const matches = matchRecords(templates, message.embeds, message.receivedAt);
  if (!matches.length && previous?.kind !== 'record') return undefined;
  const stamp = classifyChannel(message.embeds, recordStamps(matches), previous?.suppressed === true);
  return { stamp, matches };
}

function restamp(db: D1Database, id: string, stamp: ChannelClass | null): D1PreparedStatement {
  return stamp
    ? db.prepare(`UPDATE messages SET metadata = json_set(metadata, '$.channel', json(?)) WHERE id = ?`)
      .bind(JSON.stringify(stamp), id)
    : db.prepare(`UPDATE messages SET metadata = json_remove(metadata, '$.channel') WHERE id = ?`).bind(id);
}

async function messageStatements(db: D1Database, channel: ChannelRef, message: StoredMessage,
  templates: ActiveTemplate[]): Promise<D1PreparedStatement[]> {
  const next = stampFor(message, templates);
  if (!next) return [];
  const statements = await recordStatements(db, channel.session, message.id, next.matches);
  const unchanged = JSON.stringify(next.stamp) === JSON.stringify(parseStamp(message.channel));
  return unchanged ? statements : [...statements, restamp(db, message.id, next.stamp)];
}

/** Oldest first, so the daily series cap admits the same names arrival admitted. Returns messages read. */
export async function rebuildWindow(db: D1Database, channel: ChannelRef, now = Date.now()): Promise<number> {
  const since = new Date(now - BACKFILL_HOURS * 3_600_000).toISOString().slice(0, 19).replace('T', ' ');
  const [templates, messages] = await Promise.all([activeTemplates(db, channel.session),
    recentMessages(db, channel, BACKFILL_MESSAGES, since)]);
  const statements: D1PreparedStatement[] = [];
  for (const message of messages.reverse()) {
    statements.push(...await messageStatements(db, channel, message, templates));
  }
  for (let index = 0; index < statements.length; index += BATCH) {
    await db.batch(statements.slice(index, index + BATCH));
  }
  return messages.length;
}
