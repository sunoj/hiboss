// Classifies one integration message as a record, an alert or a status event, at ingest and backfill.
// Exports ChannelClass, ChannelRecordStamp, classifyChannel and severityOfColor; pure.
// The push gate and both apps read the stamped class, so they never disagree about a message.

export type ChannelKind = 'record' | 'alert' | 'status';
export type ChannelSeverity = 'critical' | 'warning';

export interface ChannelClass {
  kind: ChannelKind;
  severity: ChannelSeverity | null;
  /** The sender set Discord's SUPPRESS_NOTIFICATIONS flag: the message never pushes. */
  suppressed: boolean;
  /** One entry per new record an active template read (repeats are not stamped again): on kind "record", or on
   *  "alert" when another embed alerts. Present, possibly empty, whenever a template matched an embed. */
  records?: ChannelRecordStamp[];
}

/** What a client needs to draw a grouped row without knowing the template's spec. */
export interface ChannelRecordStamp {
  template: string;
  embed: number;
  columns: Record<string, string>;
  units: number | null;
}

const RANK: Record<ChannelSeverity, number> = { warning: 1, critical: 2 };

/**
 * Null for a message with no embed and no record: text-only senders (such as Cloudflare
 * Notifications) carry no colour, so they keep the priority tiers they had before.
 * `read` lists every embed a template matched, fresh or a repeat; `records` stamps only the fresh ones.
 * A message whose matched embeds are all repeats, beside no alerting embed, is a record with no stamps.
 */
export function classifyChannel(embeds: { color: number | null }[], records: ChannelRecordStamp[],
  suppressed: boolean, read: number[] = records.map((record) => record.embed)): ChannelClass | null {
  // An embed a template read is an event, whatever its colour; any other embed may still alert.
  const matched = new Set(read);
  const severity = embeds.filter((_, index) => !matched.has(index)).map((embed) => severityOfColor(embed.color))
    .reduce<ChannelSeverity | null>((worst, next) => (next && (!worst || RANK[next] > RANK[worst]) ? next : worst), null);
  if (matched.size > 0) return { kind: severity ? 'alert' : 'record', severity, suppressed, records };
  // A suppressed plain-text message is quiet, so it is stamped as status rather than left to its priority tier.
  if (embeds.length === 0) return suppressed ? { kind: 'status', severity: null, suppressed } : null;
  return { kind: severity ? 'alert' : 'status', severity, suppressed };
}

/** Red hues are critical and amber to yellow hues are warnings; greys and dark colours carry no severity. */
export function severityOfColor(color: number | null): ChannelSeverity | null {
  if (color === null) return null;
  const [r, g, b] = [(color >> 16) & 0xff, (color >> 8) & 0xff, color & 0xff].map((v) => v / 255);
  const max = Math.max(r, g, b);
  const delta = max - Math.min(r, g, b);
  if (max < 0.25 || delta / max < 0.35) return null;
  const hue = hueOf(r, g, b, max, delta);
  if (hue >= 340 || hue < 20) return 'critical';
  if (hue <= 60) return 'warning';
  return null;
}

function hueOf(r: number, g: number, b: number, max: number, delta: number): number {
  const sector = max === r ? ((g - b) / delta) % 6 : max === g ? (b - r) / delta + 2 : (r - g) / delta + 4;
  return (sector * 60 + 360) % 360;
}
