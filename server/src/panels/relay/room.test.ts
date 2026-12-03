// End-to-end v2 relay tests for observations, persistence, and producer ownership.
// Covers real ticket issuance, WebSockets, and authenticated finalization.
// Dependencies: Cloudflare runtime, Vitest, and relay test harness.

import { SELF } from 'cloudflare:test';
import { beforeAll, describe, expect, it } from 'vitest';
import { authHeaders } from '../../test-helpers';
import { claim, connect, control, publish, seed, state, url } from './runtime/test-support';

beforeAll(seed);
describe('v2 live relay', () => {
  it('handles back-to-back subscribe/claim and restores acknowledged data for a new subscriber', async () => {
    const id = await publish();
    const producer = await connect(id);
    const epoch = await claim(producer);
    producer.send({ kind: 'state.update', renewForSeconds: null, epoch, updateId: 'one', baseSequence: 0, ops: [{ op: 'replace', path: '/task/done', value: 9 }] });
    expect(await producer.next('state.ack')).toMatchObject({ sequence: 1, observationVersion: 1, task: { done: 9, items: [] } });
    producer.socket.close();
    const subscriber = await connect(id, true);
    expect(await subscriber.next('state.snapshot')).toMatchObject({ sequence: 1, task: { done: 9, items: [] } });
    subscriber.socket.close();
  });

  it('does not renew the visibility window when data is observed', async () => {
    const id = await publish(); const producer = await connect(id); const epoch = await claim(producer);
    const baseline = await state(id);
    expect(baseline.lastObservedAt).toBeNull();
    expect(baseline.visibleUntil).toBeTypeOf('string');
    producer.send({ kind: 'lease.renew', epoch });
    await producer.next('state.observation');
    expect(await state(id)).toMatchObject({ observationVersion: 0, visibleUntil: baseline.visibleUntil });
    producer.send({ kind: 'state.unchanged', renewForSeconds: null, epoch, updateId: 'observed', baseSequence: 0 });
    const ack = await producer.next('state.ack');
    expect(ack).toMatchObject({ sequence: 0, observationVersion: 1, visibleUntil: baseline.visibleUntil });
    expect(Date.parse(ack.staleAt!) - Date.parse(ack.lastObservedAt!)).toBe(15_000);
    expect(ack).not.toHaveProperty('expiresAt');
    expect(await state(id)).not.toHaveProperty('expiresAt');
    producer.socket.close();
  });

  it('returns 404 for the removed renewal endpoint', async () => {
    const id = await publish();
    const result = await SELF.fetch(`${url}/${id}/renew`, { method: 'POST', headers: authHeaders() });
    expect(result.status).toBe(404);
  });

  it('refuses renewal from a boss and from a terminal panel', async () => {
    const id = await publish();
    const foreign = await SELF.fetch(`${url}/${id}/renew`, { method: 'POST', headers: { Authorization: 'Bearer hb_relay_v2_boss_00000000000000000001', 'Content-Type': 'application/json', 'Idempotency-Key': 'foreign-renew' }, body: JSON.stringify({ protocolVersion: 2, expectedMetadataVersion: 1, expectedDefinitionRevision: 1 }) });
    expect(foreign.status).toBe(404);
    expect((await control(id, 'complete', 1, await state(id))).status).toBe(200);
    const ended = await SELF.fetch(`${url}/${id}/renew`, { method: 'POST', headers: { ...authHeaders(), 'Idempotency-Key': 'ended-renew' }, body: JSON.stringify({ protocolVersion: 2, expectedMetadataVersion: 2, expectedDefinitionRevision: 1 }) });
    expect(ended.status).toBe(404);
  });

  it('preserves the Watching deadline across a producer epoch change', async () => {
    const id = await publish(); const producer = await connect(id); const epoch = await claim(producer);
    const deadline = (await state(id)).visibleUntil;
    expect(await state(id)).not.toHaveProperty('expiresAt');
    producer.send({ kind: 'lease.release', epoch });
    await producer.next('lease.release.ack');
    expect(await claim(producer)).not.toBe(epoch);
    expect(await state(id)).not.toHaveProperty('expiresAt');
    expect((await state(id)).visibleUntil).toBe(deadline);
    producer.socket.close();
  });

  it('deduplicates array append and rejects invalid patches atomically', async () => {
    const id = await publish(); const producer = await connect(id); const epoch = await claim(producer);
    const update = { kind: 'state.update', renewForSeconds: null, epoch, updateId: 'append', baseSequence: 0, ops: [{ op: 'add', path: '/task/items/-', value: 'a' }] };
    producer.send(update); const first = await producer.next('state.ack');
    const start = producer.frames.length; producer.send(update);
    expect(await producer.next('state.ack', start)).toEqual(first);
    producer.send({ ...update, updateId: 'invalid', baseSequence: 1, ops: [{ op: 'replace', path: '/task/done', value: 5 }, { op: 'add', path: '/form/x', value: 'bad' }] });
    expect(await producer.next('error')).toMatchObject({ code: 'invalid_state' });
    expect((await state(id)).task).toEqual({ done: 0, items: ['a'] });
    producer.socket.close();
  });

  it('requires explicit takeover and fences the prior producer', async () => {
    const id = await publish(); const first = await connect(id); const epoch = await claim(first);
    const second = await connect(id);
    second.send({ kind: 'lease.claim', requestId: 'uninvited' });
    expect(await second.next('error')).toMatchObject({ code: 'lease_conflict' });
    const replacement = await claim(second, epoch); expect(replacement).not.toBe(epoch);
    first.send({ kind: 'state.unchanged', renewForSeconds: null, epoch, updateId: 'old', baseSequence: 0 });
    expect(await first.next('error')).toMatchObject({ code: 'fenced_epoch' });
    first.socket.close(); second.socket.close();
  });

  it('releases the current producer lease without changing the checkpoint', async () => {
    const id = await publish(); const producer = await connect(id); const epoch = await claim(producer);
    const before = await state(id);
    producer.send({ kind: 'lease.release', epoch: 'foreign-epoch' });
    expect(await producer.next('error')).toMatchObject({ code: 'fenced_epoch' });
    expect((await state(id)).epoch).toBe(epoch);
    producer.send({ kind: 'lease.release', epoch });
    expect(await producer.next('lease.release.ack')).toMatchObject({ epoch });
    expect((await state(id)).sequence).toBe(before.sequence);
    producer.socket.close();
  });

  it('pauses a live producer, resumes with new ownership, and freezes the completed result', async () => {
    const id = await publish(); const producer = await connect(id); const epoch = await claim(producer);
    expect((await control(id, 'pause', 1, await state(id))).status).toBe(200);
    producer.send({ kind: 'state.unchanged', renewForSeconds: null, epoch, updateId: 'paused', baseSequence: 0 });
    expect(await producer.next('error')).toMatchObject({ code: 'panel_paused' });
    expect((await control(id, 'resume', 2, await state(id))).status).toBe(200);
    const newEpoch = await claim(producer); expect(newEpoch).not.toBe(epoch);
    expect((await control(id, 'complete', 3, await state(id))).status).toBe(200);
    const final = await state(id);
    const start = producer.frames.length;
    producer.send({ kind: 'state.update', renewForSeconds: null, epoch: newEpoch, updateId: 'late', baseSequence: 0, ops: [{ op: 'replace', path: '/task/done', value: 99 }] });
    expect(await producer.next('error', start)).toMatchObject({ code: 'panel_ended' });
    expect(await state(id)).toMatchObject({ task: final.task, epoch: final.epoch, sequence: final.sequence, observationVersion: final.observationVersion });
    producer.socket.close();
  });
});
