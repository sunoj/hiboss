// Exercises server-authored endings, request withdrawal, and owner recovery.
// Runs through authenticated session routes, the hourly cron, and real panel sockets.

import { env, SELF } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { authHeaders } from '../../test-helpers';
import { handleScheduled } from '../../scheduled';
import { create, read } from '../requests/tests/support';
import { bossHeaders, claim, connect, control, publish, seed, state, url } from './runtime/test-support';
import type { Lifecycle } from '../lifecycle/types';

const session = 'https://test.local/api/sessions/relay-v2-session';
beforeAll(seed);

async function lifecycle(id: string): Promise<Lifecycle> {
  const response = await SELF.fetch(`${url}/${id}`, { headers: bossHeaders });
  return (await response.json<{ lifecycle: Lifecycle }>()).lifecycle;
}

async function ended(): Promise<void> {
  expect((await SELF.fetch(session, { method: 'DELETE', headers: authHeaders() })).status).toBe(200);
}

it.each(['PATCH', 'DELETE'])('settles running and paused panels after session %s', async method => {
  await SELF.fetch(session.replace('/relay-v2-session', ''), { method: 'POST', headers: authHeaders(),
    body: JSON.stringify({ id: 'relay-v2-session', project: 'relay', label: 'relay' }) });
  const active = await publish();
  const paused = await publish();
  expect((await control(paused, 'pause', 1, await state(paused))).status).toBe(200);
  const { requestId } = await (await create(active)).json<{ requestId: string }>();
  expect((await SELF.fetch(session, { method, headers: authHeaders(),
    body: method === 'PATCH' ? JSON.stringify({ status: 'completed' }) : undefined })).status).toBe(200);
  for (const id of [active, paused]) {
    const result = await lifecycle(id);
    expect(result).toMatchObject({ taskState: 'lost', lostReason: 'session_ended',
      lostAt: expect.any(String), terminalAt: result.lostAt,
      result: { title: 'Lost contact', code: 'session_ended' } });
  }
  expect(await (await read(requestId, '', bossHeaders)).json()).toMatchObject({
    state: 'withdrawn', withdrawalReason: "The agent's session ended", submission: null });
  const loss = await lifecycle(active);
  expect((await control(active, 'resume', 2, await state(active))).status).toBe(409);
  expect((await control(active, 'complete', 2, await state(active))).status).toBe(200);
  expect(await lifecycle(active)).toMatchObject({ taskState: 'completed', lostAt: loss.lostAt });
});

it.each(['claim', 'update'])('revives lost work on owner %s', async action => {
  const id = await publish();
  await ended();
  const loss = await lifecycle(id);
  const producer = await connect(id);
  try {
    if (action === 'claim') await claim(producer);
    else {
      const update = { kind: 'state.update', epoch: null, baseSequence: 0, updateId: 'recover',
        ops: [{ op: 'replace', path: '/task/done', value: 4 }] };
      producer.send(update);
      const ack = await producer.next('state.ack');
      expect(ack).toMatchObject({ sequence: 1, task: { done: 4 } });
      const start = producer.frames.length;
      producer.send(update);
      expect(await producer.next('state.ack', start)).toEqual(ack);
    }
    expect(await lifecycle(id)).toMatchObject({ taskState: 'running', terminalAt: null, result: null,
      lostAt: loss.lostAt, lostReason: 'session_ended' });
  } finally { producer.socket.close(); }
});

it('checks observations and blocking input before settling a silent running panel', async () => {
  const silent = await publish();
  const observed = await publish();
  const blocked = await publish();
  expect((await create(blocked)).status).toBe(201);
  const producer = await connect(observed);
  const epoch = await claim(producer);
  producer.send({ kind: 'state.unchanged', epoch, baseSequence: 0, updateId: 'fresh' });
  await producer.next('state.ack');
  producer.send({ kind: 'lease.release', epoch });
  await producer.next('lease.release.ack');
  producer.socket.close();
  await env.DB.prepare("UPDATE sessions SET last_seen_at = datetime('now','-2 days') WHERE id = ?")
    .bind('relay-v2-session').run();
  await env.DB.prepare("UPDATE panels SET created_at = datetime('now','-2 days') WHERE session_id = ?")
    .bind('relay-v2-session').run();
  await handleScheduled(env, 0);
  expect(await lifecycle(silent)).toMatchObject({ taskState: 'lost', lostReason: 'no_contact' });
  for (const id of [observed, blocked]) expect((await lifecycle(id)).taskState).toBe('running');
});

it('keeps settlement internal and preserves the frozen checkpoint and operation receipt', async () => {
  const id = await publish();
  const producer = await connect(id);
  try {
    const epoch = await claim(producer);
    producer.send({ kind: 'state.update', epoch, baseSequence: 0, updateId: 'before-loss',
      ops: [{ op: 'replace', path: '/task/done', value: 3 }] });
    await producer.next('state.ack');
    for (const path of ['/__settle', `/api/panels/${id}/__settle`]) {
      const attempt = await SELF.fetch(`https://test.local${path}`, { method: 'POST', headers: authHeaders(),
        body: JSON.stringify({ panelId: id, reason: 'session_ended' }) });
      expect(attempt.status).toBe(404);
    }
    await ended();
    expect(await producer.next('panel.changed')).toMatchObject({ metadataVersion: 2 });
    expect(await state(id)).toMatchObject({ epoch, sequence: 1, task: { done: 3 }, leaseExpiresAt: null });
    producer.send({ kind: 'state.update', epoch, baseSequence: 1, updateId: 'fenced',
      ops: [{ op: 'replace', path: '/task/done', value: 0 }] });
    expect(await producer.next('error')).toMatchObject({ code: 'fenced_epoch' });
    const operation = await env.DB.prepare(`SELECT o.idempotency_key, b.delivered_at FROM panel_operations o
      JOIN panel_outbox b ON b.event_id = o.operation_id WHERE o.panel_id = ?`).bind(id).first();
    expect(operation).toMatchObject({ idempotency_key: 'system:lost:session_ended:1',
      delivered_at: expect.any(String) });
  } finally { producer.socket.close(); }
});
