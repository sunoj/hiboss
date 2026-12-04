// Writes a boss's handled state of one channel's alerts: mark one, mark all (the watermark) and unmark.
// Exports markHandled, markAllHandled and unmarkHandled. Every write also deletes the boss's rows
// handled more than 30 days ago. Depends on D1 and ALERT_SQL; the reads live in channel-alerts-query.ts.
import { ALERT_SQL } from './channel-alerts-query';

const PRUNE = `DELETE FROM channel_alerts_handled WHERE boss_id = ?
  AND handled_at < strftime('%Y-%m-%dT%H:%M:%fZ', 'now', '-30 days')`;

function prune(db: D1Database, bossId: string): D1PreparedStatement {
  return db.prepare(PRUNE).bind(bossId);
}

export async function markHandled(db: D1Database, bossId: string, session: string, messageId: string): Promise<void> {
  await db.batch([
    db.prepare(`INSERT OR IGNORE INTO channel_alerts_handled (boss_id, session_id, message_id) VALUES (?, ?, ?)`)
      .bind(bossId, session, messageId),
    prune(db, bossId),
  ]);
}

/** Moves the watermark to the newest alert now (never back); false when the channel has no alert. */
export async function markAllHandled(db: D1Database, bossId: string, session: string): Promise<boolean> {
  const newest = await db.prepare(`SELECT MAX(m.created_at) AS at FROM messages m WHERE m.session_id = ? AND ${ALERT_SQL}`)
    .bind(session).first<string | null>('at');
  if (!newest) return false;
  await db.batch([
    db.prepare(`INSERT INTO channel_alert_watermarks (boss_id, session_id, handled_through) VALUES (?, ?, ?)
      ON CONFLICT(boss_id, session_id) DO UPDATE SET handled_through = MAX(handled_through, excluded.handled_through),
        updated_at = excluded.updated_at`).bind(bossId, session, newest),
    // Rows at or below the watermark say nothing more.
    db.prepare(`DELETE FROM channel_alerts_handled WHERE boss_id = ? AND session_id = ?
      AND (SELECT created_at FROM messages WHERE id = message_id) <= ?`).bind(bossId, session, newest),
    prune(db, bossId),
  ]);
  return true;
}

/**
 * Unmarks one alert. Below the watermark, the watermark drops to the newest older alert and the alerts
 * in between keep their state as rows (those of the last 30 days, the rows' own lifetime).
 */
export async function unmarkHandled(db: D1Database, bossId: string, session: string,
  alert: { id: string; created_at: string }): Promise<void> {
  const through = await db.prepare(`SELECT handled_through FROM channel_alert_watermarks
    WHERE boss_id = ? AND session_id = ?`).bind(bossId, session).first<string>('handled_through');
  const remove = db.prepare('DELETE FROM channel_alerts_handled WHERE boss_id = ? AND message_id = ?')
    .bind(bossId, alert.id);
  if (!through || alert.created_at > through) {
    await db.batch([remove, prune(db, bossId)]);
    return;
  }
  const lower = await db.prepare(`SELECT MAX(m.created_at) AS at FROM messages m
    WHERE m.session_id = ? AND m.created_at < ? AND ${ALERT_SQL}`).bind(session, alert.created_at)
    .first<string | null>('at');
  await db.batch([
    db.prepare(`INSERT OR IGNORE INTO channel_alerts_handled (boss_id, session_id, message_id)
      SELECT ?, m.session_id, m.id FROM messages m WHERE m.session_id = ? AND m.created_at > ? AND m.created_at <= ?
        AND m.created_at >= datetime('now', '-30 days') AND m.id <> ? AND ${ALERT_SQL}`)
      .bind(bossId, session, lower ?? '', through, alert.id),
    lower
      ? db.prepare(`UPDATE channel_alert_watermarks SET handled_through = ?,
          updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE boss_id = ? AND session_id = ?`)
        .bind(lower, bossId, session)
      : db.prepare('DELETE FROM channel_alert_watermarks WHERE boss_id = ? AND session_id = ?').bind(bossId, session),
    remove,
    prune(db, bossId),
  ]);
}
