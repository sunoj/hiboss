// Exercises Watching deadlines through authenticated publication and real relay observations.
// A past publication time makes expiry deterministic without sleeping or changing the clock.
import { env } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { claim, connect, publish, seed, state } from './runtime/test-support';

beforeAll(seed);

it.each([[undefined, 3600], [1, 1], [86400, 86400]])(
  'anchors initial visibility %s to publication time', async (initialVisibilitySeconds, seconds) => {
    const id = await publish({ initialVisibilitySeconds });
    const created = '2026-01-01T00:00:00.000Z';
    await env.DB.prepare('UPDATE panels SET created_at = ? WHERE panel_id = ?').bind(created, id).run();
    expect((await state(id)).visibleUntil).toBe(new Date(Date.parse(created) + seconds! * 1000).toISOString());
  });

it.each([0, 86401, 2.5, '20', null])('rejects invalid initial visibility %s', async duration => {
  await expect(publish({ initialVisibilitySeconds: duration })).rejects.toThrow('invalid_lifecycle');
});

it('renews an expired card only on a valid observation and replays the original deadline', async () => {
  const id = await publish({ initialVisibilitySeconds: 1 });
  await env.DB.prepare('UPDATE panels SET created_at = ? WHERE panel_id = ?')
    .bind('2020-01-01T00:00:00.000Z', id).run();
  const producer = await connect(id);
  const epoch = await claim(producer);
  const expired = '2020-01-01T00:00:01.000Z';
  const frame = { kind: 'state.unchanged', epoch, baseSequence: 0, updateId: 'check' };
  for (const declaration of [{}, { renewForSeconds: 0 }, { renewForSeconds: 86401 },
    { renewForSeconds: 2.5 }, { renewForSeconds: '10' }]) {
    const start = producer.frames.length;
    producer.send({ ...frame, ...declaration });
    expect(await producer.next('error', start)).toMatchObject({ code: 'invalid_visibility' });
  }
  expect(await state(id)).toMatchObject({ visibleUntil: expired, observationVersion: 0 });
  producer.send({ ...frame, renewForSeconds: null, kind: 'state.update',
    ops: [{ op: 'replace', path: '/task/done', value: 1 }] });
  expect(await producer.next('state.ack')).toMatchObject({ visibleUntil: expired, sequence: 1 });
  const renewal = { ...frame, baseSequence: 1, updateId: 'renew', renewForSeconds: 60 };
  const sendRenewal = async () => {
    const start = producer.frames.length;
    producer.send(renewal);
    return producer.next('state.ack', start);
  };
  const accepted = await sendRenewal();
  expect(accepted.visibleUntil).toBe(new Date(accepted.serverTime! + 60000).toISOString());
  expect(await sendRenewal()).toEqual(accepted);
  const subscriber = await connect(id, true);
  expect(await subscriber.next('state.snapshot')).toMatchObject({
    panelId: id, visibleUntil: accepted.visibleUntil, observationVersion: 2, task: { done: 1 },
  });
  subscriber.socket.close();
  producer.socket.close();
});
