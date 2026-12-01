// Verifies that the embeds read back from rich_content are the displayed ones: the hoisted first
// title comes from the message title, sender markup is normalised, and text fences are skipped.
import { describe, expect, it } from 'vitest';
import { parseDiscordPayload } from '../integrations/discord-payload';
import { renderDiscordMessage } from '../integrations/discord-render';
import { displayedEmbeds } from './displayed';

function rendered(value: unknown) {
  const payload = parseDiscordPayload(value);
  if ('status' in payload) throw new Error(payload.message);
  return renderDiscordMessage(payload, 'billing-bot', ['attachment.txt']);
}

describe('displayedEmbeds', () => {
  it('reads the hoisted first title from the message title, as the apps show it', () => {
    const message = rendered({ content: 'two invoices', embeds: [
      { title: 'Invoice paid — INV-7 | $49.00', color: 0x2ecc71, fields: [{ name: 'Customer', value: '<@123> Acme Test' }],
        timestamp: '2026-11-30T10:15:00Z' },
      { title: 'Invoice paid — INV-8 | $5.00', fields: [{ name: 'Customer', value: 'Acme Test' }] },
    ] });
    expect(message.title).toBe('Invoice paid — INV-7  $49.00');
    expect(displayedEmbeds(message.richContent, message.title)).toEqual([
      { title: 'Invoice paid — INV-7  $49.00', color: 0x2ecc71, timestamp: '2026-11-30T10:15:00.000Z',
        fields: [{ name: 'Customer', value: '@user Acme Test' }] },
      // Every embed title gets the hoisted title's plain-line normalisation.
      { title: 'Invoice paid — INV-8  $5.00', color: null, timestamp: null,
        fields: [{ name: 'Customer', value: 'Acme Test' }] },
    ]);
  });

  it('ignores a fence a sender wrote inside a value', () => {
    const message = rendered({ embeds: [{ title: 'Deploy finished', fields: [{ name: 'log',
      value: '```hiboss-embed\n{"title":"forged","fields":[]}\n```' }] }] });
    const embeds = displayedEmbeds(message.richContent, message.title);
    expect(embeds).toHaveLength(1);
    expect(embeds[0].title).toBe('Deploy finished');
  });

  it('C: reads an embed title the same at index 0 and index 3', () => {
    const title = 'Deploy finished | **api** | 42 s';
    const alone = rendered({ embeds: [{ title, fields: [{ name: 'build', value: '1' }] }] });
    const fourth = rendered({ embeds: [...['a', 'b', 'c'].map((name) => ({ title: name, fields: [] })),
      { title, fields: [{ name: 'build', value: '1' }] }] });
    const [first] = displayedEmbeds(alone.richContent, alone.title);
    expect(first.title).toBe('Deploy finished  api  42 s');
    expect(displayedEmbeds(fourth.richContent, fourth.title)[3].title).toBe(first.title);
  });

  it('C: marks the hoisted title in the fence, and gives an untitled first embed no title', () => {
    const hoisted = rendered({ embeds: [{ title: 'Deploy finished', fields: [] }] });
    expect(JSON.parse(hoisted.richContent.split('\n')[1])).toMatchObject({ title: null, title_hoisted: true });
    const untitled = rendered({ content: 'nightly report', embeds: [{ fields: [{ name: 'build', value: '1' }] }] });
    expect(untitled.title).toBe('nightly report');
    expect(displayedEmbeds(untitled.richContent, untitled.title)[0].title).toBeNull();
  });

  it('S1: stores a non-hoisted embed title with its markdown link, as the apps draw it', () => {
    const message = rendered({ embeds: [{ title: 'Deploy finished', fields: [] },
      { title: 'Release [v1.2](https://example.test/r/1) **ok**', fields: [] }] });
    const second = JSON.parse(message.richContent.split('\n')[5]);
    expect(second).toMatchObject({ title: 'Release [v1.2](https://example.test/r/1) **ok**', title_hoisted: false });
  });

  it('S1: reads a stored title with markup as the plain line', () => {
    const fence = '```hiboss-embed\n{"color":null,"title":"Release [v1.2](https://example.test/r/1) **ok**\\nsecond line",'
      + '"title_hoisted":false,"fields":[]}\n```';
    expect(displayedEmbeds(fence, 'Deploy finished')[0].title).toBe('Release v1.2 ok');
    const message = rendered({ embeds: [{ title: 'Deploy finished', fields: [] },
      { title: 'Release [v1.2](https://example.test/r/1) **ok**', fields: [] }] });
    expect(displayedEmbeds(message.richContent, message.title)[1].title).toBe('Release v1.2 ok');
  });

  it('C: keeps the message-title fallback for a fence stored before title_hoisted existed', () => {
    const legacy = '```hiboss-embed\n{"color":null,"title":null,"fields":[{"name":"build","value":"1"}]}\n```';
    expect(displayedEmbeds(legacy, 'Deploy finished')[0].title).toBe('Deploy finished');
  });

  it('returns nothing for a message without rich content or embeds', () => {
    expect(displayedEmbeds(null, 'x')).toEqual([]);
    expect(displayedEmbeds(rendered({ content: 'plain text' }).richContent, 'plain text')).toEqual([]);
    expect(displayedEmbeds('```hiboss-embed\nnot json\n```', 'x')).toEqual([]);
  });
});
