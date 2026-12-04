// Reads a boss's handled state of bot-channel alerts and builds the per-channel entries the apps show.
// Exports ALERT_SQL, ChannelAlertEntry, visibleChannels, alertEntries and alertOf. Reads only alert
// messages through idx_messages_channel_alerts, so a call never grows with a channel's history.
// Depends on D1 and storedInstant; the writes live in channel-alerts-write.ts.
import { storedInstant } from '../records/history';
import type { ChannelRef } from '../records/history';

/** An alert message (alias m). Must equal the WHERE of idx_messages_channel_alerts (migration 0081). */
export const ALERT_SQL = `CASE WHEN json_valid(m.metadata) THEN json_extract(m.metadata, '$.channel.kind') = 'alert'
    OR (json_extract(m.metadata, '$.channel') IS NULL AND json_extract(m.metadata, '$.source') = 'webhook'
      AND m.priority IN ('high', 'critical')) ELSE 0 END`;

/** Unhandled alerts count over this window, and at most this many. */
export const UNHANDLED_WINDOW = '-7 days';
export const UNHANDLED_CAP = 99;
/** Only an unhandled alert from the last day becomes latest_unhandled (the row caption); older ones still count. */
export const LATEST_WINDOW_MS = 24 * 60 * 60 * 1000;

export interface LatestAlert { id: string; title: string; severity: 'critical' | 'warning'; created_at: string }

export interface ChannelAlertEntry {
  session_id: string;
  handled_through: string | null;
  handled: string[];
  unhandled: number;
  latest_unhandled: LatestAlert | null;
}

/** Every integration session the boss can see (admins: all; others: granted agents), by id.
 *  CROSS JOIN keeps the plan agent-first: the few integrations, then their sessions by agent index. */
export async function visibleChannels(db: D1Database, bossId: string, role: string): Promise<ChannelRef[]> {
  const { results } = await db.prepare(`SELECT s.id, s.agent_id FROM api_keys a CROSS JOIN sessions s ON s.agent_id = a.id
    WHERE a.kind = 'integration' AND (? = 'admin'
      OR EXISTS (SELECT 1 FROM boss_agent_access g WHERE g.boss_id = ? AND g.agent_id = s.agent_id))
    ORDER BY s.id`).bind(role, bossId).all<{ id: string; agent_id: string }>();
  return results.map((row) => ({ session: row.id, agent: row.agent_id }));
}

/** The message when it is an alert of this channel, else null; created_at as stored. */
export async function alertOf(db: D1Database, session: string, messageId: string):
  Promise<{ id: string; created_at: string } | null> {
  return db.prepare(`SELECT m.id, m.created_at FROM messages m WHERE m.id = ? AND m.session_id = ? AND ${ALERT_SQL}`)
    .bind(messageId, session).first<{ id: string; created_at: string }>();
}

interface AlertRow { session_id: string; id: string; body: string; created_at: string; severity: string | null;
  priority: string; rank: number; total: number }

/** One entry per channel, in the given order: four statements whatever the number of channels. */
export async function alertEntries(db: D1Database, bossId: string, channels: ChannelRef[]):
  Promise<ChannelAlertEntry[]> {
  if (channels.length === 0) return [];
  const sessions = channels.map((channel) => channel.session);
  const marks = sessions.map(() => '?').join(', ');
  const [watermarks, handled, alerts] = await db.batch([
    db.prepare(`SELECT session_id, handled_through FROM channel_alert_watermarks
      WHERE boss_id = ? AND session_id IN (${marks})`).bind(bossId, ...sessions),
    // Ids above the watermark only: everything at or below it is handled already.
    db.prepare(`SELECT h.session_id, h.message_id FROM channel_alerts_handled h
      JOIN messages m ON m.id = h.message_id
      LEFT JOIN channel_alert_watermarks w ON w.boss_id = h.boss_id AND w.session_id = h.session_id
      WHERE h.boss_id = ? AND h.session_id IN (${marks}) AND (w.handled_through IS NULL OR m.created_at > w.handled_through)
      ORDER BY m.created_at DESC, h.message_id`).bind(bossId, ...sessions),
    db.prepare(unhandledSql(marks)).bind(...sessions, UNHANDLED_WINDOW, bossId, bossId),
  ]);
  return channels.map((channel) => entryOf(channel.session,
    (watermarks.results as { session_id: string; handled_through: string }[]),
    (handled.results as { session_id: string; message_id: string }[]),
    (alerts.results as unknown as AlertRow[])));
}

/** The newest unhandled alert of the window per channel, with the channel's unhandled total. */
function unhandledSql(marks: string): string {
  return `SELECT * FROM (SELECT m.session_id, m.id, m.body, m.created_at, m.priority,
      json_extract(m.metadata, '$.channel.severity') AS severity,
      ROW_NUMBER() OVER (PARTITION BY m.session_id ORDER BY m.created_at DESC, m.rowid DESC) AS rank,
      COUNT(*) OVER (PARTITION BY m.session_id) AS total
    FROM messages m
    WHERE m.session_id IN (${marks}) AND m.created_at >= datetime('now', ?) AND ${ALERT_SQL}
      AND NOT EXISTS (SELECT 1 FROM channel_alerts_handled h WHERE h.boss_id = ? AND h.message_id = m.id)
      AND m.created_at > COALESCE((SELECT w.handled_through FROM channel_alert_watermarks w
        WHERE w.boss_id = ? AND w.session_id = m.session_id), ''))
    WHERE rank = 1`;
}

function entryOf(session: string, watermarks: { session_id: string; handled_through: string }[],
  handled: { session_id: string; message_id: string }[], alerts: AlertRow[]): ChannelAlertEntry {
  const through = watermarks.find((row) => row.session_id === session)?.handled_through ?? null;
  const latest = alerts.find((row) => row.session_id === session) ?? null;
  const recent = latest !== null && Date.parse(storedInstant(latest.created_at)) >= Date.now() - LATEST_WINDOW_MS;
  return {
    session_id: session,
    handled_through: through === null ? null : storedInstant(through),
    handled: handled.filter((row) => row.session_id === session).map((row) => row.message_id),
    unhandled: Math.min(latest?.total ?? 0, UNHANDLED_CAP),
    latest_unhandled: recent && latest ? {
      id: latest.id, title: latest.body, created_at: storedInstant(latest.created_at),
      severity: latest.severity === 'critical' || (latest.severity === null && latest.priority === 'critical')
        ? 'critical' : 'warning',
    } : null,
  };
}
