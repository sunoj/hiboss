// Reads a channel's recent webhook messages with their displayed embeds, newest first.
// Exports ChannelRef, StoredMessage, recentMessages and storedInstant; one indexed read per call.
// Used by the activation backfill, the template list's "seen" counts, shapes and proposals.
import { displayedEmbeds, type DisplayedEmbed } from './displayed';

/** An integration channel: its session and the integration agent that owns it. */
export interface ChannelRef { session: string; agent: string }

export interface StoredMessage {
  id: string;
  title: string;
  /** ISO 8601 arrival time. */
  receivedAt: string;
  embeds: DisplayedEmbed[];
  /** The stamped metadata.channel as JSON text, or null. */
  channel: string | null;
  /** Where the row sits in arrival order (created_at as stored, rowid), for a rebuild's window bound. */
  position?: { createdAt: string; rowid: number };
}

interface Row { id: string; body: string; created_at: string; rowid: number; rich: string | null; channel: string | null }

/** D1 writes "YYYY-MM-DD HH:MM:SS" in UTC; an ISO value passes through. */
export function storedInstant(value: string): string {
  const iso = value.includes('T') ? value : `${value.replace(' ', 'T')}Z`;
  const parsed = Date.parse(iso);
  return Number.isNaN(parsed) ? new Date().toISOString() : new Date(parsed).toISOString();
}

/**
 * `since` bounds the window by arrival ("YYYY-MM-DD HH:MM:SS"); idx_messages_agent_page orders the read.
 * Ids are random, so rowid breaks a same-second tie in arrival order (the backfill replays oldest first).
 */
export async function recentMessages(db: D1Database, channel: ChannelRef, limit: number,
  since: string | null = null): Promise<StoredMessage[]> {
  const { results } = await db.prepare(`SELECT id, body, created_at, rowid,
      json_extract(metadata, '$.rich_content') AS rich, json_extract(metadata, '$.channel') AS channel
    FROM messages WHERE agent_id = ? AND session_id = ? AND (? IS NULL OR created_at >= ?)
      AND json_extract(metadata, '$.source') = 'webhook'
    ORDER BY created_at DESC, rowid DESC LIMIT ?`)
    .bind(channel.agent, channel.session, since, since, limit).all<Row>();
  return results.map((row) => ({
    id: row.id, title: row.body, receivedAt: storedInstant(row.created_at),
    embeds: displayedEmbeds(typeof row.rich === 'string' ? row.rich : null, row.body),
    channel: typeof row.channel === 'string' ? row.channel : null,
    position: { createdAt: row.created_at, rowid: row.rowid },
  }));
}
