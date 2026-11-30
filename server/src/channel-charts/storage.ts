// Session-scoped fill persistence and bounded hourly read model.
// Inserts join the existing atomic message batch. Duplicate delivery cannot increment an hourly total.
import type { Fill } from './fills';

export function fillStatements(db: D1Database, session: string, message: string, fills: Fill[]) {
  return fills.map((f) => db.prepare(`INSERT INTO channel_fills
    (session_id, chain, tx, order_id, message_id, hour, provider, net_units, template, candidates)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(session_id, chain, tx, order_id) DO NOTHING`)
    .bind(session, f.chain, f.tx, f.order, message, f.hour, f.provider, f.net, f.template,
      f.candidates ? JSON.stringify(f.candidates) : null));
}

interface Bucket { hour: string; provider: string; fills: number; priced: number; net_units: number }

export async function channelChart(db: D1Database, session: string, now: number) {
  const hour = 3_600_000;
  const end = Math.floor(now / hour) * hour;
  const start = end - 23 * hour;
  const stamp = (ms: number) => new Date(ms).toISOString().slice(0, 13);
  const [{ results }, last] = await db.batch<Bucket | { hour: string | null }>([
    db.prepare(`SELECT hour, provider, fills, priced, net_units FROM channel_fill_hours
      WHERE session_id = ? AND hour BETWEEN ? AND ? ORDER BY hour, provider`).bind(session, stamp(start), stamp(end)),
    // A sender clock ahead of ours cannot pin the last fill in the future.
    db.prepare('SELECT MAX(hour) AS hour FROM channel_fill_hours WHERE session_id = ? AND hour <= ?').bind(session, stamp(end)),
  ]) as [D1Result<Bucket>, D1Result<{ hour: string | null }>];
  const buckets = Array.from({ length: 24 }, (_, index) => ({
    hour: stamp(start + index * hour), fills: 0, priced: 0, net_units: 0,
  }));
  const byHour = new Map(buckets.map((bucket) => [bucket.hour, bucket]));
  const providers = new Map<string, { provider: string; fills: number; priced: number; net_units: number }>();
  for (const row of results) {
    const bucket = byHour.get(row.hour)!;
    const provider = providers.get(row.provider) ?? { provider: row.provider, fills: 0, priced: 0, net_units: 0 };
    for (const total of [bucket, provider]) {
      total.fills += row.fills;
      total.priced += row.priced;
      total.net_units += row.net_units;
    }
    providers.set(row.provider, provider);
  }
  // The hour of the channel's latest fill ever (UTC, "YYYY-MM-DDTHH:00:00Z"), or null for a channel without one.
  const lastHour = last.results[0]?.hour ?? null;
  return { buckets, providers: [...providers.values()].sort((a, b) => b.net_units - a.net_units),
    last_fill_at: lastHour ? `${lastHour}:00:00Z` : null };
}
