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
      { title: 'Invoice paid — INV-8 | $5.00', color: null, timestamp: null,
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

  it('returns nothing for a message without rich content or embeds', () => {
    expect(displayedEmbeds(null, 'x')).toEqual([]);
    expect(displayedEmbeds(rendered({ content: 'plain text' }).richContent, 'plain text')).toEqual([]);
    expect(displayedEmbeds('```hiboss-embed\nnot json\n```', 'x')).toEqual([]);
  });
});
