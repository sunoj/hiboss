// Catalog v4 display contract: Steps, Timeline, Image, Tabs and Compare (docs/live-panels/catalog-v4.md).
// Exports their prop schemas, the bound-schema checks and the Tabs child-count rule.
// Dependencies: zod, schema-path helpers and the v3 tone list.

import { z } from 'zod';
import type { BindingIssue, SchemaLookup } from './display-v3.js';
import { isRecord } from './schema-paths.js';

export const V4_DISPLAY_TYPES = ['Steps', 'Timeline', 'Image', 'Tabs', 'Compare'] as const;
export const STEP_STATUSES = ['Pending', 'In progress', 'Blocked', 'Done'] as const;
export const MAX_TIMELINE_LIMIT = 50;

const pointer = z.string().min(1).refine((value) => value.startsWith('/'), 'must be a JSON Pointer');
const stateBinding = z.strictObject({ $state: pointer });
const text = z.string().min(1);
const textOrBinding = z.union([text, stateBinding]);
const choice = z.strictObject({ id: text, label: text });

function distinctIds(key: 'tabs' | 'options') {
  return (props: Record<string, unknown>, context: z.RefinementCtx): void => {
    const list = props[key];
    if (!Array.isArray(list)) return;
    const ids = list.map((item: { id: string }) => item.id);
    ids.forEach((id, index) => {
      if (ids.indexOf(id) !== index) context.addIssue({ code: 'custom', path: [key, index, 'id'], message: `Duplicate id "${id}"` });
    });
  };
}

const compareRow = z.strictObject({
  label: text,
  values: z.record(z.string().min(1), z.union([z.number().finite(), z.string(), z.null()])),
  better: z.enum(['higher', 'lower']).optional(),
  unit: z.string().optional(),
});
/** Rows are literal or bound; a union would report a bad row field at `rows` alone. */
const compareRows = z.array(compareRow).min(1);

export const v4PropSchemas = {
  Steps: z.strictObject({
    label: text, items: stateBinding, startedAt: textOrBinding.optional(), endedAt: textOrBinding.optional(),
  }),
  Timeline: z.strictObject({
    label: text, events: stateBinding, limit: z.number().int().min(1).max(MAX_TIMELINE_LIMIT).optional(),
  }),
  Image: z.strictObject({
    box: textOrBinding, alt: text, caption: z.string().min(1).optional(), fit: z.enum(['contain', 'cover']).optional(),
  }),
  Tabs: z.strictObject({ label: text, tabs: z.array(choice).min(2).max(6) }).superRefine(distinctIds('tabs')),
  Compare: z.strictObject({
    label: text,
    options: z.array(choice).min(2).max(3),
    rows: z.unknown(),
    recommend: z.strictObject({ id: text, reason: text }).optional(),
  }).superRefine(distinctIds('options')).superRefine((props, context) => {
    const rows = (Array.isArray(props.rows) ? compareRows : stateBinding).safeParse(props.rows);
    const issue = rows.success ? undefined : rows.error.issues[0];
    if (issue !== undefined) {
      const key = issue.code === 'unrecognized_keys' ? issue.keys.slice(0, 1) : [];
      context.addIssue({ code: 'custom', path: ['rows', ...issue.path, ...key], message: issue.message });
    }
    const ids = props.options.map((option) => option.id);
    if (props.recommend !== undefined && !ids.includes(props.recommend.id)) {
      context.addIssue({ code: 'custom', path: ['recommend', 'id'], message: `Unknown option id "${props.recommend.id}"` });
    }
  }),
} as const;

function pointerOf(binding: unknown): string | undefined {
  return isRecord(binding) && typeof binding.$state === 'string' ? binding.$state : undefined;
}

function hasType(node: unknown, wanted: string): boolean {
  if (!isRecord(node)) return false;
  return Array.isArray(node.type) ? node.type.includes(wanted) : node.type === wanted;
}

/** The bound array's item schema, when it is an object schema with properties. */
function rowProperties(binding: unknown, lookup: SchemaLookup): Record<string, unknown> | undefined {
  const node = lookup(pointerOf(binding) ?? '');
  if (!isRecord(node) || node.type !== 'array' || !isRecord(node.items)) return undefined;
  const items = node.items;
  return items.type === 'object' && isRecord(items.properties) ? items.properties : undefined;
}

function rowsIssue(prop: string, binding: unknown, lookup: SchemaLookup, fields: Record<string, string>): BindingIssue | undefined {
  const properties = rowProperties(binding, lookup);
  const described = Object.entries(fields).map(([name, type]) => `${name} (${type})`).join(' and ');
  const message = `${prop} must point to an array of objects with ${described}`;
  if (properties === undefined) return { prop, message };
  const ok = Object.entries(fields).every(([name, type]) => hasType(properties[name], type));
  return ok ? undefined : { prop, message };
}

function stringIssue(prop: string, value: unknown, lookup: SchemaLookup): BindingIssue | undefined {
  const target = pointerOf(value);
  if (target === undefined || hasType(lookup(target), 'string')) return undefined;
  return { prop, message: `${prop} must point to a string` };
}

/** The bound state behind the v4 props has the shape each component draws. */
export function v4BindingIssue(type: string, props: Readonly<Record<string, unknown>>, lookup: SchemaLookup): BindingIssue | undefined {
  switch (type) {
    case 'Steps':
      return rowsIssue('items', props.items, lookup, { title: 'string', status: 'string' })
        ?? stringIssue('startedAt', props.startedAt, lookup) ?? stringIssue('endedAt', props.endedAt, lookup);
    case 'Timeline':
      return rowsIssue('events', props.events, lookup, { at: 'string', label: 'string' });
    case 'Image':
      return stringIssue('box', props.box, lookup);
    case 'Compare':
      return pointerOf(props.rows) === undefined ? undefined
        : rowsIssue('rows', props.rows, lookup, { label: 'string', values: 'object' });
    default:
      return undefined;
  }
}

/** Tabs has exactly one child per tab. */
export function v4ChildrenIssue(type: string, props: Readonly<Record<string, unknown>>, children: readonly string[]): string | undefined {
  if (type !== 'Tabs' || !Array.isArray(props.tabs) || props.tabs.length === children.length) return undefined;
  return `Tabs needs one child per tab: ${props.tabs.length} tabs, ${children.length} children`;
}

/** A Steps or Timeline bound to rows of the declared shape is a state-backed visualization. */
export function isV4Visualization(type: string, props: Readonly<Record<string, unknown>>, lookup: SchemaLookup): boolean {
  return (type === 'Steps' || type === 'Timeline') && v4BindingIssue(type, props, lookup) === undefined;
}
