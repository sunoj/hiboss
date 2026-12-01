// The records chart of a channel: per active template, 24 hourly buckets, series totals and the last
// record hour. Exports Chart and recordCharts; two statements in one batch, bounded by 8 templates.
import { storedSpec } from './ingest';

interface Totals { events: number; valued: number; value_units: number }
export interface Chart {
  template_id: string;
  name: string;
  unit: string;
  decimals: number;
  has_value: boolean;
  /** The template's columns in the boss's order; a JSON object of columns has no order of its own. */
  columns: string[];
  buckets: ({ hour: string } & Totals)[];
  series: ({ series: string } & Totals)[];
  last_record_at: string | null;
}

interface TemplateRow { id: string; name: string; spec: string; last_hour: string | null }
interface HourRow extends Totals { template_id: string; hour: string; series: string }

const HOUR = 3_600_000;
const stamp = (ms: number) => new Date(ms).toISOString().slice(0, 13);

function add(total: Totals, row: Totals): void {
  total.events += row.events;
  total.valued += row.valued;
  total.value_units += row.value_units;
}

function chartOf(template: TemplateRow, rows: HourRow[], start: number): Chart {
  const spec = storedSpec(template.spec);
  const buckets = Array.from({ length: 24 }, (_, index) =>
    ({ hour: stamp(start + index * HOUR), events: 0, valued: 0, value_units: 0 }));
  const byHour = new Map(buckets.map((bucket) => [bucket.hour, bucket]));
  const series = new Map<string, { series: string } & Totals>();
  for (const row of rows) {
    const bucket = byHour.get(row.hour);
    if (!bucket) continue;
    const total = series.get(row.series) ?? { series: row.series, events: 0, valued: 0, value_units: 0 };
    add(bucket, row);
    add(total, row);
    series.set(row.series, total);
  }
  return {
    template_id: template.id, name: template.name, unit: spec?.value?.unit ?? '',
    decimals: spec?.value?.decimals ?? 0, has_value: !!spec?.value, columns: spec?.columns ?? [], buckets,
    series: [...series.values()].sort((a, b) => b.value_units - a.value_units || b.events - a.events),
    last_record_at: template.last_hour ? `${template.last_hour}:00:00Z` : null,
  };
}

/** Active templates only, in creation order; a sender clock ahead of ours cannot pin the last record in the future. */
export async function recordCharts(db: D1Database, session: string, now: number): Promise<Chart[]> {
  const end = Math.floor(now / HOUR) * HOUR;
  const start = end - 23 * HOUR;
  const [templates, hours] = await db.batch([
    db.prepare(`SELECT t.id, t.name, t.spec, (SELECT MAX(h.hour) FROM channel_record_hours h
        WHERE h.session_id = t.session_id AND h.template_id = t.id AND h.hour <= ?) AS last_hour
      FROM channel_templates t WHERE t.session_id = ? AND t.status = 'active' ORDER BY t.created_at, t.id LIMIT 8`)
      .bind(stamp(end), session),
    db.prepare(`SELECT h.template_id, h.hour, h.series, h.events, h.valued, h.value_units
      FROM channel_record_hours h JOIN channel_templates t ON t.id = h.template_id AND t.status = 'active'
      WHERE h.session_id = ? AND t.session_id = ? AND h.hour BETWEEN ? AND ?`)
      .bind(session, session, stamp(start), stamp(end)),
  ]) as [D1Result<TemplateRow>, D1Result<HourRow>];
  return templates.results.map((template) =>
    chartOf(template, hours.results.filter((row) => row.template_id === template.id), start));
}
