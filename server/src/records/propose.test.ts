// Verifies proposals: only labels reach Typesafe, low confidence means none, the spec is built from
// the shape (title prefix at a word boundary, unit and decimals read locally), and the daily cap.
import { env } from 'cloudflare:test';
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { getTestAgentId } from '../test-helpers';
import { proposeForChannel } from '../routes/channel-template-propose';
import { createChannel, deploy, post, seedTemplateFixtures } from './test-channel';
import type { StoredMessage } from './history';
import { askRoles, buildProposal, DAILY_PROPOSALS, releaseProposalSlot, takeProposalSlot } from './propose';
import { groupShapes, titlePrefixOf } from './shapes';

beforeAll(seedTemplateFixtures);
afterEach(() => { vi.unstubAllGlobals(); });

const message = (index: number): StoredMessage => ({
  id: `m${index}`, title: `Invoice paid INV-${index}`, receivedAt: '2026-11-30T10:00:00.000Z', channel: null,
  embeds: [{ title: `Invoice paid INV-${index}`, color: null, timestamp: null, fields: [
    { name: 'Invoice', value: `INV-${index}` }, { name: 'Amount', value: `$${index}.25` },
    { name: 'Plan', value: 'pro-test' }] }],
});

describe('titlePrefixOf', () => {
  it('cuts the common prefix back to a word boundary', () => {
    expect(titlePrefixOf(['Invoice paid INV-1', 'Invoice paid INV-2'])).toBe('Invoice paid');
    expect(titlePrefixOf(['Deploy finished', 'Deploy finished'])).toBe('Deploy finished');
    expect(titlePrefixOf(['Deployed api', 'Deploying web'])).toBe('');
  });
});

describe('askRoles', () => {
  it('sends labels only and keeps answers of high confidence', async () => {
    const api = vi.fn(async (url: string, init: RequestInit) => {
      const request = new Request(url, init);
      expect(request.redirect).toBe('manual');
      const body = await request.text();
      for (const value of ['INV-1', '1.25', 'pro-test', 'Invoice paid']) expect(body).not.toContain(value);
      expect(JSON.parse(body).state).toEqual({ fields: ['amount', 'invoice', 'plan'] });
      return Response.json({ answers: { amount: { choice: 'field_0', confidence: 0.99 },
        identity: { choice: 'field_1', confidence: 0.97 }, category: { choice: 'field_2', confidence: 0.6 } } });
    });
    vi.stubGlobal('fetch', api);
    const [shape] = groupShapes([1, 2, 3].map(message));
    const roles = await askRoles('fixture', shape.labels);
    expect(api).toHaveBeenCalledTimes(1);
    expect(roles).toEqual({ amount: 'amount', identity: 'invoice', category: null });
    expect(buildProposal(shape, roles)).toEqual({ version: 1, name: 'Invoice paid',
      match: { titlePrefix: 'Invoice paid', fields: ['invoice', 'amount', 'plan'] }, title: null,
      identity: ['invoice'], series: null, value: { field: 'amount', unit: '$', decimals: 2 },
      columns: ['invoice', 'amount'] });
  });

  it('treats a choice outside the labels and a failed response as no answer', async () => {
    vi.stubGlobal('fetch', async () => Response.json({ answers: { amount: { choice: 'none', confidence: 1 } } }));
    expect(await askRoles('fixture', ['amount'])).toEqual({ amount: null, identity: null, category: null });
    vi.stubGlobal('fetch', async () => new Response('down', { status: 502 }));
    await expect(askRoles('fixture', ['amount'])).rejects.toThrow();
  });
});

describe('proposal slots', () => {
  it('allows one call in flight and at most the daily cap per channel', async () => {
    const session = 'propose-slot-session';
    await env.DB.prepare('INSERT INTO sessions (id, agent_id) VALUES (?, ?)').bind(session, getTestAgentId()).run();
    const now = Date.UTC(2026, 10, 30, 12);
    const day = await takeProposalSlot(env.DB, session, now);
    expect(typeof day).toBe('number');
    expect(await takeProposalSlot(env.DB, session, now)).toBe('busy');
    await releaseProposalSlot(env.DB, session, day as number, true);
    for (let call = 0; call < DAILY_PROPOSALS; call += 1) {
      const slot = await takeProposalSlot(env.DB, session, now);
      expect(typeof slot).toBe('number');
      await releaseProposalSlot(env.DB, session, slot as number, false);
    }
    expect(await takeProposalSlot(env.DB, session, now)).toBe('limit');
    expect(typeof await takeProposalSlot(env.DB, session, now + 86_400_000)).toBe('number');
  });
});

describe('proposeForChannel', () => {
  it('allows retry after a redirect or an in-flight proposal without consuming the quota', async () => {
    const channel = await createChannel('proposal retry');
    for (const build of ['one', 'two', 'three']) {
      await post(channel, { embeds: [deploy('service', build, '1 s')] });
    }
    const ref = { session: channel.session_id, agent: channel.agent_id };
    const worker = { ...env, TYPESAFE_API_KEY: 'fixture' };
    const api = vi.fn(async (url: string, init: RequestInit) => {
      const request = new Request(url, init);
      expect(request.redirect).toBe('manual');
      return Response.redirect('https://redirect.example', 307);
    });
    vi.stubGlobal('fetch', api);
    const slot = await takeProposalSlot(env.DB, ref.session);
    if (typeof slot !== 'number') throw new Error('Expected a free proposal slot');
    expect(await proposeForChannel(worker, ref)).toEqual({ status: 409, reason: 'proposal_in_progress' });
    expect(api).not.toHaveBeenCalled();
    await releaseProposalSlot(env.DB, ref.session, slot, true);
    expect(await proposeForChannel(worker, ref)).toEqual({ status: 502, reason: 'provider_unavailable' });
    expect(api).toHaveBeenCalledTimes(1);
    expect(await env.DB.prepare('SELECT calls, next_attempt FROM channel_template_usage WHERE session_id = ?')
      .bind(ref.session).first()).toEqual({ calls: 0, next_attempt: 0 });
    const none = { choice: 'none', confidence: 1 };
    api.mockImplementationOnce(async () => Response.json({
      answers: { amount: none, identity: none, category: none },
    }));
    expect(await proposeForChannel(worker, ref)).toHaveProperty('row.status', 'proposed');
  });

  it('proposes the largest untemplated shape as an ai template, then finds nothing left', async () => {
    const channel = await createChannel('billing-bot propose');
    for (const index of [1, 2, 3]) {
      await post(channel, { embeds: [{ title: `Invoice paid INV-${index}`, fields: [
        { name: 'Invoice', value: `INV-${index}` }, { name: 'Amount', value: `$${index}.25` }] }] });
    }
    vi.stubGlobal('fetch', async () => Response.json({ answers: { amount: { choice: 'field_0', confidence: 1 },
      identity: { choice: 'field_1', confidence: 1 }, category: { choice: 'none', confidence: 1 } } }));
    const worker = { ...env, TYPESAFE_API_KEY: 'fixture' };
    const ref = { session: channel.session_id, agent: channel.agent_id };
    const result = await proposeForChannel(worker, ref);
    if ('status' in result) throw new Error(result.reason);
    expect(result.row).toMatchObject({ status: 'proposed', source: 'ai', name: 'Invoice paid' });
    expect(result.seen).toBe(3);
    // The proposal covers its shape, so a second request finds no other repeating shape.
    expect(await proposeForChannel(worker, ref)).toEqual({ status: 404, reason: 'nothing_repeats' });
  });
});

describe('proposeForChannel skips shapes that cannot become a valid spec (D)', () => {
  const roles = () => Response.json({ answers: { amount: { choice: 'none', confidence: 1 },
    identity: { choice: 'field_0', confidence: 1 }, category: { choice: 'none', confidence: 1 } } });

  it('passes over a label longer than 40 characters and a shape with no fields and no prefix', async () => {
    const channel = await createChannel('billing-bot stuck');
    const long = 'l'.repeat(41);
    for (const index of [1, 2, 3, 4, 5]) {
      await post(channel, { embeds: [{ title: `Ping ${index}`, fields: [{ name: long, value: `${index}` }] },
        { title: `${['Alpha', 'Beta', 'Gamma', 'Delta', 'Omega'][index - 1]} note`, fields: [] }] });
    }
    for (const index of [1, 2, 3]) {
      await post(channel, { embeds: [{ title: `Invoice paid INV-${index}`, fields: [{ name: 'Invoice', value: `INV-${index}` }] }] });
    }
    const api = vi.fn(async () => roles());
    vi.stubGlobal('fetch', api);
    const result = await proposeForChannel({ ...env, TYPESAFE_API_KEY: 'fixture' },
      { session: channel.session_id, agent: channel.agent_id });
    if ('status' in result) throw new Error(result.reason);
    expect(result.row.name).toBe('Invoice paid');
    expect(result.seen).toBe(3);
    // Only the shape that can validate spends a lookup.
    expect(api).toHaveBeenCalledTimes(1);
  });

  it('answers nothing_repeats without a lookup when no shape can validate', async () => {
    const channel = await createChannel('billing-bot only invalid');
    for (const index of [1, 2, 3]) {
      await post(channel, { embeds: [{ title: `Ping ${index}`, fields: [{ name: 'l'.repeat(41), value: '1' }] }] });
    }
    const api = vi.fn(async () => roles());
    vi.stubGlobal('fetch', api);
    expect(await proposeForChannel({ ...env, TYPESAFE_API_KEY: 'fixture' },
      { session: channel.session_id, agent: channel.agent_id })).toEqual({ status: 404, reason: 'nothing_repeats' });
    expect(api).not.toHaveBeenCalled();
  });
});
