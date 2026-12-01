// Verifies how an integration message is classified at ingest: record, alert (with severity) or status.
// Covers Discord's stock colours, greys, multi-embed messages and text-only payloads.
import { describe, expect, it } from 'vitest';
import { classifyChannel, severityOfColor } from './channel-class';
import { parseDiscordPayload, type DiscordPayload } from './discord-payload';

function payload(value: unknown): DiscordPayload['embeds'] {
  const parsed = parseDiscordPayload(value);
  if ('status' in parsed) throw new Error(parsed.message);
  return parsed.embeds;
}
const record = { template: 'tpl-1', embed: 0, columns: { service: 'api' }, units: 125 };

describe('severityOfColor', () => {
  it.each([
    [0xed4245, 'critical'], [0xe74c3c, 'critical'], [0xf44336, 'critical'], [0xe91e63, null],
    [0xf1c40f, 'warning'], [0xe67e22, 'warning'], [0xffff00, 'warning'], [0xcddc39, null], [0xffa500, 'warning'], [0xfee75c, 'warning'],
    [0x3498db, null], [0x2ecc71, null], [0x95a5a6, null], [0x000000, null], [0x2c1010, null], [null, null],
  ])('%s is %s', (color, expected) => {
    expect(severityOfColor(color)).toBe(expected);
  });
});

describe('classifyChannel', () => {
  it('marks a message a template read as a record, whatever its colour', () => {
    expect(classifyChannel(payload({ embeds: [{ title: 'Deploy finished', color: 0xed4245 }] }), [record], false))
      .toEqual({ kind: 'record', severity: null, suppressed: false, records: [record] });
  });

  it('N1: reads a matched repeat as a record with no stamps, beside a calm embed or an alert', () => {
    const red = { title: 'Deploy finished', color: 0xed4245 };
    expect(classifyChannel(payload({ embeds: [red] }), [], false, [0]))
      .toEqual({ kind: 'record', severity: null, suppressed: false, records: [] });
    expect(classifyChannel(payload({ embeds: [red, { title: 'Disk almost full', color: 0xf1c40f }] }), [], false, [0]))
      .toEqual({ kind: 'alert', severity: 'warning', suppressed: false, records: [] });
  });

  it('takes the worst severity across embeds', () => {
    const embeds = [{ title: 'a', color: 0x3498db }, { title: 'b', color: 0xf1c40f }, { title: 'c', color: 0xed4245 }];
    expect(classifyChannel(payload({ embeds }), [], false)).toEqual({ kind: 'alert', severity: 'critical', suppressed: false });
  });

  it('marks coloured but calm embeds, and embeds with no colour, as status', () => {
    expect(classifyChannel(payload({ embeds: [{ title: 'started', color: 0x3498db }, { title: 'plain' }] }), [], false))
      .toEqual({ kind: 'status', severity: null, suppressed: false });
  });

  it('leaves a text-only message unclassified so it keeps its priority tier', () => {
    expect(classifyChannel(payload({ content: 'Usage above 80%' }), [], false)).toBeNull();
  });

  it('stamps a suppressed text-only message as quiet status', () => {
    expect(classifyChannel(payload({ content: 'nightly report' }), [], true))
      .toEqual({ kind: 'status', severity: null, suppressed: true });
  });

  it('carries the sender suppress flag', () => {
    expect(classifyChannel(payload({ embeds: [{ title: 'gas low', color: 0xf1c40f }] }), [], true))
      .toEqual({ kind: 'alert', severity: 'warning', suppressed: true });
  });
});
