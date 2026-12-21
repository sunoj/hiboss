// Catalog v3 display contract: the Distribution component, the new display props and spec.tile.
// Exports prop schemas and shapes for catalog.ts, bound-schema checks and the tile validator.
// Dependencies: zod, schema-path helpers and shared validation errors.

import { z } from 'zod';
import { failure, type ValidationResult } from './errors.js';
import { isRecord } from './schema-paths.js';

export const PANEL_TONES = ['positive', 'active', 'warning', 'danger', 'muted'] as const;
/** Steps (catalog v4) shows its collapsed form; the type itself already needs version 4. */
export const TILE_COMPONENT_TYPES = ['Metric', 'Distribution', 'Progress', 'Status', 'LineChart', 'BarChart', 'Steps'] as const;
export const MAX_TILE_ELEMENTS = 3;
export const MAX_WINDOW = 120;

const tone = z.enum(PANEL_TONES);
const finite = z.number().finite();
const stateBinding = z.strictObject({
  $state: z.string().min(1).refine((value) => value.startsWith('/'), 'must be a JSON Pointer'),
});
const segment = z.strictObject({ id: z.string().min(1), label: z.string().min(1), tone });

export const distributionPropSchema = z.strictObject({
  label: z.string().min(1),
  segments: z.array(segment).min(2).max(8),
  values: stateBinding,
  headline: z.array(z.string().min(1)).min(1).optional(),
  of: z.string().min(1).optional(),
}).superRefine((props, context) => {
  const ids = props.segments.map((item) => item.id);
  ids.forEach((id, index) => {
    if (ids.indexOf(id) !== index) context.addIssue({ code: 'custom', path: ['segments', index, 'id'], message: `Duplicate segment id "${id}"` });
  });
  props.headline?.forEach((id, index) => {
    if (!ids.includes(id)) context.addIssue({ code: 'custom', path: ['headline', index], message: `Unknown segment id "${id}"` });
  });
});

export const metricV3Shape = {
  trend: stateBinding.optional(),
  note: z.union([z.string(), stateBinding]).optional(),
  tone: tone.optional(),
};

export const lineChartV3Shape = {
  window: z.number().int().min(1).max(MAX_WINDOW).optional(),
  min: finite.optional(),
  max: finite.optional(),
  markLast: z.boolean().optional(),
};

export const barChartV3Shape = {
  categories: stateBinding.optional(),
  orientation: z.enum(['vertical', 'horizontal']).optional(),
  scale: z.enum(['linear', 'log']).optional(),
  threshold: z.union([z.strictObject({ below: finite, tone }), z.strictObject({ above: finite, tone })]).optional(),
};

export const tableColumnV3 = z.strictObject({
  id: z.string().min(1),
  label: z.string().min(1),
  kind: z.enum(['key', 'text', 'number', 'status']).optional(),
  tones: z.record(z.string().min(1), tone).optional(),
  detail: z.string().min(1).optional(),
}).refine((column) => column.tones === undefined || column.kind === 'status', { message: 'tones need kind "status"', path: ['tones'] });

/** A LineChart's fixed range must be a range. */
export function hasOrderedRange(props: { min?: number | undefined; max?: number | undefined }): boolean {
  return props.min === undefined || props.max === undefined || props.min < props.max;
}

function types(node: unknown): unknown[] {
  if (!isRecord(node)) return [];
  return Array.isArray(node.type) ? node.type : [node.type];
}

/** An array of numbers, optionally with nulls for gaps. */
export function isSeriesSchema(node: unknown): boolean {
  if (!isRecord(node) || node.type !== 'array' || !isRecord(node.items)) return false;
  const items = types(node.items);
  return items.includes('number') && items.every((type) => type === 'number' || type === 'null');
}

function isStringListSchema(node: unknown): boolean {
  return isRecord(node) && node.type === 'array' && isRecord(node.items) && node.items.type === 'string';
}

function isCount(node: unknown): boolean {
  const list = types(node);
  return list.some((type) => type === 'number' || type === 'integer')
    && list.every((type) => type === 'number' || type === 'integer');
}

export interface BindingIssue { readonly prop: string; readonly message: string }
export type SchemaLookup = (pointer: string) => unknown;

function pointerOf(binding: unknown): string | undefined {
  return isRecord(binding) && typeof binding.$state === 'string' ? binding.$state : undefined;
}

function distributionIssue(props: Readonly<Record<string, unknown>>, lookup: SchemaLookup): BindingIssue | undefined {
  const node = lookup(pointerOf(props.values) ?? '');
  const properties = isRecord(node) && node.type === 'object' && isRecord(node.properties) ? node.properties : undefined;
  if (properties === undefined) return { prop: 'values', message: 'Distribution values must point to an object' };
  const segments = Array.isArray(props.segments) ? props.segments : [];
  const missing = segments.find((item) => !isRecord(item) || typeof item.id !== 'string' || !isCount(properties[item.id]));
  if (missing === undefined) return undefined;
  const id = isRecord(missing) ? String(missing.id) : '';
  return { prop: 'values', message: `Segment "${id}" must be a numeric property of the bound object` };
}

/** The bound state behind the v3 props has the type each one draws. */
export function v3BindingIssue(type: string, props: Readonly<Record<string, unknown>>, lookup: SchemaLookup): BindingIssue | undefined {
  if (type === 'Distribution') return distributionIssue(props, lookup);
  if (type === 'Metric' && props.trend !== undefined && !isSeriesSchema(lookup(pointerOf(props.trend) ?? ''))) {
    return { prop: 'trend', message: 'Trend must point to an array of numbers or nulls' };
  }
  if (type === 'BarChart' && props.categories !== undefined && !isStringListSchema(lookup(pointerOf(props.categories) ?? ''))) {
    return { prop: 'categories', message: 'Categories must point to an array of strings' };
  }
  return undefined;
}

/** spec.tile: 1–3 distinct glanceable element ids, the first being the tile's hero. */
export function validateTile(
  value: unknown, elements: Readonly<Record<string, { readonly type: string }>>, version: number, path: string,
): ValidationResult<readonly string[] | undefined> {
  if (value === undefined) return { ok: true, value: undefined };
  if (version < 3) return failure('invalid_spec', path, '"tile" needs catalogVersion 3');
  if (!Array.isArray(value) || value.length === 0 || value.length > MAX_TILE_ELEMENTS) {
    return failure('invalid_spec', path, `Tile must list 1 to ${MAX_TILE_ELEMENTS} element IDs`);
  }
  for (let index = 0; index < value.length; index += 1) {
    const id: unknown = value[index];
    const element = typeof id === 'string' ? elements[id] : undefined;
    if (element === undefined) return failure('invalid_spec', `${path}/${index}`, 'Tile entry must name an element');
    if (value.indexOf(id) !== index) return failure('invalid_spec', `${path}/${index}`, 'Tile entries must be distinct');
    if (!(TILE_COMPONENT_TYPES as readonly string[]).includes(element.type)) {
      return failure('invalid_spec', `${path}/${index}`, `A ${element.type} cannot be a tile entry`);
    }
  }
  return { ok: true, value: value as string[] };
}
