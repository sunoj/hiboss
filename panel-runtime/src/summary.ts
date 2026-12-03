// Validates authored headlines, chart paths and completion semantics.
// Summary bindings resolve against the publication's producer schema.
import { failure, type ValidationResult } from './errors.js';
import { isRecord, schemaAtPath, schemaPaths } from './schema-paths.js';

export interface PanelSummaryValue {
  readonly path: string;
  readonly label: string;
  readonly unit?: string;
}

export interface PanelSummary {
  readonly completion?: 'checklist';
  readonly stage: string;
  readonly headline?: PanelSummaryValue;
  readonly secondary?: PanelSummaryValue;
  readonly series?: string;
}

function summaryValueSchema(value: unknown, path: string): ValidationResult<PanelSummaryValue> {
  if (!isRecord(value) || typeof value.path !== 'string' || !value.path.startsWith('/') || typeof value.label !== 'string' || !value.label.trim()) {
    return failure('invalid_spec', path, 'Summary value must have a JSON Pointer path and label');
  }
  if (value.unit !== undefined && typeof value.unit !== 'string') return failure('invalid_spec', `${path}/unit`, 'Summary unit must be a string');
  return { ok: true, value: { path: value.path, label: value.label, ...(value.unit === undefined ? {} : { unit: value.unit }) } };
}

function validateSummaryPath(path: string, stateSchema: unknown, summaryPath: string, requireArray: boolean): ValidationResult<true> {
  const parts = path.slice(1).split('/').map(part => part.replaceAll('~1', '/').replaceAll('~0', '~'));
  const node = schemaAtPath(stateSchema, parts);
  if (!isRecord(node) || !schemaPaths(stateSchema).includes(path)) return failure('invalid_spec', `${summaryPath}/path`, 'Summary path is not declared in stateSchema');
  const isArray = node.type === 'array';
  if (requireArray ? !isArray : isArray || node.type === 'object' || node.properties !== undefined) {
    return failure('invalid_spec', `${summaryPath}/path`, requireArray ? 'Summary series path must resolve to an array' : 'Summary value path must resolve to a scalar');
  }
  return { ok: true, value: true };
}

export function validatePanelSummary(value: unknown, stateSchema: unknown): ValidationResult<PanelSummary | undefined> {
  if (value === undefined) return { ok: true, value: undefined };
  if (!isRecord(value)) return failure('invalid_spec', '/summary', 'Summary must be an object');
  if (typeof value.stage !== 'string' || !value.stage.trim()) return failure('invalid_spec', '/summary/stage', 'Summary stage must be a non-empty string');
  if (value.completion !== undefined && value.completion !== 'checklist') {
    return failure('invalid_spec', '/summary/completion', 'Unknown completion rule');
  }
  const headline = value.headline === undefined ? undefined : summaryValueSchema(value.headline, '/summary/headline');
  if (headline !== undefined && !headline.ok) return headline;
  const secondary = value.secondary === undefined ? undefined : summaryValueSchema(value.secondary, '/summary/secondary');
  if (secondary !== undefined && !secondary.ok) return secondary;
  if (headline?.ok) {
    const path = validateSummaryPath(headline.value.path, stateSchema, '/summary/headline', false);
    if (!path.ok) return path;
  }
  if (secondary?.ok) {
    const path = validateSummaryPath(secondary.value.path, stateSchema, '/summary/secondary', false);
    if (!path.ok) return path;
  }
  if (value.series !== undefined) {
    if (typeof value.series !== 'string' || !value.series.startsWith('/')) return failure('invalid_spec', '/summary/series', 'Summary series must be a JSON Pointer');
    const path = validateSummaryPath(value.series, stateSchema, '/summary/series', true);
    if (!path.ok) return path;
  }
  return {
    ok: true,
    value: {
      stage: value.stage,
      ...(value.completion === 'checklist' ? { completion: value.completion } : {}),
      ...(headline?.ok ? { headline: headline.value } : {}),
      ...(secondary?.ok ? { secondary: secondary.value } : {}),
      ...(typeof value.series === 'string' ? { series: value.series } : {}),
    },
  };
}
