// Classifies one integration message as a fill, an alert or a status event, once, at ingest.
// Exports ChannelClass, classifyChannel and severityOfColor; depends on the Discord payload shape.
// The push gate and both apps read the stamped class, so they never disagree about a message.
import type { DiscordPayload } from './discord-payload';

export type ChannelKind = 'fill' | 'alert' | 'status';
export type ChannelSeverity = 'critical' | 'warning';

export interface ChannelClass {
  kind: ChannelKind;
  severity: ChannelSeverity | null;
  /** The sender set Discord's SUPPRESS_NOTIFICATIONS flag: the message never pushes. */
  suppressed: boolean;
}

const RANK: Record<ChannelSeverity, number> = { warning: 1, critical: 2 };

/**
 * Null for a message with no embed and no fill: text-only senders (such as Cloudflare
 * Notifications) carry no colour, so they keep the priority tiers they had before.
 */
export function classifyChannel(payload: DiscordPayload, fillCount: number, suppressed: boolean): ChannelClass | null {
  if (fillCount > 0) return { kind: 'fill', severity: null, suppressed };
  // A suppressed plain-text message is quiet, so it is stamped as status rather than left to its priority tier.
  if (payload.embeds.length === 0) return suppressed ? { kind: 'status', severity: null, suppressed } : null;
  const severity = payload.embeds.map((embed) => severityOfColor(embed.color))
    .reduce<ChannelSeverity | null>((worst, next) => (next && (!worst || RANK[next] > RANK[worst]) ? next : worst), null);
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
