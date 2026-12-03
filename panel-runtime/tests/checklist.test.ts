// Covers completion rules on composed panels and ordinary producer-defined values.
// Uses the shipped todo fixture and the publication entry point.
import { expect, it } from 'vitest';
import todo from '../fixtures/examples/todo.json' with { type: 'json' };
import { validatePanelPublication } from '../src/index.js';

it.each([
  [[], null, true], [[], 0, false], [['Done'], 1, true], [['Pending'], 1, false],
  [['Done', 'Blocked'], 0.5, true], [['Unknown'], 0, false],
] as const)('checks statuses %j with fraction %s', (statuses, fraction, ok) => {
  const items = statuses.map(status => ({ title: 'Task', status }));
  expect(validatePanelPublication({ ...todo, initialState: { task: { items, fraction } } }).ok).toBe(ok);
});

it('keeps a producer-defined fraction independent of a status table without the declaration', () => {
  const document = { ...todo, summary: { stage: 'Transfer' }, initialState: { task: { items: [], fraction: 1 } } };
  expect(validatePanelPublication(document).ok).toBe(true);
  const summary = { ...document.summary, completion: 'unknown' };
  expect(validatePanelPublication({ ...document, summary })).toMatchObject({ error: { path: '/summary/completion' } });
});
