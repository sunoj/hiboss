// Exercise event boundaries and ordered delivery with arbitrarily fragmented SSE.
// The receiver only accepts explicit message events from the server.
import { expect, it } from 'bun:test';
import { makeParser } from './sse-events';

it('preserves CRLF boundaries, multiline data and event ordering', async () => {
  const messages: string[] = [];
  const push = makeParser(async raw => {
    await Promise.resolve();
    messages.push(raw);
  });
  await push('event: message\r');
  await push('\ndata: {"value":\r\ndata: 2}\r\n\r');
  await push('\nevent: message\ndata: last\n\nevent: message\ndata: pending');
  expect(messages).toEqual(['{"value":\n2}', 'last']);
});

it('delivers a long fragmented payload once and ignores control events', async () => {
  const messages: string[] = [];
  const push = makeParser(async raw => { messages.push(raw); });
  await push(': ping\n\nevent: resolved\ndata: ignored\n\ndata: unnamed\n\nevent: message\ndata: ');
  const piece = 'x'.repeat(256);
  for (let index = 0; index < 1024; index++) await push(piece);
  expect(messages).toHaveLength(0);
  await push('\n\n');
  expect(messages).toEqual([piece.repeat(1024)]);
});

it('finishes one delivery before starting the next and stops at the first failure', async () => {
  const seen: string[] = [];
  const push = makeParser(async raw => {
    if (raw === 'second') throw Error('delivery failed');
    await Promise.resolve();
    seen.push(raw);
  });
  const frames = ['first', 'second', 'last'].map(value => 'event: message\ndata: ' + value + '\n\n');
  await expect(push(frames.join(''))).rejects.toThrow('delivery failed');
  expect(seen).toEqual(['first']);
});
