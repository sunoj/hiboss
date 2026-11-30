// Parses the Discord Execute Webhook body leniently: unknown fields are ignored, long values clamped.
// Exports DiscordPayload, parseDiscordPayload and the Discord error shape used by the route.
// Dependencies: none; rendering into a HiBoss title and Markdown lives in discord-render.ts.

export interface DiscordEmbedField { name: string; value: string; inline: boolean }
export interface DiscordEmbed {
  title: string | null; url: string | null; description: string | null; author: string | null;
  fields: DiscordEmbedField[]; image: string | null; thumbnail: string | null;
  footer: string | null; timestamp: string | null;
  /** 0xRRGGBB, as Discord sends it; null when the sender gave none. */
  color: number | null;
}
export interface DiscordPayload {
  content: string | null; username: string | null; embeds: DiscordEmbed[]; flags: number;
  truncated: boolean; threadName: string | null;
  /** The sender's https avatar; stored once as the integration's avatar, never loaded by the apps. */
  avatarUrl: string | null;
}
export interface DiscordError { status: 400 | 404 | 405 | 413 | 429; code: number; message: string }

/** Discord's own limits; HiBoss clamps instead of rejecting, so an alert is never lost to a 400. */
const LIMITS = { content: 2000, embeds: 10, fields: 25, title: 256, description: 4096, fieldName: 256,
  fieldValue: 1024, footer: 2048, author: 256, embedTotal: 6000 } as const;
export const SUPPRESS_NOTIFICATIONS = 1 << 12;
const COMPONENTS_V2 = 1 << 15;

export const EMPTY_MESSAGE: DiscordError = { status: 400, code: 50006, message: 'Cannot send an empty message' };
export const INVALID_BODY: DiscordError = { status: 400, code: 50035, message: 'Invalid Form Body' };

type Record_ = Record<string, unknown>;
const isRecord = (value: unknown): value is Record_ => typeof value === 'object' && value !== null && !Array.isArray(value);

class Clamp {
  truncated = false;
  embedChars = 0;
  text(value: unknown, max: number, embed = false): string | null {
    if (typeof value !== 'string' || !value.trim()) return null;
    const room = embed ? Math.max(0, LIMITS.embedTotal - this.embedChars) : max;
    const limit = Math.min(max, room);
    // A scalar is at most two UTF-16 units, so this slice keeps every character the limit can use.
    const chars = Array.from(value.slice(0, limit * 2 + 2));
    if (value.length > limit * 2 + 2) this.truncated = true;
    if (chars.length > limit) this.truncated = true;
    const kept = chars.slice(0, limit).join('');
    if (embed) this.embedChars += Array.from(kept).length;
    return kept || null;
  }
  url(value: unknown): string | null {
    const text = isRecord(value) ? value.url : value;
    if (typeof text !== 'string' || text.length > 2048) return null;
    try {
      const url = new URL(text);
      return url.protocol === 'https:' || url.protocol === 'http:' ? url.toString() : null;
    } catch { return null; }
  }
}

function parseEmbed(value: Record_, clamp: Clamp): DiscordEmbed {
  const rawFields = Array.isArray(value.fields) ? value.fields.filter(isRecord) : [];
  if (rawFields.length > LIMITS.fields) clamp.truncated = true;
  const fields = rawFields.slice(0, LIMITS.fields).flatMap((field) => {
    const name = clamp.text(field.name, LIMITS.fieldName, true);
    const fieldValue = clamp.text(field.value, LIMITS.fieldValue, true);
    return name || fieldValue ? [{ name: name ?? '', value: fieldValue ?? '', inline: field.inline === true }] : [];
  });
  return {
    title: clamp.text(value.title, LIMITS.title, true),
    url: clamp.url(value.url),
    description: clamp.text(value.description, LIMITS.description, true),
    author: isRecord(value.author) ? clamp.text(value.author.name, LIMITS.author, true) : null,
    fields,
    image: clamp.url(value.image),
    thumbnail: clamp.url(value.thumbnail),
    footer: isRecord(value.footer) ? clamp.text(value.footer.text, LIMITS.footer, true) : null,
    timestamp: typeof value.timestamp === 'string' && !Number.isNaN(Date.parse(value.timestamp))
      ? new Date(value.timestamp).toISOString() : null,
    color: typeof value.color === 'number' && Number.isInteger(value.color) && value.color >= 0
      && value.color <= 0xffffff ? value.color : null,
  };
}

/**
 * A generic webhook (Cloudflare Notifications, Slack-style senders) posts `text`, with an
 * optional `name` such as the notification policy. The name is the first line, which the
 * message uses as its title, and the text its body; anything else, such as Cloudflare's
 * `data`, is ignored.
 */
function genericText(value: Record<string, unknown>, clamp: Clamp): string | null {
  if (typeof value.text !== 'string' || !value.text.trim()) return null;
  const name = typeof value.name === 'string' && value.name.trim() ? `${value.name.trim()}\n` : '';
  return clamp.text(name + value.text.trim(), LIMITS.content);
}

/** `hasFiles` lets a multipart post with only an attachment pass the empty-message check. */
export function parseDiscordPayload(value: unknown, hasFiles = false): DiscordPayload | DiscordError {
  if (!isRecord(value)) return INVALID_BODY;
  const flags = typeof value.flags === 'number' && Number.isInteger(value.flags) ? value.flags : 0;
  if (flags & COMPONENTS_V2) return { ...INVALID_BODY, message: 'Components V2 messages are not supported' };
  const clamp = new Clamp();
  const rawEmbeds = Array.isArray(value.embeds) ? value.embeds.filter(isRecord) : [];
  if (rawEmbeds.length > LIMITS.embeds) clamp.truncated = true;
  const embeds = rawEmbeds.slice(0, LIMITS.embeds).map((embed) => parseEmbed(embed, clamp))
    .filter((embed) => embed.title || embed.description || embed.fields.length || embed.image
      || embed.author || embed.footer || embed.url || embed.thumbnail);
  const content = clamp.text(value.content, LIMITS.content) ?? genericText(value, clamp);
  if (!content && embeds.length === 0 && !hasFiles) return EMPTY_MESSAGE;
  return {
    content, embeds, flags, truncated: clamp.truncated,
    username: clamp.text(value.username, 80),
    threadName: clamp.text(value.thread_name, 100),
    avatarUrl: typeof value.avatar_url === 'string' && /^https:\/\/\S{1,2000}$/.test(value.avatar_url)
      ? value.avatar_url : null,
  };
}
