// Message cards: the shared fence case table, card validation, limits and placeholder text.
// Dependencies: vitest, panel-runtime and fixtures/message-cards.
/// <reference types="node" />

import { describe, expect, it } from 'vitest';
import fences from '../fixtures/message-cards/fences.json' with { type: 'json' };
import report from '../fixtures/message-cards/report.json' with { type: 'json' };
import {
  MAX_CARD_BYTES, messageCardsAsText, scanCardFences, validateMessageCard, validateMessageCards,
} from '../src/index.js';

type Json = Record<string, any>;
const fence = (card: unknown): string => `\`\`\`hiboss-card\n${JSON.stringify(card)}\n\`\`\``;
const clone = (): Json => structuredClone(report) as Json;
const chart = (values: unknown, extra: Json = {}): Json => ({
  catalogVersion: 3,
  spec: { root: 'c', elements: { c: { type: 'LineChart', props: { label: 'p95', values, ...extra }, children: [] } } },
});

describe('fence scanner', () => {
  for (const testCase of fences.cases) {
    it(testCase.name, () => {
      const found = scanCardFences(testCase.source).map((item) => ({ body: item.body, closed: item.endLine !== null }));
      expect(found).toEqual(testCase.cards);
    });
  }
});

describe('validateMessageCard', () => {
  it('accepts the reference report card', () => {
    expect(validateMessageCard(report)).toMatchObject({ ok: true });
  });

  it('accepts literal chart values without state', () => {
    const card = chart([1, null, 3]);
    card.catalogVersion = 1;
    expect(validateMessageCard(card)).toMatchObject({ ok: true });
  });

  it('binds a series from derived state, and an empty series by its prop', () => {
    expect(validateMessageCard({ ...chart({ $state: '/p95' }), state: { p95: [1, null, 2] } })).toMatchObject({ ok: true });
    expect(validateMessageCard({ ...chart({ $state: '/p95' }), state: { p95: [] } })).toMatchObject({ ok: true });
  });

  it('refuses a series bound to strings at the binding pointer', () => {
    const result = validateMessageCard({ ...chart({ $state: '/p95' }), state: { p95: ['a'] } });
    expect(result).toMatchObject({ ok: false, error: { path: '/spec/elements/c/props/values/$state' } });
  });

  it('refuses a binding to a key the state does not have', () => {
    const result = validateMessageCard({ ...chart({ $state: '/missing' }), state: {} });
    expect(result.ok).toBe(false);
  });

  it('refuses inputs, actions, tiles, unknown keys and text-only cards', () => {
    const input = clone();
    input.spec.elements.pick = { type: 'Toggle', props: { label: 'x', value: { $bindState: '/flag' } }, children: [] };
    input.state.flag = false;
    expect(validateMessageCard(input)).toMatchObject({ ok: false, error: { path: '/spec/elements/pick/type' } });
    const action = clone();
    action.spec.elements.trend.on = { press: { action: 'openPanel', params: { panelId: 'p' } } };
    expect(validateMessageCard(action)).toMatchObject({ ok: false, error: { path: '/spec/elements/trend/on' } });
    const tile = clone();
    tile.spec.tile = ['trend'];
    expect(validateMessageCard(tile)).toMatchObject({ ok: false, error: { path: '/spec/tile' } });
    expect(validateMessageCard({ ...clone(), stateSchema: {} })).toMatchObject({ ok: false, error: { path: '/stateSchema' } });
    const text = { catalogVersion: 1, spec: { root: 't', elements: { t: { type: 'Text', props: { text: 'hi' }, children: [] } } } };
    expect(validateMessageCard(text)).toMatchObject({ ok: false, error: { path: '/spec/elements' } });
  });

  it('keeps catalog versions: a v3 component needs catalogVersion 3', () => {
    const old = clone();
    old.catalogVersion = 2;
    expect(validateMessageCard(old).ok).toBe(false);
  });

  it('leaves table rows open, so rows of mixed shapes pass', () => {
    const card = clone();
    card.state.rows = [{ box: 'a', state: 'up', p95: 12 }, { box: 'b', state: 'down', note: 'drained' }];
    expect(validateMessageCard(card)).toMatchObject({ ok: true });
  });
});

describe('validateMessageCards', () => {
  it('names the card position and pointer', () => {
    const result = validateMessageCards(`Lead\n${fence(report)}\n${fence(chart({ $state: '/nope' }))}`);
    expect(result.ok).toBe(false);
    if (!result.ok) expect(result.error.message).toMatch(/^hiboss-card 2: \/spec\/elements\/c\/props\/values/);
  });

  it('refuses a fifth card, an oversized card, bad JSON and an unclosed card', () => {
    const five = Array.from({ length: 5 }, () => fence(chart([1]))).join('\n');
    expect(validateMessageCards(five).ok).toBe(false);
    const big = chart(Array.from({ length: MAX_CARD_BYTES / 2 }, () => 1));
    expect(validateMessageCards(fence(big))).toMatchObject({ ok: false });
    expect(validateMessageCards('```hiboss-card\n{nope\n```')).toMatchObject({ ok: false });
    expect(validateMessageCards('```hiboss-card\n{}')).toMatchObject({ ok: false });
  });

  it('accepts details without cards, and cards hidden in other fences', () => {
    expect(validateMessageCards('Just **text**\n```json\n{}\n```')).toEqual({ ok: true, value: [] });
    expect(validateMessageCards(`~~~\n${fence({ bad: true })}\n~~~`)).toEqual({ ok: true, value: [] });
  });
});

describe('messageCardsAsText', () => {
  it('replaces each card with its first label', () => {
    const text = messageCardsAsText(`Lead\n${fence(report)}\nTail\n${fence({ broken: true })}`);
    expect(text).toBe('Lead\n[card: Overnight sweep]\nTail\n[card]');
  });

  it('leaves unclosed fences and plain details alone', () => {
    expect(messageCardsAsText('a\n```hiboss-card\n{}')).toBe('a\n```hiboss-card\n{}');
    expect(messageCardsAsText('plain')).toBe('plain');
  });
});
