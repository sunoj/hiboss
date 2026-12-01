// The channel template: per-channel data that says which embeds are one kind of event and how to
// read them. Exports TemplateSpec, parseSpec and the limits; pure, no sender knowledge.
export interface TemplateValue { field: string; unit: string; decimals: number }
export interface TemplateSpec {
  version: 1;
  name: string;
  match: { titlePrefix: string; fields: string[] };
  title: { separators: string[]; names: string[] } | null;
  identity: string[];
  series: string | null;
  value: TemplateValue | null;
  columns: string[];
}

export const SPEC_LIMITS = { bytes: 2048, name: 40, label: 40, list: 8, separators: 3, separator: 8,
  prefix: 120, unit: 8, decimals: 6 } as const;

type Result = { spec: TemplateSpec } | { error: string };
const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

/** Labels compare trimmed and lowercased everywhere, so a spec stores them that way. */
export function label(value: string): string {
  return value.trim().toLowerCase();
}

function labels(value: unknown, what: string, max: number = SPEC_LIMITS.list): string[] | string {
  if (value === undefined || value === null) return [];
  if (!Array.isArray(value) || value.length > max) return `${what} must be a list of at most ${max}`;
  const out: string[] = [];
  for (const item of value) {
    if (typeof item !== 'string' || !label(item) || label(item).length > SPEC_LIMITS.label) {
      return `${what} entries must be labels of 1 to ${SPEC_LIMITS.label} characters`;
    }
    out.push(label(item));
  }
  return new Set(out).size === out.length ? out : `${what} must not repeat a label`;
}

function titleParts(value: unknown): TemplateSpec['title'] | string {
  if (value === undefined || value === null) return null;
  if (!isRecord(value)) return 'title must be an object';
  const { separators } = value;
  if (!Array.isArray(separators) || separators.length < 1 || separators.length > SPEC_LIMITS.separators
    || separators.some((item) => typeof item !== 'string' || !item || item.length > SPEC_LIMITS.separator)) {
    return `title.separators must be 1 to ${SPEC_LIMITS.separators} literal strings`;
  }
  if (!Array.isArray(value.names) || value.names.length < 1 || value.names.length > SPEC_LIMITS.list * 2
    || value.names.some((item) => typeof item !== 'string' || !label(item) || label(item).length > SPEC_LIMITS.label)) {
    return 'title.names must name each part ("_" ignores one)';
  }
  const names = (value.names as string[]).map(label);
  const named = names.filter((name) => name !== '_');
  if (new Set(named).size !== named.length) return 'title.names must not repeat a name';
  return { separators: separators as string[], names };
}

function valueOf(value: unknown): TemplateValue | null | string {
  if (value === undefined || value === null) return null;
  if (!isRecord(value) || typeof value.field !== 'string' || !label(value.field)
    || label(value.field).length > SPEC_LIMITS.label) return `value.field must be a label of 1 to ${SPEC_LIMITS.label} characters`;
  const unit = typeof value.unit === 'string' ? value.unit.trim() : '';
  const decimals = value.decimals ?? 0;
  if (unit.length > SPEC_LIMITS.unit) return `value.unit is at most ${SPEC_LIMITS.unit} characters`;
  if (typeof decimals !== 'number' || !Number.isInteger(decimals) || decimals < 0 || decimals > SPEC_LIMITS.decimals) {
    return `value.decimals must be 0 to ${SPEC_LIMITS.decimals}`;
  }
  return { field: label(value.field), unit, decimals };
}

/** Validates client JSON into a normalised spec; every list and string is bounded. */
export function parseSpec(input: unknown): Result {
  if (!isRecord(input)) return { error: 'spec must be an object' };
  if (JSON.stringify(input).length > SPEC_LIMITS.bytes) return { error: `spec exceeds ${SPEC_LIMITS.bytes} bytes` };
  if (input.version !== 1) return { error: 'spec.version must be 1' };
  const name = typeof input.name === 'string' ? input.name.trim() : '';
  if (!name || name.length > SPEC_LIMITS.name) return { error: `name must be 1 to ${SPEC_LIMITS.name} characters` };
  const match = isRecord(input.match) ? input.match : {};
  const titlePrefix = typeof match.titlePrefix === 'string' ? match.titlePrefix.trim() : '';
  if (titlePrefix.length > SPEC_LIMITS.prefix) return { error: `match.titlePrefix is at most ${SPEC_LIMITS.prefix} characters` };
  const fields = labels(match.fields, 'match.fields');
  const title = titleParts(input.title);
  const identity = labels(input.identity, 'identity');
  const columns = labels(input.columns, 'columns');
  const value = valueOf(input.value);
  for (const part of [fields, title, identity, columns, value]) if (typeof part === 'string') return { error: part };
  if (!titlePrefix && (fields as string[]).length === 0) return { error: 'match needs a title prefix or at least one field' };
  const series = input.series === undefined || input.series === null ? null
    : typeof input.series === 'string' && label(input.series) && label(input.series).length <= SPEC_LIMITS.label
      ? label(input.series) : undefined;
  if (series === undefined) return { error: 'series must be a label' };
  return { spec: { version: 1, name, match: { titlePrefix, fields: fields as string[] },
    title: title as TemplateSpec['title'], identity: identity as string[], series,
    value: value as TemplateValue | null, columns: columns as string[] } };
}
