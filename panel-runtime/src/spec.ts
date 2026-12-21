// Validates catalog panel trees, bindings, actions, limits, and safe pointers.
// Exports panel spec types and validatePanelSpec.
// Dependencies: zod, catalog schemas, and shared validation errors.

import { isRecord, schemaAtPath, schemaPaths } from './schema-paths.js';
import { validatePanelSummary } from './summary.js';
import { hasVisualization } from './visualization.js';
import { validateChecklist } from './checklist.js';
import { z } from 'zod';
import { isSeriesSchema, v3BindingIssue, validateTile } from './display-v3.js';
import { v4BindingIssue, v4ChildrenIssue } from './display-v4.js';
import {
  CATALOG_VERSIONS,
  introducedIn,
  isActionName,
  isComponentType,
  propSchemaFor,
  type CatalogVersion,
  registeredActions,
  type ActionName,
  type BindingExpression,
  type ComponentType,
} from './catalog.js';
import { failure, type ValidationIssue, type ValidationResult } from './errors.js';

export const MAX_SPEC_ELEMENTS = 200;
export const MAX_SPEC_DEPTH = 12;

export interface PanelElement {
  readonly type: ComponentType;
  readonly props: Readonly<Record<string, unknown>>;
  readonly children: readonly string[];
  readonly on?: Readonly<Record<string, PanelAction>>;
}

export interface PanelAction {
  readonly action: ActionName;
  readonly params?: Readonly<Record<string, unknown>>;
}

export interface PanelSpec {
  readonly root: string;
  readonly elements: Readonly<Record<string, PanelElement>>;
  /** Catalog v3: the element ids the wall tile shows, hero first. */
  readonly tile?: readonly string[];
}

export interface SpecValidationOptions {
  /** The publication's declared catalog version; newer components and props need it. Defaults to 1. */
  readonly catalogVersion?: CatalogVersion;
  readonly declaredPaths?: readonly string[];
  readonly stateSchema?: unknown;
  readonly pathPrefix?: string;
}

const elementKeys = new Set(['type', 'props', 'children', 'on']);
const actionKeys = new Set(['action', 'params']);
const dangerousSegments = new Set(['__proto__', 'prototype', 'constructor']);

function pointerPath(path: readonly (string | number)[]): string {
  return path.length === 0 ? '' : `/${path.map((part) => String(part).replaceAll('~', '~0').replaceAll('/', '~1')).join('/')}`;
}

function zodIssuePath(error: z.ZodError, base: string): string {
  const issue = error.issues[0];
  if (issue === undefined) return base;
  if (issue.code === 'unrecognized_keys' && issue.keys[0] !== undefined) return `${base}${pointerPath(issue.path.map(String))}/${issue.keys[0]}`;
  return `${base}${pointerPath(issue.path.map(String))}`;
}

function decodePointer(pointer: string): string[] | ValidationIssue {
  if (!pointer.startsWith('/')) return { code: 'invalid_spec', path: '', message: 'Binding must be a JSON Pointer' };
  const segments = pointer.slice(1).split('/').map((segment) => {
    let decoded = '';
    for (let index = 0; index < segment.length; index += 1) {
      const character = segment[index];
      if (character !== '~') {
        decoded += character;
        continue;
      }
      const escape = segment[index + 1];
      if (escape !== '0' && escape !== '1') return undefined;
      decoded += escape === '0' ? '~' : '/';
      index += 1;
    }
    return decoded;
  });
  if (segments.some((segment) => segment === undefined)) {
    return { code: 'invalid_spec', path: pointer, message: 'Binding contains an invalid JSON Pointer escape' };
  }
  const decoded = segments as string[];
  const dangerous = decoded.find((segment) => dangerousSegments.has(segment));
  return dangerous === undefined
    ? decoded
    : { code: 'invalid_spec', path: pointer, message: `Dangerous JSON Pointer segment "${dangerous}"` };
}

function validateBinding(value: unknown, path: string, declaredPaths: ReadonlySet<string>): ValidationResult<BindingExpression> {
  const parsed = z.union([
    z.strictObject({ $state: z.string() }),
    z.strictObject({ $bindState: z.string() }),
    z.strictObject({ $item: z.string() }),
    z.strictObject({ $index: z.number().int().nonnegative() }),
    z.strictObject({ $bindItem: z.string() }),
  ]).safeParse(value);
  if (!parsed.success) return failure('invalid_spec', path, 'Binding must use one supported expression');
  const expression = parsed.data as BindingExpression;
  const expressionKey = Object.keys(expression)[0] ?? '';
  const pointerValue = '$index' in expression ? undefined : Object.values(expression)[0];
  if (typeof pointerValue !== 'string') return { ok: true, value: expression };
  const decoded = decodePointer(pointerValue);
  if (!Array.isArray(decoded)) return { ok: false, error: { ...decoded, path: `${path}/${expressionKey}` } };
  if (!declaredPaths.has(pointerValue)) return failure('invalid_spec', `${path}/${expressionKey}`, 'Binding path is not declared');
  return { ok: true, value: expression };
}

function validateChartBinding(value: unknown, path: string, declaredPaths: ReadonlySet<string>, stateSchema: unknown): ValidationResult<BindingExpression> {
  const bindingResult = validateBinding(value, path, declaredPaths);
  if (!bindingResult.ok) return bindingResult;
  if (!isRecord(value) || typeof value.$state !== 'string') return failure('invalid_spec', path, 'Chart values must use a $state binding');
  const decoded = decodePointer(value.$state);
  if (!Array.isArray(decoded)) return { ok: false, error: { ...decoded, path: `${path}/$state` } };
  if (!isSeriesSchema(schemaAtPath(stateSchema, decoded))) return failure('invalid_spec', `${path}/$state`, 'Chart binding must point to an array of numbers or nulls');
  return bindingResult;
}

function validateAction(value: unknown, path: string): ValidationResult<PanelAction> {
  if (!isRecord(value) || Object.keys(value).some((key) => !actionKeys.has(key)) || typeof value.action !== 'string') {
    return failure('invalid_spec', path, 'Action binding is malformed');
  }
  if (!isActionName(value.action)) return failure('invalid_spec', `${path}/action`, `Unknown action "${value.action}"`);
  if (value.params !== undefined && !isRecord(value.params)) return failure('invalid_spec', `${path}/params`, 'Action params must be an object');
  const params = value.params;
  const schema = registeredActions[value.action];
  if (params !== undefined && !schema.safeParse(params).success) {
    return failure('invalid_spec', `${path}/params`, `Invalid params for action "${value.action}"`);
  }
  return params === undefined ? { ok: true, value: { action: value.action } } : { ok: true, value: { action: value.action, params } };
}

function validateElement(value: unknown, path: string, declaredPaths: ReadonlySet<string>, stateSchema: unknown, version: CatalogVersion): ValidationResult<PanelElement> {
  if (!isRecord(value)) return failure('invalid_spec', path, 'Element must be an object');
  const unknownKey = Object.keys(value).find((key) => !elementKeys.has(key));
  if (unknownKey !== undefined) return failure('invalid_spec', `${path}/${unknownKey}`, 'Unknown element property');
  if (typeof value.type !== 'string' || !isComponentType(value.type)) return failure('invalid_spec', `${path}/type`, `Unknown component "${String(value.type)}"`);
  if (!isComponentType(value.type, version)) return failure('invalid_spec', `${path}/type`, `"${value.type}" needs catalogVersion ${introducedIn(value.type)}`);
  if (!isRecord(value.props)) return failure('invalid_spec', `${path}/props`, 'Component props must be an object');
  const propsIssue = validateProps(value.type, value.props, version, `${path}/props`);
  if (propsIssue !== undefined) return propsIssue;
  if ((value.type === 'LineChart' || value.type === 'BarChart') && isRecord(value.props) && isRecord(value.props.values)) {
    const bindingResult = validateChartBinding(value.props.values, `${path}/props/values`, declaredPaths, stateSchema);
    if (!bindingResult.ok) return bindingResult;
  }
  if (!Array.isArray(value.children) || value.children.some((child) => typeof child !== 'string')) return failure('invalid_spec', `${path}/children`, 'Children must be string element IDs');
  const actions: Record<string, PanelAction> = Object.create(null) as Record<string, PanelAction>;
  if (value.on !== undefined) {
    if (!isRecord(value.on)) return failure('invalid_spec', `${path}/on`, 'Element actions must be an object');
    for (const [event, action] of Object.entries(value.on)) {
      const validated = validateAction(action, `${path}/on/${event}`);
      if (!validated.ok) return validated;
      actions[event] = validated.value;
    }
  }
  for (const [key, prop] of Object.entries(value.props)) {
    if (isRecord(prop) && Object.keys(prop).some((name) => name.startsWith('$'))) {
      const bindingResult = validateBinding(prop, `${path}/props/${key}`, declaredPaths);
      if (!bindingResult.ok) return bindingResult;
    }
  }
  const lookup = (pointer: string): unknown => {
    const decoded = decodePointer(pointer);
    return Array.isArray(decoded) ? schemaAtPath(stateSchema, decoded) : undefined;
  };
  const bound = v3BindingIssue(value.type, value.props, lookup) ?? v4BindingIssue(value.type, value.props, lookup);
  if (bound !== undefined) return failure('invalid_spec', `${path}/props/${bound.prop}/$state`, bound.message);
  const childIssue = v4ChildrenIssue(value.type, value.props, value.children as string[]);
  if (childIssue !== undefined) return failure('invalid_spec', `${path}/children`, childIssue);
  return value.on === undefined
    ? { ok: true, value: { type: value.type, props: value.props, children: value.children } }
    : { ok: true, value: { type: value.type, props: value.props, children: value.children, on: actions } };
}

/** A prop that only a newer catalog version has is named as such, not as an unknown key. */
function validateProps(type: ComponentType, props: Record<string, unknown>, version: CatalogVersion, path: string): ValidationResult<never> | undefined {
  const parsed = propSchemaFor(type, version).safeParse(props);
  if (parsed.success) return undefined;
  const issue = parsed.error.issues[0];
  const issuePath = zodIssuePath(parsed.error, path);
  if (version < 3 && issue?.code === 'unrecognized_keys' && propSchemaFor(type, 3).safeParse(props).success) {
    return failure('invalid_spec', issuePath, `"${issue.keys[0] ?? ''}" needs catalogVersion 3`);
  }
  return failure('invalid_spec', issuePath, issue?.message ?? 'Invalid component props');
}

function checkTree(spec: PanelSpec, pathPrefix = ''): ValidationResult<PanelSpec> {
  const colors = new Map<string, 'visiting' | 'done'>();
  const visit = (id: string, depth: number, parentPath: string): ValidationResult<PanelSpec> => {
    if (depth > MAX_SPEC_DEPTH) return failure('invalid_spec', parentPath, `Tree depth exceeds ${MAX_SPEC_DEPTH}`);
    const color = colors.get(id);
    if (color === 'visiting') return failure('invalid_spec', parentPath, 'Panel tree contains a cycle');
    if (color === 'done') return { ok: true, value: spec };
    const element = spec.elements[id];
    if (element === undefined) return failure('invalid_spec', parentPath, `Unknown child element "${id}"`);
    colors.set(id, 'visiting');
    for (let index = 0; index < element.children.length; index += 1) {
      const child = element.children[index];
      if (child === undefined) return failure('invalid_spec', pathPrefix ? `${pathPrefix}/elements/${id}/children/${index}` : `${parentPath}/children/${index}`, 'Child ID is missing');
      const childPath = pathPrefix ? `${pathPrefix}/elements/${child}/children` : `/elements/${id}/children/${index}`;
      const result = visit(child, depth + 1, childPath);
      if (!result.ok) return result;
    }
    colors.set(id, 'done');
    return { ok: true, value: spec };
  };
  return visit(spec.root, 1, pathPrefix ? `${pathPrefix}/elements/${spec.root}/children` : '/root');
}

export function validatePanelSpec(value: unknown, options: SpecValidationOptions = {}): ValidationResult<PanelSpec> {
  const pathPrefix = options.pathPrefix ?? '';
  if (!isRecord(value)) return failure('invalid_spec', pathPrefix, 'Panel spec must be an object');
  if (typeof value.root !== 'string' || value.root.length === 0) return failure('invalid_spec', `${pathPrefix}/root`, 'Panel root must be a non-empty ID');
  if (!isRecord(value.elements)) return failure('invalid_spec', `${pathPrefix}/elements`, 'Panel elements must be an object');
  const elementIds = Object.keys(value.elements);
  if (elementIds.length > MAX_SPEC_ELEMENTS) return failure('invalid_spec', `${pathPrefix}/elements`, `Panel exceeds ${MAX_SPEC_ELEMENTS} elements`);
  const declaredPaths = new Set([...schemaPaths(options.stateSchema), ...(options.declaredPaths ?? [])]);
  const elements: Record<string, PanelElement> = Object.create(null) as Record<string, PanelElement>;
  for (const id of elementIds) {
    const result = validateElement(value.elements[id], `${pathPrefix}/elements/${id}`, declaredPaths, options.stateSchema, options.catalogVersion ?? 1);
    if (!result.ok) return result;
    elements[id] = result.value;
  }
  const tile = validateTile(value.tile, elements, options.catalogVersion ?? 1, `${pathPrefix}/tile`);
  if (!tile.ok) return tile;
  const spec: PanelSpec = tile.value === undefined ? { root: value.root, elements } : { root: value.root, elements, tile: tile.value };
  if (elements[spec.root] === undefined) return failure('invalid_spec', pathPrefix ? `${pathPrefix}/elements/${spec.root}/children` : '/root', `Root element "${spec.root}" does not exist`);
  return checkTree(spec, pathPrefix);
}

export function validatePanelPublication(value: unknown): ValidationResult<PanelSpec> {
  if (!isRecord(value)) return failure('invalid_spec', '', 'Panel publication must be an object');
  const summary = validatePanelSummary(value.summary, value.stateSchema);
  if (!summary.ok) return summary;
  if (summary.value?.completion === 'checklist') {
    const task = isRecord(value.initialState) ? value.initialState.task : undefined;
    const checked = validateChecklist(task, '/initialState/task');
    if (!checked.ok) return checked;
  }
  const catalogVersion = (CATALOG_VERSIONS as readonly unknown[]).includes(value.catalogVersion)
    ? value.catalogVersion as CatalogVersion : 1;
  const parsed = validatePanelSpec(value.spec, { stateSchema: value.stateSchema, pathPrefix: '/spec', catalogVersion });
  if (!parsed.ok) return parsed;
  if (!hasVisualization(parsed.value, value.stateSchema, summary.value?.series)) {
    return failure('invalid_spec', '/spec/elements',
      'Display cards require a state-backed series, progress, numeric metric or status table');
  }
  return parsed;
}
