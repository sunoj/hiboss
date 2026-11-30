// Exercises inference and replay on real D1 with a deterministic replacement for the model.
// Verifies field provenance, caching and missing-price coverage.
import { env } from 'cloudflare:test';
import { afterEach, beforeAll, expect, it, vi } from 'vitest';
import { getTestAgentId, seedDatabase } from '../test-helpers';
import { parseDiscordPayload } from '../integrations/discord-payload';
import { decodeFills } from './fills';
import { channelChart, fillStatements } from './storage';
import { resolveTemplate } from './templates';

beforeAll(async () => { await seedDatabase(); });
afterEach(() => { vi.unstubAllGlobals(); });

it('learns a label once and prices only matching source values', async () => {
  const id = 'chart-mapping-session';
  await env.DB.prepare('INSERT INTO sessions (id,agent_id) VALUES (?,?)').bind(id, getTestAgentId()).run();
  const now = new Date();
  const payload = parseDiscordPayload({ embeds: [{ title: 'Order Filled — BSC | USDT/ANTB | Profit $0.1234',
    fields: [{ name: 'settled profit', value: '$0.1234' }, { name: 'expected gross', value: '$0.2100' },
      { name: 'tx', value: '0x' + '1'.repeat(64) }, { name: 'order', value: '0x' + '2'.repeat(64) }] }] });
  if ('status' in payload) throw new Error('unexpected invalid fixture');
  const [fill] = decodeFills(payload, now.toISOString());
  expect(fill.net).toBeNull();
  const template = fill.template!;
  const labels = JSON.parse(template) as string[];
  const api = vi.fn(async (_url: string, options: RequestInit) => {
    expect(String(options.body)).not.toContain('0.1234');
    expect(String(options.body)).not.toContain(fill.tx);
    return Response.json({ answers: { net: { choice: 'field_' + labels.indexOf('settled profit'), confidence: 1 } } });
  });
  vi.stubGlobal('fetch', api);
  await env.DB.batch(fillStatements(env.DB, id, 'first', [fill]));
  const worker = { ...env, TYPESAFE_API_KEY: 'fixture' };
  await resolveTemplate(worker, id, template);
  await env.DB.batch(fillStatements(env.DB, id, 'next', [
    { ...fill, tx: 'second' }, { ...fill, tx: 'third', candidates: { 'expected gross': 1234 } },
  ]));
  await resolveTemplate(worker, id, template);
  expect(api).toHaveBeenCalledTimes(1);
  expect((await channelChart(env.DB, id, now.valueOf())).providers).toEqual([
    { provider: 'Unknown', fills: 3, priced: 2, net_units: 2468 },
  ]);
});
