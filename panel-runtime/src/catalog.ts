// Zod catalog for hiboss.panel versions 1 to 4 and its registered actions.
// Exports component schemas, per-version prop schemas and catalog metadata, and identity validation.
// Dependencies: zod, the v2 input and v3/v4 display schemas, and shared validation errors.

import { z } from 'zod';
import { failure, type ValidationResult } from './errors.js';
import { inputV2PropSchemas } from './inputs-v2.js';
import {
  barChartV3Shape, distributionPropSchema, hasOrderedRange, lineChartV3Shape, metricV3Shape, tableColumnV3,
} from './display-v3.js';
import { V4_DISPLAY_TYPES, v4PropSchemas } from './display-v4.js';

export const CATALOG_ID = 'hiboss.panel' as const;
/** The newest catalog version; every older one stays accepted. */
export const CATALOG_VERSION = 4 as const;
export const CATALOG_VERSIONS = [1, 2, 3, 4] as const;
export type CatalogVersion = (typeof CATALOG_VERSIONS)[number];
export const V1_COMPONENT_TYPES = [
  'Stack', 'Grid', 'Section', 'Text', 'Metric', 'Progress', 'Status', 'Table',
  'LineChart', 'BarChart', 'TextInput', 'TextArea', 'NumberInput', 'Select',
  'MultiSelect', 'Toggle', 'Slider', 'Button',
] as const;
export const V2_INPUT_TYPES = ['RankedChoice', 'ItemReview'] as const;
export const V3_DISPLAY_TYPES = ['Distribution'] as const;
export { V4_DISPLAY_TYPES };
export const COMPONENT_TYPES = [...V1_COMPONENT_TYPES, ...V2_INPUT_TYPES, ...V3_DISPLAY_TYPES, ...V4_DISPLAY_TYPES] as const;
export type ComponentType = (typeof COMPONENT_TYPES)[number];
export type V2InputType = (typeof V2_INPUT_TYPES)[number];
export const ACTION_NAMES = ['submitRequest', 'openPanel'] as const;
export type ActionName = (typeof ACTION_NAMES)[number];

const pointer = z.string().min(1).refine((value) => value.startsWith('/'), 'must be a JSON Pointer');
const binding = z.union([
  z.strictObject({ $state: pointer }),
  z.strictObject({ $bindState: pointer }),
  z.strictObject({ $item: pointer }),
  z.strictObject({ $index: z.number().int().nonnegative() }),
  z.strictObject({ $bindItem: pointer }),
]);
const textValue = z.union([z.string(), binding]);
const finiteNumber = z.number().finite();
const option = z.strictObject({
  id: z.string().min(1),
  label: z.string().min(1),
  description: z.string().optional(),
});
const sharedLabel = { label: z.string().min(1) };
const chartValues = z.union([
  z.array(z.union([finiteNumber, z.null()])),
  z.strictObject({ $state: pointer }),
]);

export const componentPropSchemas = {
  Stack: z.strictObject({ direction: z.enum(['vertical', 'horizontal']), gap: finiteNumber.nonnegative().optional() }),
  Grid: z.strictObject({ columns: z.number().int().positive(), gap: finiteNumber.nonnegative().optional() }),
  Section: z.strictObject({ ...sharedLabel, description: z.string().optional(), collapsible: z.boolean().optional() }),
  Text: z.strictObject({ text: textValue, tone: z.enum(['default', 'muted', 'positive', 'warning', 'danger']).optional() }),
  Metric: z.strictObject({ ...sharedLabel, value: z.union([finiteNumber, z.string(), binding]), unit: z.string().optional(), missingText: z.string().optional() }),
  Progress: z.strictObject({ ...sharedLabel, value: z.union([finiteNumber, binding]), min: finiteNumber.optional(), max: finiteNumber.optional() }),
  Status: z.strictObject({ ...sharedLabel, status: z.enum(['pending', 'active', 'success', 'warning', 'error']), message: z.string().optional() }),
  Table: z.strictObject({
    ...sharedLabel,
    columns: z.array(z.strictObject({ id: z.string().min(1), label: z.string().min(1) })).min(1),
    rows: z.array(z.record(z.string(), z.unknown())).optional(),
    rowsBinding: binding.optional(),
  }),
  LineChart: z.strictObject({ label: z.string().optional(), values: chartValues, unit: z.string().optional() }),
  BarChart: z.strictObject({ label: z.string().optional(), values: chartValues, unit: z.string().optional() }),
  TextInput: z.strictObject({ ...sharedLabel, value: binding, placeholder: z.string().optional(), minLength: z.number().int().nonnegative().optional(), maxLength: z.number().int().nonnegative().optional() }),
  TextArea: z.strictObject({ ...sharedLabel, value: binding, placeholder: z.string().optional(), rows: z.number().int().positive().optional(), minLength: z.number().int().nonnegative().optional(), maxLength: z.number().int().nonnegative().optional() }),
  NumberInput: z.strictObject({ ...sharedLabel, value: binding, min: finiteNumber.optional(), max: finiteNumber.optional(), step: finiteNumber.positive().optional() }),
  Select: z.strictObject({ ...sharedLabel, value: binding, options: z.array(option).min(1), placeholder: z.string().optional() }),
  MultiSelect: z.strictObject({ ...sharedLabel, value: binding, options: z.array(option).min(1) }),
  Toggle: z.strictObject({ ...sharedLabel, value: binding, description: z.string().optional() }),
  Slider: z.strictObject({ ...sharedLabel, value: binding, min: finiteNumber, max: finiteNumber, step: finiteNumber.positive().optional() }),
  Button: z.strictObject({ label: z.string().min(1), variant: z.enum(['primary', 'secondary', 'danger']).optional(), disabled: z.boolean().optional() }),
  ...inputV2PropSchemas,
  Distribution: distributionPropSchema,
  ...v4PropSchemas,
} as const;

/** Version 3 widens these components; versions 1 and 2 keep the strict schemas above. */
const v3PropSchemas = {
  Metric: componentPropSchemas.Metric.extend(metricV3Shape),
  LineChart: componentPropSchemas.LineChart.extend(lineChartV3Shape)
    .refine(hasOrderedRange, { message: 'min must be below max', path: ['max'] }),
  BarChart: componentPropSchemas.BarChart.extend(barChartV3Shape),
  Table: componentPropSchemas.Table.extend({ columns: z.array(tableColumnV3).min(1) }),
} as const;

export function propSchemaFor(type: ComponentType, version: CatalogVersion): z.ZodType {
  if (version >= 3 && type in v3PropSchemas) return v3PropSchemas[type as keyof typeof v3PropSchemas];
  return componentPropSchemas[type];
}

/** The first catalog version that has the component. */
export function introducedIn(type: ComponentType): CatalogVersion {
  if ((V4_DISPLAY_TYPES as readonly string[]).includes(type)) return 4;
  if ((V3_DISPLAY_TYPES as readonly string[]).includes(type)) return 3;
  return (V2_INPUT_TYPES as readonly string[]).includes(type) ? 2 : 1;
}

export const registeredActions = {
  submitRequest: z.strictObject({}),
  openPanel: z.strictObject({ panelId: z.string().min(1) }),
} as const;

export interface CatalogManifest {
  readonly catalogId: typeof CATALOG_ID;
  readonly catalogVersion: CatalogVersion;
  readonly components: readonly ComponentType[];
  readonly actions: readonly ActionName[];
}

export function catalogManifestFor(version: CatalogVersion): CatalogManifest {
  return {
    catalogId: CATALOG_ID,
    catalogVersion: version,
    components: COMPONENT_TYPES.filter((type) => introducedIn(type) <= version),
    actions: ACTION_NAMES,
  };
}

export const catalogManifest: CatalogManifest = catalogManifestFor(CATALOG_VERSION);

export function validateCatalogIdentity(catalogId: unknown, catalogVersion: unknown): ValidationResult<CatalogManifest> {
  if (catalogId !== CATALOG_ID) return failure('unsupported_catalog', '/catalogId', `Unsupported catalog "${String(catalogId)}"`);
  if (!(CATALOG_VERSIONS as readonly unknown[]).includes(catalogVersion)) return failure('unsupported_catalog', '/catalogVersion', `Unsupported catalog version "${String(catalogVersion)}"`);
  return { ok: true, value: catalogManifestFor(catalogVersion as CatalogVersion) };
}

export function isComponentType(value: string, version: CatalogVersion = CATALOG_VERSION): value is ComponentType {
  return (catalogManifestFor(version).components as readonly string[]).includes(value);
}

export function isActionName(value: string): value is ActionName {
  return (ACTION_NAMES as readonly string[]).includes(value);
}

export type BindingExpression =
  | { readonly $state: string }
  | { readonly $bindState: string }
  | { readonly $item: string }
  | { readonly $index: number }
  | { readonly $bindItem: string };
