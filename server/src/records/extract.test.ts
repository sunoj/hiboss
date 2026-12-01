// Verifies the template spec validator and the pure extractor with two made-up bots.
import { describe, expect, it } from 'vitest';
import { extractRecord, parseAmount, plainValue } from './extract';
import { parseSpec, type TemplateSpec } from './spec';

function spec(input: Record<string, unknown>): TemplateSpec {
  const parsed = parseSpec({ version: 1, ...input });
  if ('error' in parsed) throw new Error(parsed.error);
  return parsed.spec;
}

const deploys = spec({ name: 'Deploys', match: { titlePrefix: 'Deploy finished', fields: ['Build'] },
  title: { separators: [' — ', '  '], names: ['_', 'service', 'duration'] },
  identity: ['service', 'build'], series: 'service', value: { field: 'duration', unit: 's', decimals: 1 },
  columns: ['service', 'build', 'duration'] });
const invoices = spec({ name: 'Invoices', match: { titlePrefix: 'Invoice paid', fields: ['invoice'] },
  identity: ['invoice'], series: 'plan', value: { field: 'amount', unit: '$', decimals: 2 },
  columns: ['customer', 'plan', 'amount'] });
const at = '2026-11-30T10:20:00Z';
const field = (name: string, value: string) => ({ name, value });

describe('parseSpec', () => {
  it('normalises labels and keeps bounded values', () => {
    expect(deploys.match.fields).toEqual(['build']);
    expect(deploys.value).toEqual({ field: 'duration', unit: 's', decimals: 1 });
  });

  it.each([
    [{ name: '', match: { titlePrefix: 'x' } }, /name/],
    [{ name: 'A', match: {} }, /title prefix or at least one field/],
    [{ name: 'A', match: { titlePrefix: 'x' }, identity: ['a', 'A'] }, /repeat/],
    [{ name: 'A', match: { titlePrefix: 'x' }, value: { field: 'n', decimals: 9 } }, /decimals/],
    [{ name: 'A', match: { titlePrefix: 'x' }, title: { separators: [], names: ['a'] } }, /separators/],
    [{ name: 'A', match: { titlePrefix: 'x' }, columns: Array.from({ length: 9 }, (_, i) => `c${i}`) }, /at most 8/],
    [{ name: 'A', match: { titlePrefix: 'x'.repeat(3000) } }, /exceeds/],
  ])('rejects %j', (input, message) => {
    const parsed = parseSpec({ version: 1, ...input });
    expect('error' in parsed && parsed.error).toMatch(message);
  });
});

describe('parseAmount', () => {
  it.each([
    ['$49.00', 2, 4900], ['-$0.0100', 4, -100], ['$-0.01', 2, -1], ['42 s', 1, 420], ['1,234.5 ms', 1, 12345],
    ['+3', 0, 3], ['**$7.5**', 2, 750], ['n/a', 2, null], ['', 2, null], ['$1.005', 2, null], ['12 of 14', 0, null],
    ['1.2.3', 1, null],
  ])('%s at %i decimals is %s', (value, decimals, expected) => {
    expect(parseAmount(value, decimals)).toBe(expected);
  });
});

describe('extractRecord', () => {
  it('reads title parts, fields, series, amount and hour from one embed', () => {
    const record = extractRecord(deploys, { title: 'Deploy finished — api  42 s', timestamp: '2026-11-30T09:59:30Z',
      fields: [field('Build', '[#1287](https://ci.example/1287)'), field('region', 'eu-west')] }, at);
    expect(record).toEqual({ identity: 'api\u001f#1287', series: 'api', units: 420, hour: '2026-11-30T09',
      at: '2026-11-30T09:59:30.000Z', columns: { service: 'api', build: '#1287', duration: '42 s' } });
  });

  it('lets a field win over a title part of the same name, and falls back to the receive time', () => {
    const record = extractRecord(deploys, { title: 'Deploy finished — api  42 s', timestamp: null,
      fields: [field('build', '1'), field('Service', 'worker')] }, at);
    expect(record).toMatchObject({ series: 'worker', hour: '2026-11-30T10' });
  });

  it('does not match another title, a missing required field, a wrong part count or a repeated label', () => {
    const ok = [field('build', '1')];
    expect(extractRecord(deploys, { title: 'Deploy failed — api  42 s', timestamp: null, fields: ok }, at)).toBeNull();
    expect(extractRecord(deploys, { title: 'Deploy finished — api  42 s', timestamp: null, fields: [] }, at)).toBeNull();
    expect(extractRecord(deploys, { title: 'Deploy finished — api', timestamp: null, fields: ok }, at)).toBeNull();
    expect(extractRecord(deploys, { title: 'Deploy finished — api  42 s', timestamp: null,
      fields: [...ok, field('Build', '2')] }, at)).toBeNull();
  });

  it('keeps a record whose amount is not a number, as unvalued', () => {
    const record = extractRecord(invoices, { title: 'Invoice paid', timestamp: null,
      fields: [field('invoice', 'INV-1'), field('plan', 'Pro'), field('amount', 'n/a'), field('customer', 'Acme')] }, at);
    expect(record).toMatchObject({ identity: 'inv-1', series: 'Pro', units: null });
  });

  it('needs every identity value, and cuts a long series', () => {
    expect(extractRecord(spec({ name: 'A', match: { titlePrefix: 'Invoice' }, identity: ['invoice'] }),
      { title: 'Invoice paid', timestamp: null, fields: [] }, at)).toBeNull();
    const long = extractRecord(invoices, { title: 'Invoice paid', timestamp: null,
      fields: [field('invoice', 'INV-2'), field('plan', 'p'.repeat(90))] }, at);
    expect(long?.series).toHaveLength(40);
  });

  it('uses no identity when the template names none', () => {
    const counted = spec({ name: 'Failures', match: { titlePrefix: 'Deploy failed' } });
    expect(extractRecord(counted, { title: 'Deploy failed', timestamp: null, fields: [] }, at))
      .toMatchObject({ identity: null, series: '', units: null });
  });
});

describe('plainValue', () => {
  it('reads link text and drops emphasis marks', () => {
    expect(plainValue(' [0xAB](https://x.example/a) ')).toBe('0xAB');
    expect(plainValue('`eu-west`')).toBe('eu-west');
  });
});
