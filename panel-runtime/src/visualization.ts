// Identifies reachable state-backed visualizations for new display publications.
// Questionnaire specs are validated independently of publication.

import { isRecord, schemaAtPath } from './schema-paths.js';
import type { PanelElement, PanelSpec } from './spec.js';
import { isV4Visualization } from './display-v4.js';

function schemaFor(path: unknown, schema: unknown): Record<string, unknown> | undefined {
  if (typeof path !== 'string' || !path.startsWith('/')) return undefined;
  const parts = path.slice(1).split('/').map(part => part.replaceAll('~1', '/').replaceAll('~0', '~'));
  const node = schemaAtPath(schema, parts);
  return isRecord(node) ? node : undefined;
}

function boundSchema(binding: unknown, schema: unknown): Record<string, unknown> | undefined {
  return isRecord(binding) ? schemaFor(binding.$state, schema) : undefined;
}

function numeric(node?: Record<string, unknown>): boolean {
  const types = Array.isArray(node?.type) ? node.type : [node?.type];
  return types.some(t => t === 'number' || t === 'integer')
    && types.every(t => t === 'number' || t === 'integer' || t === 'null');
}

function textual(node: unknown): boolean {
  if (!isRecord(node)) return false;
  return Array.isArray(node.type) ? node.type.includes('string') : node.type === 'string';
}

function statusTable(props: PanelElement['props'], schema: unknown): boolean {
  const names = new Set(['status', 'state', 'result', '状态', '结果']);
  if (!Array.isArray(props.columns)) return false;
  return props.columns.some(column => {
    if (!isRecord(column) || typeof column.id !== 'string') return false;
    const named = [column.id, column.label].some(name => typeof name === 'string' && names.has(name.toLowerCase()));
    if (!named && column.kind !== 'status') return false;
    const key = column.id;
    if (Array.isArray(props.rows)) {
      return props.rows.some(row => isRecord(row) && textual(boundSchema(row[key], schema)));
    }
    const items = boundSchema(props.rowsBinding, schema)?.items;
    return isRecord(items) && isRecord(items.properties) && textual(items.properties[key]);
  });
}

function visual(element: PanelElement, schema: unknown): boolean {
  const { type, props } = element;
  if (type === 'Metric') return numeric(boundSchema(props.value, schema));
  if (type === 'Progress') {
    return numeric(boundSchema(props.value, schema)) && Number(props.max ?? 1) > Number(props.min ?? 0);
  }
  if (type === 'Table') return statusTable(props, schema);
  if (type === 'Distribution') return boundSchema(props.values, schema)?.type === 'object';
  if (isV4Visualization(type, props, (pointer) => schemaFor(pointer, schema))) return true;
  return (type === 'BarChart' || type === 'LineChart') && boundSchema(props.values, schema) !== undefined;
}

export function hasVisualization(spec: PanelSpec, schema: unknown, summarySeries: unknown): boolean {
  const series = schemaFor(summarySeries, schema);
  if (series?.type === 'array' && isRecord(series.items) && numeric(series.items)) return true;
  const pending = [spec.root];
  const visited = new Set<string>();
  while (pending.length) {
    const id = pending.pop()!;
    if (visited.has(id)) continue;
    visited.add(id);
    const element = spec.elements[id];
    if (!element) continue;
    if (visual(element, schema)) return true;
    pending.push(...element.children);
  }
  return false;
}
