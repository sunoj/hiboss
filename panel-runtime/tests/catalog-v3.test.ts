// Catalog v3 acceptance: each v3 feature is rejected at version 2 and accepted at version 3,
// and malformed v3 documents fail at the same pointer in panel-runtime and the CLI.
// Dependencies: vitest, panel-runtime validators, the shared fixtures, and a built hiboss CLI.
/// <reference types="node" />

import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import boundChart from '../fixtures/bound-chart.json' with { type: 'json' };
import fleetMonitor from '../fixtures/examples/fleet-monitor.json' with { type: 'json' };
import { validateAnswerSchema, validateAnswers, validatePanelPublication } from '../src/index.js';

const repositoryRoot = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const cliBinary = join(process.env.CARGO_TARGET_DIR ?? join(repositoryRoot, 'cli/target'), 'debug/hiboss');

type Json = Record<string, any>;
type Edit = (document: Json) => void;

const series = { type: 'array', items: { type: ['number', 'null'] } };
const names = { type: 'array', items: { type: 'string' } };
const counts = { type: 'object', properties: { up: { type: 'integer' }, down: { type: 'integer' } }, additionalProperties: false };

/** bound-chart with a Stack root holding its chart and one more element. */
function withElement(element: Json, schema: Json = {}, state: Json = {}): Edit {
  return (document) => {
    const spec = document.spec;
    spec.elements.root = { type: 'Stack', props: { direction: 'vertical' }, children: ['main', 'extra'] };
    spec.elements.extra = { children: [], ...element };
    spec.root = 'root';
    Object.assign(document.stateSchema.properties.task.properties, schema);
    Object.assign(document.initialState.task, state);
  };
}

const distribution = (props: Json = {}): Edit => withElement({
  type: 'Distribution',
  props: { label: 'Boxes', segments: [{ id: 'up', label: 'up', tone: 'positive' }, { id: 'down', label: 'down', tone: 'muted' }], values: { $state: '/task/counts' }, ...props },
}, { counts }, { counts: { up: 3, down: 1 } });
const metric = (props: Json, schema: Json = {}, state: Json = {}): Edit => withElement({
  type: 'Metric', props: { label: 'Now', value: { $state: '/task/now' }, ...props },
}, { now: { type: 'number' }, ...schema }, { now: 4, ...state });
const line = (props: Json): Edit => (document) => { Object.assign(document.spec.elements.main.props, props); };
const bars = (props: Json, schema: Json = {}, state: Json = {}): Edit => withElement({
  type: 'BarChart', props: { label: 'Free', values: { $state: '/task/series' }, ...props },
}, schema, state);
const table = (column: Json): Edit => withElement({
  type: 'Table', props: { label: 'Boxes', columns: [{ id: 'state', label: 'State', ...column }], rows: [] },
});
const tile = (ids: unknown, extra?: Edit): Edit => (document) => { extra?.(document); document.spec.tile = ids; };

/** Each adds one v3 feature: [name, edit, pointer reported at version 2]. */
const features: readonly [string, Edit, string][] = [
  ['Distribution', distribution(), '/spec/elements/extra/type'],
  ['Metric trend', metric({ trend: { $state: '/task/series' } }), '/spec/elements/extra/props/trend'],
  ['Metric note', metric({ note: 'from yesterday' }), '/spec/elements/extra/props/note'],
  ['Metric tone', metric({ tone: 'warning' }), '/spec/elements/extra/props/tone'],
  ['LineChart window', line({ window: 60 }), '/spec/elements/main/props/window'],
  ['LineChart range', line({ min: 0, max: 40 }), '/spec/elements/main/props/min'],
  ['LineChart markLast', line({ markLast: false }), '/spec/elements/main/props/markLast'],
  ['BarChart categories', bars({ categories: { $state: '/task/names' } }, { names }, { names: ['a', 'b', 'c'] }), '/spec/elements/extra/props/categories'],
  ['BarChart orientation', bars({ orientation: 'horizontal' }), '/spec/elements/extra/props/orientation'],
  ['BarChart scale', bars({ scale: 'log' }), '/spec/elements/extra/props/scale'],
  ['BarChart threshold', bars({ threshold: { below: 5, tone: 'warning' } }), '/spec/elements/extra/props/threshold'],
  ['Table column kind', table({ kind: 'key' }), '/spec/elements/extra/props/columns/0/kind'],
  ['Table status tones', table({ kind: 'status', tones: { up: 'positive' }, detail: 'reason' }), '/spec/elements/extra/props/columns/0/kind'],
  ['spec.tile', tile(['main']), '/spec/tile'],
];

/** Malformed at version 3: [name, edit, pointer]. */
const invalid: readonly [string, Edit, string][] = [
  ['one segment', distribution({ segments: [{ id: 'up', label: 'up', tone: 'positive' }] }), '/spec/elements/extra/props/segments'],
  ['unknown tone', distribution({ segments: [{ id: 'up', label: 'up', tone: 'red' }, { id: 'down', label: 'down', tone: 'muted' }] }), '/spec/elements/extra/props/segments/0/tone'],
  ['duplicate segment', distribution({ segments: [{ id: 'up', label: 'up', tone: 'positive' }, { id: 'up', label: 'again', tone: 'muted' }] }), '/spec/elements/extra/props/segments/1/id'],
  ['headline outside segments', distribution({ headline: ['sideways'] }), '/spec/elements/extra/props/headline/0'],
  ['segment not in state', distribution({ segments: [{ id: 'up', label: 'up', tone: 'positive' }, { id: 'gone', label: 'gone', tone: 'muted' }] }), '/spec/elements/extra/props/values/$state'],
  ['values bound to a number', distribution({ values: { $state: '/task/now' } }), '/spec/elements/extra/props/values/$state'],
  ['trend bound to a number', metric({ trend: { $state: '/task/now' } }), '/spec/elements/extra/props/trend/$state'],
  ['categories bound to numbers', bars({ categories: { $state: '/task/series' } }), '/spec/elements/extra/props/categories/$state'],
  ['window above 120', line({ window: 121 }), '/spec/elements/main/props/window'],
  ['inverted range', line({ min: 10, max: 2 }), '/spec/elements/main/props/max'],
  ['threshold both ways', bars({ threshold: { below: 1, above: 9, tone: 'warning' } }), '/spec/elements/extra/props/threshold'],
  ['tones without status', table({ kind: 'text', tones: { up: 'positive' } }), '/spec/elements/extra/props/columns/0/tones'],
  ['tile of an unknown id', tile(['nowhere']), '/spec/tile/0'],
  ['tile of a Table', tile(['extra'], table({ kind: 'key' })), '/spec/tile/0'],
  ['tile repeats an id', tile(['main', 'main']), '/spec/tile/1'],
  ['tile of four', tile(['main', 'main', 'main', 'main']), '/spec/tile'],
  ['empty tile', tile([]), '/spec/tile'],
];

function build(edit: Edit, version: number): Json {
  const document = structuredClone(boundChart) as Json;
  edit(document);
  document.catalogVersion = version;
  return document;
}

/** "ok", or the document-rooted pointer of the first problem the server reports. */
function serverResult(document: Json): string {
  const publication = validatePanelPublication(document);
  if (!publication.ok) return publication.error.path;
  const schema = validateAnswerSchema(document.stateSchema);
  if (!schema.ok) return `/stateSchema${schema.error.path}`;
  const state = validateAnswers(schema.value, document.initialState);
  return state.ok ? 'ok' : `/initialState${state.error.path}`;
}

function cliResult(document: Json): string {
  const directory = mkdtempSync(join(tmpdir(), 'hiboss-catalog-v3-'));
  const file = join(directory, 'publication.json');
  writeFileSync(file, JSON.stringify(document));
  try {
    execFileSync(cliBinary, ['panel', 'validate', file], { cwd: repositoryRoot, env: process.env, stdio: ['ignore', 'pipe', 'pipe'], encoding: 'utf8' });
    return 'ok';
  } catch (error) {
    const stderr = typeof error === 'object' && error !== null && 'stderr' in error ? String(error.stderr) : '';
    const match = stderr.match(/Error: \S+ at (\/[^:]+):/);
    if (match?.[1] !== undefined) return match[1];
    throw new Error(`CLI validation did not report a pointer: ${stderr}`);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}

describe('catalog v3', () => {
  it('accepts the fleet monitor reference at version 3 only', () => {
    const fleet = { ...structuredClone(fleetMonitor), sessionId: 'session', targetBossId: 'boss' } as Json;
    expect(serverResult(fleet)).toBe('ok');
    expect(cliResult(fleet)).toBe('ok');
    expect(serverResult({ ...fleet, catalogVersion: 2 })).toBe('/spec/elements/states/type');
    // The CLI visits elements in key order, so a document with many v3 features names another first.
    expect(cliResult({ ...fleet, catalogVersion: 2 })).not.toBe('ok');
  });

  it.each(features)('%s is version 3', (_name, edit, pointer) => {
    expect(serverResult(build(edit, 3))).toBe('ok');
    expect(cliResult(build(edit, 3))).toBe('ok');
    expect(serverResult(build(edit, 2))).toBe(pointer);
    expect(cliResult(build(edit, 2))).toBe(pointer);
  });

  it.each(invalid)('rejects %s at the same pointer', (_name, edit, pointer) => {
    expect(serverResult(build(edit, 3))).toBe(pointer);
    expect(cliResult(build(edit, 3))).toBe(pointer);
  });

  it('names the version a v3 prop needs', () => {
    const result = validatePanelPublication(build(line({ window: 60 }), 2));
    expect(result.ok ? '' : result.error.message).toBe('"window" needs catalogVersion 3');
    const tiled = validatePanelPublication(build(tile(['main']), 2));
    expect(tiled.ok ? '' : tiled.error.message).toBe('"tile" needs catalogVersion 3');
  });
});
