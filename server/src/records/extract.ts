// Applies a channel template to one embed: does it match, and what record does it yield.
// Exports EmbedLike, ExtractedRecord, extractRecord, parseAmount, plainValue, cutChars and cutUnits; pure.
// Sender text is read in linear time: no regex here can backtrack over a value.
import { label, type TemplateSpec } from './spec';

export interface EmbedLike {
  title: string | null;
  fields: { name: string; value: string }[];
  timestamp: string | null;
}

export interface ExtractedRecord {
  /** The joined identity values (hashed by the caller), or null to use message id plus embed index. */
  identity: string | null;
  series: string;
  /** The amount scaled by the template's decimals; null when the value is absent or not a number. */
  units: number | null;
  /** UTC hour, "YYYY-MM-DDTHH": the embed's timestamp when it is within 48 h of arrival, else arrival. */
  hour: string;
  /** The embed's own timestamp (ISO) or null; the store checks it against the stored row's created_at. */
  at: string | null;
  columns: Record<string, string>;
}

export const SERIES_MAX = 40;
/** An embed timestamp further than this from arrival is a sender clock or a replay: arrival counts. */
export const TIMESTAMP_SKEW_MS = 48 * 3_600_000;
const MARKS = new Set(['*', '_', '`', '~']);

/** At most `max` characters; cuts on code points, so a surrogate pair is never split. */
export function cutChars(value: string, max: number): string {
  if (value.length <= max) return value;
  const chars = Array.from(value);
  return chars.length <= max ? value : chars.slice(0, max).join('');
}

/** At most `max` UTF-16 units (how the spec measures names and labels), never ending inside a pair. */
export function cutUnits(value: string, max: number): string {
  if (value.length <= max) return value;
  let out = '';
  for (const char of value) {
    if (out.length + char.length > max) break;
    out += char;
  }
  return out;
}

/** Emphasis marks trimmed from both ends in one pass (marks are ASCII, so no pair is split). */
function trimMarks(value: string): string {
  let start = 0;
  let end = value.length;
  while (start < end && MARKS.has(value[start])) start += 1;
  while (end > start && MARKS.has(value[end - 1])) end -= 1;
  return value.slice(start, end);
}

/** Markdown link text or the bare value, trimmed: "[0xab](https://…)" and "0xab" are the same value. */
export function plainValue(value: string): string {
  const trimmed = value.trim();
  const link = /^\[([^\]\n]{1,512})\]\([^)\s]{1,2048}\)$/.exec(trimmed);
  return trimMarks(link ? link[1] : trimmed).trim();
}

/**
 * A signed decimal with an optional currency symbol before it and an optional unit after it
 * ("$49.00", "-$0.0100", "1,234.5 ms", "42 s"), scaled to an integer. Anything else is null.
 */
export function parseAmount(value: string, decimals: number): number | null {
  const parts = /^([+\-−])?\s*(?:[$€£¥]\s*)?([+\-−])?(\d{1,3}(?:,\d{3})+|\d{1,12})(?:\.(\d{1,9}))?\s*[^\d\s.,]{0,8}$/u
    .exec(plainValue(value));
  if (!parts || (parts[1] && parts[2])) return null;
  const fraction = (parts[4] ?? '').padEnd(decimals, '0');
  if (fraction.length > decimals && /[1-9]/.test(fraction.slice(decimals))) return null;
  const scaled = Number(parts[3].replace(/,/g, '') + fraction.slice(0, decimals));
  if (!Number.isSafeInteger(scaled)) return null;
  return (parts[1] ?? parts[2] ?? '+') === '+' ? scaled : -scaled;
}

function titleValues(spec: TemplateSpec, title: string): Map<string, string> | null {
  const values = new Map<string, string>();
  if (!spec.title) return values;
  let parts = [title];
  for (const separator of spec.title.separators) parts = parts.flatMap((part) => part.split(separator));
  if (parts.length !== spec.title.names.length) return null;
  spec.title.names.forEach((name, index) => { if (name !== '_') values.set(name, parts[index].trim()); });
  return values;
}

function hourOf(timestamp: string | null, receivedAt: string): { hour: string; at: string | null } {
  const own = timestamp ? Date.parse(timestamp) : Number.NaN;
  const arrival = Date.parse(receivedAt);
  const near = !Number.isNaN(own) && Math.abs(own - arrival) <= TIMESTAMP_SKEW_MS;
  return { hour: new Date(near ? own : arrival).toISOString().slice(0, 13),
    at: Number.isNaN(own) ? null : new Date(own).toISOString() };
}

/** Raw field values by label, or null when a label repeats (an ambiguous embed) or a required one is missing. */
function fieldsByLabel(spec: TemplateSpec, embed: EmbedLike): Map<string, string> | null {
  const raw = new Map<string, string>();
  for (const field of embed.fields) {
    const name = label(field.name);
    if (raw.has(name)) return null;
    raw.set(name, field.value);
  }
  return spec.match.fields.every((name) => raw.has(name)) ? raw : null;
}

/** Only the labels the spec reads are normalised; a field wins over a title part of the same name. */
function usedValues(spec: TemplateSpec, raw: Map<string, string>, parts: Map<string, string>): Map<string, string> {
  const names = new Set([...spec.identity, ...spec.columns, ...(spec.series ? [spec.series] : []),
    ...(spec.value ? [spec.value.field] : [])]);
  const values = new Map<string, string>();
  for (const name of names) {
    const field = raw.get(name);
    const value = field === undefined ? parts.get(name) : plainValue(field);
    if (value !== undefined) values.set(name, value);
  }
  return values;
}

/** Null when the embed is not this template's event, or is ambiguous (a label twice). */
export function extractRecord(spec: TemplateSpec, embed: EmbedLike, receivedAt: string): ExtractedRecord | null {
  const title = (embed.title ?? '').trim();
  if (spec.match.titlePrefix && !title.startsWith(spec.match.titlePrefix)) return null;
  const raw = fieldsByLabel(spec, embed);
  const parts = raw && titleValues(spec, title);
  if (!raw || !parts) return null;
  const values = usedValues(spec, raw, parts);
  const identity = spec.identity.map((name) => values.get(name)?.toLowerCase() ?? '');
  if (identity.some((value) => !value)) return null;
  return {
    identity: identity.length ? identity.join('\u001f') : null,
    series: cutChars(spec.series ? values.get(spec.series) ?? '' : '', SERIES_MAX),
    units: spec.value ? parseAmount(values.get(spec.value.field) ?? '', spec.value.decimals) : null,
    ...hourOf(embed.timestamp, receivedAt),
    columns: Object.fromEntries(spec.columns.map((name) => [name, values.get(name) ?? ''])),
  };
}
