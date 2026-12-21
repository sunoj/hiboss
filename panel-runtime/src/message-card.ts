// Validates static display cards carried in message Markdown (hiboss-card fences).
// Exports validateMessageCard, validateMessageCards, messageCardLabel and the card limits.
// Dependencies: the catalog identity, the panel spec validator and the fence scanner.

import { isComponentType, validateCatalogIdentity, type ComponentType } from './catalog.js';
import { failure, type ValidationResult } from './errors.js';
import { cardPlaceholderText, scanCardFences } from './message-card-fences.js';
import { isRecord } from './schema-paths.js';
import { validatePanelSpec, type PanelSpec } from './spec.js';

export const MAX_MESSAGE_CARDS = 4;
export const MAX_CARD_BYTES = 12_288;
export const MAX_CARDS_TOTAL_BYTES = 32_768;

export const CARD_COMPONENT_TYPES: readonly ComponentType[] = [
  'Stack', 'Grid', 'Section', 'Text', 'Metric', 'Progress', 'Status', 'Table', 'LineChart', 'BarChart', 'Distribution',
  'Steps', 'Timeline', 'Image', 'Tabs', 'Compare',
];
const LAYOUT_TYPES = new Set<string>(['Stack', 'Grid', 'Section', 'Text', 'Tabs']);
const CARD_KEYS = new Set(['catalogVersion', 'spec', 'state']);

export interface MessageCard {
  readonly catalogVersion: number;
  readonly spec: PanelSpec;
  readonly state: Readonly<Record<string, unknown>>;
}

type Hint = 'series' | 'strings' | 'steps' | 'events' | 'rows';
type Schema = Record<string, unknown>;

function escapeSegment(key: string): string {
  return key.replaceAll('~', '~0').replaceAll('/', '~1');
}

/** Empty arrays take their type from the prop that binds them. */
function bindingHints(elements: Record<string, unknown>): Map<string, Hint> {
  const hints = new Map<string, Hint>();
  const hint = (binding: unknown, kind: Hint): void => {
    if (isRecord(binding) && typeof binding.$state === 'string') hints.set(binding.$state, kind);
  };
  for (const element of Object.values(elements)) {
    if (!isRecord(element) || !isRecord(element.props)) continue;
    const props = element.props;
    if (element.type === 'LineChart' || element.type === 'BarChart') hint(props.values, 'series');
    if (element.type === 'Metric') hint(props.trend, 'series');
    if (element.type === 'BarChart') hint(props.categories, 'strings');
    if (element.type === 'Steps') hint(props.items, 'steps');
    if (element.type === 'Timeline') hint(props.events, 'events');
    if (element.type === 'Compare') hint(props.rows, 'rows');
  }
  return hints;
}

const SERIES: Schema = { type: 'array', items: { type: ['number', 'null'] } };
const STRINGS: Schema = { type: 'array', items: { type: 'string' } };
const STRING: Schema = { type: 'string' };
/** The fields a v4 component reads from each row, for an empty list that cannot show them. */
const ROW_FIELDS: Partial<Record<Hint, Record<string, Schema>>> = {
  steps: { title: STRING, status: STRING },
  events: { at: STRING, label: STRING },
  rows: { label: STRING, values: { type: 'object', properties: {} } },
};

function emptyArraySchema(hint: Hint | undefined): Schema {
  if (hint === 'strings') return STRINGS;
  if (hint === 'series') return SERIES;
  const fields = hint === undefined ? undefined : ROW_FIELDS[hint];
  return fields === undefined ? { type: 'array' } : { type: 'array', items: { type: 'object', properties: fields } };
}

/** Rows of objects declare every key any row has, typed from the first row that has it. */
function rowsSchema(rows: readonly Record<string, unknown>[], pointer: string): Schema {
  const properties: Record<string, Schema> = {};
  for (const row of rows) {
    for (const [key, child] of Object.entries(row)) {
      properties[key] ??= deriveCardSchema(child, new Map(), `${pointer}/-/${escapeSegment(key)}`);
    }
  }
  return { type: 'array', items: { type: 'object', properties } };
}

function arraySchema(items: readonly unknown[], hint: Hint | undefined, pointer: string): Schema {
  if (items.length === 0) return emptyArraySchema(hint);
  if (items.every((item) => item === null || typeof item === 'number')) return SERIES;
  if (items.every((item) => typeof item === 'string')) return STRINGS;
  if (items.every(isRecord)) return rowsSchema(items as Record<string, unknown>[], pointer);
  return { type: 'array' };
}

/** Declares every key and constrains only what bindings check: series, string lists, numbers. */
export function deriveCardSchema(value: unknown, hints: ReadonlyMap<string, Hint>, pointer = ''): Schema {
  if (Array.isArray(value)) return arraySchema(value, hints.get(pointer), pointer);
  if (isRecord(value)) {
    const properties: Record<string, Schema> = {};
    for (const [key, child] of Object.entries(value)) {
      properties[key] = deriveCardSchema(child, hints, `${pointer}/${escapeSegment(key)}`);
    }
    return { type: 'object', properties };
  }
  if (typeof value === 'number') return { type: 'number' };
  if (typeof value === 'string') return { type: 'string' };
  if (typeof value === 'boolean') return { type: 'boolean' };
  return {};
}

function componentIssue(elements: Record<string, unknown>): ValidationResult<never> | undefined {
  let substantive = false;
  for (const [id, element] of Object.entries(elements)) {
    if (!isRecord(element)) continue;
    const type = String(element.type);
    if (element.on !== undefined) return failure('invalid_spec', `/spec/elements/${id}/on`, 'A card cannot run actions');
    if (isComponentType(type) && !(CARD_COMPONENT_TYPES as readonly string[]).includes(type)) {
      return failure('invalid_spec', `/spec/elements/${id}/type`, `A card shows values; "${type}" takes input`);
    }
    if (!LAYOUT_TYPES.has(type)) substantive = true;
  }
  if (!substantive) return failure('invalid_spec', '/spec/elements', 'A card of only text is Markdown: add a metric, chart, table, progress, status or distribution');
  return undefined;
}

/** One card body: `{catalogVersion, spec, state?}`, display components only. */
export function validateMessageCard(value: unknown): ValidationResult<MessageCard> {
  if (!isRecord(value)) return failure('invalid_spec', '', 'A card must be a JSON object');
  const extra = Object.keys(value).find((key) => !CARD_KEYS.has(key));
  if (extra !== undefined) return failure('invalid_spec', `/${extra}`, 'Unknown card property');
  const identity = validateCatalogIdentity('hiboss.panel', value.catalogVersion);
  if (!identity.ok) return identity;
  const state = value.state ?? {};
  if (!isRecord(state)) return failure('invalid_spec', '/state', 'Card state must be an object');
  if (!isRecord(value.spec) || !isRecord(value.spec.elements)) return failure('invalid_spec', '/spec/elements', 'Card spec must have elements');
  if (value.spec.tile !== undefined) return failure('invalid_spec', '/spec/tile', 'A card has no wall tile');
  const components = componentIssue(value.spec.elements);
  if (components !== undefined) return components;
  const stateSchema = deriveCardSchema(state, bindingHints(value.spec.elements));
  const spec = validatePanelSpec(value.spec, { stateSchema, pathPrefix: '/spec', catalogVersion: identity.value.catalogVersion });
  if (!spec.ok) return spec;
  return { ok: true, value: { catalogVersion: identity.value.catalogVersion, spec: spec.value, state } };
}

function byteLength(text: string): number {
  return new TextEncoder().encode(text).length;
}

/** Every card in the details, or the first problem as `hiboss-card N: <pointer>: <message>`. */
export function validateMessageCards(content: string): ValidationResult<readonly MessageCard[]> {
  const fences = scanCardFences(content);
  if (fences.length > MAX_MESSAGE_CARDS) return failure('invalid_spec', '', `A message carries at most ${MAX_MESSAGE_CARDS} cards`);
  const cards: MessageCard[] = [];
  let total = 0;
  for (const [index, fence] of fences.entries()) {
    const where = `hiboss-card ${index + 1}`;
    if (fence.endLine === null) return failure('invalid_spec', '', `${where}: the fence is not closed`);
    const bytes = byteLength(fence.body);
    total += bytes;
    if (bytes > MAX_CARD_BYTES) return failure('invalid_spec', '', `${where}: exceeds ${MAX_CARD_BYTES} bytes`);
    if (total > MAX_CARDS_TOTAL_BYTES) return failure('invalid_spec', '', `cards exceed ${MAX_CARDS_TOTAL_BYTES} bytes together`);
    let parsed: unknown;
    try { parsed = JSON.parse(fence.body); } catch { return failure('invalid_spec', '', `${where}: not valid JSON`); }
    const card = validateMessageCard(parsed);
    if (!card.ok) return failure(card.error.code, card.error.path, `${where}: ${card.error.path || '/'}: ${card.error.message}`);
    cards.push(card.value);
  }
  return { ok: true, value: cards };
}

/** The first label a reader would see in the card, for placeholders. */
export function messageCardLabel(body: string): string | null {
  let parsed: unknown;
  try { parsed = JSON.parse(body); } catch { return null; }
  if (!isRecord(parsed) || !isRecord(parsed.spec) || !isRecord(parsed.spec.elements)) return null;
  const elements = parsed.spec.elements;
  const seen = new Set<string>();
  const visit = (id: unknown): string | null => {
    if (typeof id !== 'string' || seen.has(id) || seen.size > 200) return null;
    seen.add(id);
    const element = elements[id];
    if (!isRecord(element)) return null;
    const label = isRecord(element.props) ? element.props.label : undefined;
    if (typeof label === 'string' && label.trim()) return label.trim();
    for (const child of Array.isArray(element.children) ? element.children : []) {
      const found = visit(child);
      if (found) return found;
    }
    return null;
  };
  return visit(parsed.spec.root);
}

/** The details for plain-text surfaces: each card becomes `[card: <label>]`. */
export function messageCardsAsText(content: string): string {
  return cardPlaceholderText(content, messageCardLabel);
}
