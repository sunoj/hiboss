// Audit round 1, the pure extractor: linear parsing of sender text (E), cuts on characters rather than
// UTF-16 units (I3), embed timestamps far from arrival ignored (I4), and the value.field label limit (I5).
import { describe, expect, it } from 'vitest';
import { extractRecord, parseAmount, plainValue } from './extract';
import { recordStamps } from './ingest';
import { parseSpec, type TemplateSpec } from './spec';

function spec(input: Record<string, unknown>): TemplateSpec {
  const parsed = parseSpec({ version: 1, ...input });
  if ('error' in parsed) throw new Error(parsed.error);
  return parsed.spec;
}

const at = '2026-11-30T10:20:00Z';
/** Code points in hex, so a split character (a lone surrogate) shows in a failure without breaking its report. */
const points = (value: string | undefined) => Array.from(value ?? '', (char) => char.codePointAt(0)!.toString(16));
const amounts = spec({ name: 'Costs', match: { titlePrefix: 'Cost' }, series: 'region',
  value: { field: 'amount', unit: '$', decimals: 2 }, columns: ['amount'] });

// Each is 1024 characters, Discord's longest field value, shaped to make a backtracking regex work hard.
const ADVERSARIAL = [
  `-${' '.repeat(511)}1${' '.repeat(510)}1`,
  `-${'\t'.repeat(1022)}-`,
  `-${' '.repeat(700)}${'1'.repeat(12)}${' '.repeat(310)}1`,
  `${'*'.repeat(1023)}x`,
  `${'*_'.repeat(256)}${' '.repeat(510)}~x`,
];

describe('E: sender text is parsed in linear time', () => {
  it('reads a message worth (10 embeds) of each 1024-character adversarial value in under 5 ms', () => {
    for (const value of ADVERSARIAL) {
      expect(Array.from(value)).toHaveLength(1024);
      const started = performance.now();
      for (let embed = 0; embed < 10; embed += 1) parseAmount(value, 2);
      expect(performance.now() - started, JSON.stringify(value.slice(0, 8))).toBeLessThan(5);
    }
  });

  it('reads a whole 25-field embed of adversarial values in under 5 ms', () => {
    const fields = Array.from({ length: 25 }, (_, index) => ({ name: index ? `f${index}` : 'amount',
      value: ADVERSARIAL[index % ADVERSARIAL.length] }));
    const started = performance.now();
    for (let embed = 0; embed < 10; embed += 1) extractRecord(amounts, { title: 'Cost', timestamp: null, fields }, at);
    expect(performance.now() - started).toBeLessThan(5);
  });

  it('keeps the meaning of amounts and emphasis', () => {
    expect(parseAmount('- $ 4.50', 2)).toBe(-450);
    expect(parseAmount('$ -4.50', 2)).toBe(-450);
    expect(parseAmount('-$-4.50', 2)).toBeNull();
    expect(plainValue('**_value_**')).toBe('value');
    expect(plainValue('***')).toBe('');
  });
});

describe('I3: cuts never split a character', () => {
  it('cuts a series on characters', () => {
    const record = extractRecord(amounts, { title: 'Cost', timestamp: null,
      fields: [{ name: 'region', value: `${'a'.repeat(39)}😀😀` }] }, at);
    expect(points(record?.series)).toEqual(points(`${'a'.repeat(39)}😀`));
  });

  it('cuts a stamp column on characters', () => {
    const [stamp] = recordStamps([{ template: 't', embed: 0, record: { identity: null, series: '', units: null,
      at: null, columns: { note: `${'n'.repeat(119)}😀😀` } } }]);
    expect(points(stamp.columns.note)).toEqual(points(`${'n'.repeat(119)}😀`));
  });
});

describe('I4: an embed timestamp far from arrival is ignored', () => {
  it('passes the embed timestamp on as `at` (the store keeps it only within 48 h of the stored row)', () => {
    const embed = (timestamp: string) => ({ title: 'Cost', timestamp, fields: [] });
    expect(extractRecord(amounts, embed('2030-01-01T00:00:00Z'), at)).toMatchObject({ at: '2030-01-01T00:00:00.000Z' });
    expect(extractRecord(amounts, embed('not a time'), at)).toMatchObject({ at: null });
    expect(extractRecord(amounts, embed('2026-11-29T09:00:00Z'), at)).not.toHaveProperty('hour');
  });
});

describe('I5: value.field is a label', () => {
  it('refuses a value field longer than 40 characters', () => {
    const parsed = parseSpec({ version: 1, name: 'A', match: { titlePrefix: 'x' }, value: { field: 'v'.repeat(41) } });
    expect('error' in parsed && parsed.error).toMatch(/value.field/);
  });
});
