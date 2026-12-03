// Validates row-derived completion for panels that declare checklist semantics.
// The producer submits one coherent observation for publication, updates and settlement.
import { failure, type ValidationResult } from './errors.js';

import { isRecord } from './schema-paths.js';

const statuses = new Set(['Pending', 'In progress', 'Blocked', 'Done']);

export function validateChecklist(task: unknown, path: string): ValidationResult<true> {
  if (!isRecord(task) || !Array.isArray(task.items)) {
    return failure('invalid_spec', path + '/items', 'Checklist items must be an array');
  }
  let done = 0;
  for (const [index, item] of task.items.entries()) {
    if (!isRecord(item) || typeof item.status !== 'string' || !statuses.has(item.status)) {
      return failure('invalid_spec', path + '/items/' + index + '/status', 'Unknown checklist status');
    }
    if (item.status === 'Done') done++;
  }
  const fraction = task.fraction;
  const valid = task.items.length === 0 ? fraction === null : (
    typeof fraction === 'number' && fraction >= 0 && fraction <= 1 &&
    Math.abs(fraction - done / task.items.length) <= Number.EPSILON
  );
  if (!valid) return failure('invalid_spec', path + '/fraction', 'Use the Done count divided by the item count');
  return { ok: true, value: true };
}
