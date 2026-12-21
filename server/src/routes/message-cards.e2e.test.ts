// Message cards at send: valid hiboss-card fences are stored as sent, invalid ones fail with
// the card's position and pointer, and details without cards are untouched.
// Dependencies: the worker API, D1 test fixtures, the agent test credentials and the shared report card.

import { testRequest, testJson } from '../test-request';
import { beforeAll, describe, expect, it } from 'vitest';
import report from '../../../panel-runtime/fixtures/message-cards/report.json';
import { authHeaders, seedDatabase } from '../test-helpers';

const fence = (card: unknown): string => `\`\`\`hiboss-card\n${JSON.stringify(card, null, 2)}\n\`\`\``;

beforeAll(async () => {
  await seedDatabase();
});

function send(content: string): Promise<Response> {
  return testRequest('POST', 'https://test.local/api/messages', authHeaders(),
    { body: 'Overnight sweep', metadata: { content } });
}

async function storedContent(id: string): Promise<unknown> {
  const row = await testJson(200, testRequest('GET', `https://test.local/api/messages/${id}`, authHeaders())) as
    { metadata: Record<string, unknown> | null };
  return row.metadata?.content;
}

describe('hiboss-card fences at send', () => {
  it('stores prose and a valid card exactly as sent', async () => {
    const content = `The sweep finished.\n\n${fence(report)}\n\nOnly the cold cache moved.`;
    const { id } = await testJson(201, send(content)) as { id: string };
    expect(await storedContent(id)).toBe(content);
  });

  it('refuses an input component with the card position and pointer', async () => {
    const card = structuredClone(report) as Record<string, any>;
    card.spec.elements.pick = { type: 'Toggle', props: { label: 'Ship', value: { $bindState: '/ship' } }, children: [] };
    const response = await send(`Lead\n${fence(report)}\n${fence(card)}`);
    expect(response.status).toBe(400);
    expect(await response.text()).toMatch(/^hiboss-card 2: \/spec\/elements\/pick\/type: /);
  });

  it('refuses a fifth card and an unclosed card', async () => {
    const five = Array.from({ length: 5 }, () => fence(report)).join('\n');
    expect((await send(five)).status).toBe(400);
    expect((await send('Lead\n```hiboss-card\n{}')).status).toBe(400);
  });

  it('leaves details without cards alone, including a card inside another fence', async () => {
    const content = `Plain **report**\n~~~\n${fence({ not: 'checked' })}\n~~~`;
    const { id } = await testJson(201, send(content)) as { id: string };
    expect(await storedContent(id)).toBe(content);
  });
});
