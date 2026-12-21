// Sender text from a webhook can never open a server-owned fence: embeds and cards stay code.
// Dependencies: vitest and normalizeDiscordMarkup.

import { describe, expect, it } from 'vitest';
import { normalizeDiscordMarkup } from './discord-render';

describe('normalizeDiscordMarkup', () => {
  it('turns a sender hiboss-embed or hiboss-card fence into a text fence', () => {
    expect(normalizeDiscordMarkup('```hiboss-card\n{}\n```')).toBe('```text\n{}\n```');
    expect(normalizeDiscordMarkup('  ~~~ hiboss-embed\n{}\n~~~')).toBe('  ~~~ text\n{}\n~~~');
  });
});
