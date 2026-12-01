// The embeds of a stored integration message as the apps display them, read back from rich_content.
// Exports DisplayedEmbed and displayedEmbeds; pure. Arrival and the activation backfill both read
// through here, so a template sees the same text whether a message is new or rebuilt from history.
import { plainTitle } from '../integrations/discord-render';
import type { EmbedLike } from './extract';

export interface DisplayedEmbed extends EmbedLike {
  color: number | null;
}

const FENCE_OPEN = '```hiboss-embed';
const FENCE_CLOSE = '```';
const MAX_EMBEDS = 10;
const MAX_FIELDS = 25;

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);
const text = (value: unknown): string | null => (typeof value === 'string' ? value : null);

/**
 * A fence with title_hoisted true reads the message title. Every other stored title keeps the sender's
 * markup; it is read here as the one plain line a hoisted title is, so a template reads the same text at
 * any index, at arrival and at backfill.
 */
function titleOf(value: Record<string, unknown>, messageTitle: string): string | null {
  if (value.title_hoisted === true) return messageTitle;
  const title = text(value.title);
  return title === null ? null : plainTitle(title) || null;
}

function embedOf(value: Record<string, unknown>, messageTitle: string): DisplayedEmbed {
  const fields = Array.isArray(value.fields) ? value.fields.filter(isRecord).slice(0, MAX_FIELDS) : [];
  const color = typeof value.color === 'number' && Number.isInteger(value.color) ? value.color : null;
  return {
    title: titleOf(value, messageTitle),
    fields: fields.map((field) => ({ name: text(field.name) ?? '', value: text(field.value) ?? '' })),
    timestamp: text(value.timestamp),
    color,
  };
}

/** Each server-written fence is three lines: the opener, one line of JSON, the closer. */
function fenceBodies(richContent: string): string[] {
  const lines = richContent.split('\n');
  const bodies: string[] = [];
  for (let index = 0; index + 2 < lines.length; index += 1) {
    if (lines[index] === FENCE_OPEN && lines[index + 2] === FENCE_CLOSE) {
      bodies.push(lines[index + 1]);
      index += 2;
    }
  }
  return bodies;
}

/**
 * The embeds in order (text fences skipped). The renderer moves the first embed's title into the
 * message title, leaves null in its fence and marks it title_hoisted. A first fence stored before that
 * flag existed, with a null title, still reads the message title.
 */
export function displayedEmbeds(richContent: string | null | undefined, messageTitle: string): DisplayedEmbed[] {
  if (!richContent) return [];
  const embeds: DisplayedEmbed[] = [];
  let legacyFirst = false;
  for (const body of fenceBodies(richContent)) {
    let value: unknown;
    try { value = JSON.parse(body); } catch { continue; }
    if (!isRecord(value) || !Array.isArray(value.fields)) continue;
    if (!embeds.length) legacyFirst = !('title_hoisted' in value);
    embeds.push(embedOf(value, messageTitle));
    if (embeds.length === MAX_EMBEDS) break;
  }
  if (legacyFirst && embeds[0].title === null) embeds[0] = { ...embeds[0], title: messageTitle };
  return embeds;
}
