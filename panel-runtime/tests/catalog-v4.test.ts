// Catalog v4 acceptance: the agent-task fixture is accepted at version 4 and refused at version 3,
// each malformed v4 document fails at its pointer, and message cards accept the v4 components.
// Dependencies: vitest, panel-runtime validators and the agent-task fixture.

import { cliResult } from './catalog-cli.js';
import { describe, expect, it } from 'vitest';
import taskProgress from '../fixtures/examples/task-progress.json' with { type: 'json' };
import agentTask from '../fixtures/examples/agent-task.json' with { type: 'json' };
import { validateMessageCard, validatePanelPublication } from '../src/index.js';

type Json = Record<string, any>;

function fixture(edit?: (document: Json) => void): Json {
  const document = structuredClone(agentTask) as Json;
  edit?.(document);
  return document;
}

function pointerOf(document: Json): string | undefined {
  const result = validatePanelPublication(document);
  return result.ok ? undefined : result.error.path;
}

const elements = (document: Json): Json => document.spec.elements;
const task = (document: Json): Json => document.stateSchema.properties.task.properties;

describe('catalog v4', () => {
  it('accepts the agent-task card at version 4', () => {
    expect(validatePanelPublication(fixture())).toMatchObject({ ok: true });
  });

  it('accepts the default work card', () => {
    expect(validatePanelPublication(structuredClone(taskProgress))).toMatchObject({ ok: true });
  });

  it('refuses each v4 component at version 3 by name', () => {
    const result = validatePanelPublication(fixture((document) => { document.catalogVersion = 3; }));
    expect(result).toMatchObject({ ok: false, error: { message: expect.stringContaining('needs catalogVersion 4') } });
  });

  const malformed: readonly [string, (document: Json) => void, string][] = [
    ['Steps rows without a status', (d) => { delete task(d).items.items.properties.status; }, '/spec/elements/steps/props/items/$state'],
    ['Steps bound to a series', (d) => { task(d).items = { type: 'array', items: { type: 'number' } }; }, '/spec/elements/steps/props/items/$state'],
    ['Steps startedAt bound to a number', (d) => { task(d).startedAt = { type: 'number' }; }, '/spec/elements/steps/props/startedAt/$state'],
    ['Timeline events without at', (d) => { delete task(d).events.items.properties.at; }, '/spec/elements/log/props/events/$state'],
    ['Timeline limit past 50', (d) => { elements(d).log.props.limit = 51; }, '/spec/elements/log/props/limit'],
    ['Image without alt', (d) => { delete elements(d).shot.props.alt; }, '/spec/elements/shot/props/alt'],
    ['Image with a URL prop', (d) => { elements(d).shot.props.url = 'https://example.com/a.png'; }, '/spec/elements/shot/props/url'],
    ['Image box bound to a number', (d) => { task(d).screenshot = { type: 'number' }; }, '/spec/elements/shot/props/box/$state'],
    ['Tabs with one tab', (d) => { elements(d).views.props.tabs = [{ id: 'log', label: 'Log' }]; }, '/spec/elements/views/props/tabs'],
    ['Tabs with duplicate ids', (d) => { elements(d).views.props.tabs[1].id = 'log'; }, '/spec/elements/views/props/tabs/1/id'],
    ['Tabs with a child missing', (d) => { elements(d).views.children.pop(); }, '/spec/elements/views/children'],
    ['Compare with four options', (d) => {
      elements(d).plans.props.options.push({ id: 'c', label: 'C' }, { id: 'd', label: 'D' });
    }, '/spec/elements/plans/props/options'],
    ['Compare recommending an unknown option', (d) => { elements(d).plans.props.recommend.id = 'nope'; }, '/spec/elements/plans/props/recommend/id'],
    ['Compare row with an unknown field', (d) => { elements(d).plans.props.rows[1].colour = 'red'; }, '/spec/elements/plans/props/rows/1/colour'],
    ['Compare rows bound to nothing declared', (d) => { elements(d).plans.props.rows = { $state: '/task/nope' }; }, '/spec/elements/plans/props/rows/$state'],
    ['Compare row with a bad better', (d) => { elements(d).plans.props.rows[0].better = 'bigger'; }, '/spec/elements/plans/props/rows/0/better'],
  ];

  it.each(malformed)('%s fails at its pointer', (_name, edit, pointer) => {
    expect(pointerOf(fixture(edit))).toBe(pointer);
  });

  describe('CLI parity', () => {
    function publication(edit?: (document: Json) => void): Json {
      return { ...fixture(edit), sessionId: 'session', taskKey: 'agent-task', targetBossId: 'boss' };
    }

    it('accepts agent-task at version 4 and refuses its v4 elements at version 3', () => {
      const document = publication();
      expect(cliResult(document)).toBe('ok');
      // The CLI visits elements in key order, so the first v4 element may differ.
      expect(cliResult({ ...document, catalogVersion: 3 })).toMatch(/^\/spec\/elements\/[^/]+\/type$/);
    });

    it.each(malformed)('rejects %s at the same pointer', (_name, edit, pointer) => {
      expect(cliResult(publication(edit))).toBe(pointer);
    });

    it.each(['steps', 'log'])('accepts %s as the only visualization', (id) => {
      const document = publication();
      document.spec = { root: id, elements: { [id]: elements(document)[id] } };
      expect(pointerOf(document)).toBeUndefined();
      expect(cliResult(document)).toBe('ok');
    });

    it('checks the declared shape of bound comparison rows', () => {
      const document = publication();
      elements(document).plans.props.rows = { $state: '/task/rows' };
      const properties = { label: { type: 'string' }, values: { type: 'object' } };
      task(document).rows = { type: 'array', items: { type: 'object', properties } };
      document.initialState.task.rows = [];
      expect(pointerOf(document)).toBeUndefined();
      expect(cliResult(document)).toBe('ok');
      properties.values.type = 'number';
      expect(pointerOf(document)).toBe('/spec/elements/plans/props/rows/$state');
      expect(cliResult(document)).toBe(pointerOf(document));
    });
  });

  it('counts a Steps element bound to checklist rows as the visualization', () => {
    const document = fixture((d) => {
      d.spec.root = 'steps';
      for (const id of ['main', 'views', 'log', 'shot', 'plans']) delete elements(d)[id];
    });
    expect(validatePanelPublication(document)).toMatchObject({ ok: true });
  });

  it('lets a Steps element be the wall tile', () => {
    expect(fixture().spec.tile).toEqual(['steps']);
    const refused = fixture((d) => { d.spec.tile = ['views']; });
    expect(pointerOf(refused)).toBe('/spec/tile/0');
  });
});

describe('message cards at catalog v4', () => {
  const body = (spec: Json, state: Json = {}): Json => ({ catalogVersion: 4, spec, state });

  it('accepts a finished task with its steps, log and comparison', () => {
    const card = body({
      root: 'main',
      elements: {
        main: { type: 'Tabs', props: { label: 'Release', tabs: [{ id: 's', label: 'Steps' }, { id: 'l', label: 'Log' }] }, children: ['steps', 'log'] },
        steps: { type: 'Steps', props: { label: 'Release', items: { $state: '/items' }, startedAt: '2026-12-21T07:00:00Z', endedAt: '2026-12-21T07:09:00Z' }, children: [] },
        log: { type: 'Timeline', props: { label: 'Deploy', events: { $state: '/events' } }, children: [] },
      },
    }, {
      items: [{ title: 'Build', status: 'Done', agent: 'codex' }, { title: 'Deploy', status: 'Done', retries: 1 }],
      events: [{ at: '2026-12-21T07:09:00Z', label: 'Worker live', tone: 'positive' }],
    });
    expect(validateMessageCard(card)).toMatchObject({ ok: true });
  });

  it('types an empty step list from the component that binds it', () => {
    const card = body({
      root: 'steps',
      elements: { steps: { type: 'Steps', props: { label: 'Plan', items: { $state: '/items' } }, children: [] } },
    }, { items: [] });
    expect(validateMessageCard(card)).toMatchObject({ ok: true });
  });

  it('accepts an image with a literal Box id and a literal comparison', () => {
    const card = body({
      root: 'main',
      elements: {
        main: { type: 'Stack', props: { direction: 'vertical' }, children: ['shot', 'plans'] },
        shot: { type: 'Image', props: { box: 'bx_1', alt: 'The new page' }, children: [] },
        plans: { type: 'Compare', props: { label: 'Where', options: [{ id: 'a', label: 'A' }, { id: 'b', label: 'B' }], rows: [{ label: 'Cost', values: { a: 1, b: null }, better: 'lower' }] }, children: [] },
      },
    });
    expect(validateMessageCard(card)).toMatchObject({ ok: true });
  });

  it('refuses a card whose only content is tabs of text', () => {
    const card = body({
      root: 'main',
      elements: {
        main: { type: 'Tabs', props: { label: 'Notes', tabs: [{ id: 'a', label: 'A' }, { id: 'b', label: 'B' }] }, children: ['a', 'b'] },
        a: { type: 'Text', props: { text: 'one' }, children: [] },
        b: { type: 'Text', props: { text: 'two' }, children: [] },
      },
    });
    expect(validateMessageCard(card)).toMatchObject({ ok: false });
  });

  it('refuses the v4 components at catalog version 3', () => {
    const card = { ...body({
      root: 'shot', elements: { shot: { type: 'Image', props: { box: 'bx_1', alt: 'A' }, children: [] } },
    }), catalogVersion: 3 };
    expect(validateMessageCard(card)).toMatchObject({ ok: false, error: { message: expect.stringContaining('catalogVersion 4') } });
  });
});
