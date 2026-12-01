// Applies a channel template to one embed: does it match, and what record does it yield.
// Exports EmbedLike, ExtractedRecord, extractRecord, parseAmount, plainValue; pure.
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
  /** UTC hour, "YYYY-MM-DDTHH". */
  hour: string;
  columns: Record<string, string>;
}

export const SERIES_MAX = 40;

/** Markdown link text or the bare value, trimmed: "[0xab](https://…)" and "0xab" are the same value. */
export function plainValue(value: string): string {
  const trimmed = value.trim();
  const link = /^\[([^\]\n]{1,512})\]\([^)\s]{1,2048}\)$/.exec(trimmed);
  return (link ? link[1] : trimmed).replace(/^[*_`~]+|[*_`~]+$/g, '').trim();
}

/**
 * A signed decimal with an optional currency symbol before it and an optional unit after it
 * ("$49.00", "-$0.0100", "1,234.5 ms", "42 s"), scaled to an integer. Anything else is null.
 */
export function parseAmount(value: string, decimals: number): number | null {
  const parts = /^([+\-−])?\s*[$€£¥]?\s*([+\-−])?(\d{1,3}(?:,\d{3})+|\d{1,12})(?:\.(\d{1,9}))?\s*[^\d\s.,]{0,8}$/u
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

/** Null when the embed is not this template's event, or is ambiguous (a label twice). */
export function extractRecord(spec: TemplateSpec, embed: EmbedLike, receivedAt: string): ExtractedRecord | null {
  const title = (embed.title ?? '').trim();
  if (spec.match.titlePrefix && !title.startsWith(spec.match.titlePrefix)) return null;
  const values = titleValues(spec, title);
  if (!values) return null;
  const seen = new Set<string>();
  for (const field of embed.fields) {
    const name = label(field.name);
    if (seen.has(name)) return null;
    seen.add(name);
    values.set(name, plainValue(field.value)); // a field wins over a title part of the same name
  }
  if (!spec.match.fields.every((name) => seen.has(name))) return null;
  const identity = spec.identity.map((name) => values.get(name)?.toLowerCase() ?? '');
  if (identity.some((value) => !value)) return null;
  const stamp = embed.timestamp && !Number.isNaN(Date.parse(embed.timestamp)) ? embed.timestamp : receivedAt;
  return {
    identity: identity.length ? identity.join('\u001f') : null,
    series: (spec.series ? values.get(spec.series) ?? '' : '').slice(0, SERIES_MAX),
    units: spec.value ? parseAmount(values.get(spec.value.field) ?? '', spec.value.decimals) : null,
    hour: new Date(stamp).toISOString().slice(0, 13),
    columns: Object.fromEntries(spec.columns.map((name) => [name, values.get(name) ?? ''])),
  };
}
