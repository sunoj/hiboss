// Exercises server-authored endings, request withdrawal, and owner recovery.
// Runs through authenticated session routes, the hourly cron, and real panel sockets.

import { testRequest } from '../../test-request';
import { env, SELF } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { authHeaders } from '../../test-helpers';
import { handleScheduled } from '../../scheduled';
import { create, read } from '../requests/tests/support';
import { bossHeaders, bossId, claim, connect, control, publish, seed, state, url } from './runtime/test-support';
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

it.each(['POST', 'PATCH', 'DELETE'])('settles running and paused panels after session %s', async method => {
  await SELF.fetch(session.replace('/relay-v2-session', ''), { method: 'POST', headers: authHeaders(),
    body: JSON.stringify({ id: 'relay-v2-session', project: 'relay', label: 'relay' }) });
  const active = await publish();
  const other = await publish();
  await env.DB.prepare(`INSERT INTO sessions (id, agent_id)
    SELECT ?, agent_id FROM panels WHERE panel_id = ?`).bind(other, other).run();
  await env.DB.prepare("UPDATE panels SET session_id = ? WHERE panel_id = ?").bind(other, other).run();
  const paused = await publish();
  expect((await control(paused, 'pause', 1, await state(paused))).status).toBe(200);
  const { requestId } = await (await create(active)).json<{ requestId: string }>();
  const endpoint = method === 'POST' ? session.replace('/relay-v2-session', '') : session;
  const response = await SELF.fetch(endpoint, { method, headers: authHeaders(),
    body: method === 'DELETE' ? undefined : JSON.stringify({
      id: 'relay-v2-session', project: 'relay', status: 'completed',
    }) });
  expect(response.status).toBe(method === 'POST' ? 201 : 200);
  expect((await lifecycle(other)).taskState).toBe('running');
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
  expect(await lifecycle(active)).toMatchObject({ taskState: 'completed', lostAt: loss.lostAt, lostReason: 'session_ended' });
});

it.each(['deleted', 'completed'])('revives without rebinding to a %s session', async status => {
  const id = await publish();
  await ended();
  const candidate = crypto.randomUUID();
  await env.DB.prepare(`INSERT INTO sessions (id, agent_id, status)
    SELECT ?, agent_id, 'completed' FROM panels WHERE panel_id = ?`).bind(candidate, id).run();
  if (status === 'deleted') await env.DB.prepare('DELETE FROM sessions WHERE id = ?').bind(candidate).run();
  const producer = await connect(id);
  try {
    producer.send({ kind: 'lease.claim', requestId: crypto.randomUUID(), sessionId: candidate });
    await producer.next('lease.ack');
    expect((await lifecycle(id)).taskState).toBe('running');
    expect(await env.DB.prepare('SELECT session_id FROM panels WHERE panel_id = ?')
      .bind(id).first<string>('session_id')).toBe('relay-v2-session');
  } finally { producer.socket.close(); }
});

it.each(['claim', 'update'])('revives lost work on owner %s', async action => {
  const id = await publish();
  const original = await connect(id);
  const epoch = await claim(original);
  original.send({ kind: 'state.update', renewForSeconds: null, epoch, baseSequence: 0, updateId: 'first',
    ops: [{ op: 'replace', path: '/task/done', value: 1 }] });
  await original.next('state.ack');
  original.socket.close();
  await ended();
  const loss = await lifecycle(id);
  const sessionId = crypto.randomUUID();
  const register = (id: string) => testRequest('POST', 'https://test.local/api/sessions', authHeaders(),
    { id, project: 'relay' });
  expect((await register(sessionId)).status).toBe(201);
  const producer = await connect(id);
  try {
    if (action === 'claim') {
      producer.send({ kind: 'lease.claim', requestId: crypto.randomUUID(), sessionId });
      await producer.next('lease.ack');
    }
    else {
      const update = { kind: 'state.update', renewForSeconds: null, epoch: null, baseSequence: 1, updateId: 'recover', sessionId,
        ops: [{ op: 'replace', path: '/task/done', value: 4 }] };
      const before = producer.frames.length;
      producer.send(update);
      expect(await producer.next('state.snapshot', before)).toMatchObject({ sequence: 0, task: { done: 1 } });
      const ack = await producer.next('state.ack');
      expect(ack).toMatchObject({ sequence: 1, task: { done: 4 } });
      const start = producer.frames.length;
      producer.send(update);
      expect(await producer.next('state.ack', start)).toEqual(ack);
    }
    const room = env.PANEL_ROOM!.get(env.PANEL_ROOM!.idFromName(bossId));
    const stale = await room.fetch(new Request('https://panel-room.internal/__settle', {
      method: 'POST', body: JSON.stringify({ panelId: id, reason: 'session_ended', sessionId: 'relay-v2-session' }),
    }));
    expect(stale.ok).toBe(true);
    expect((await lifecycle(id)).taskState).toBe('running');
    await handleScheduled(env, 0);
    expect(await lifecycle(id)).toMatchObject({ taskState: 'running', terminalAt: null, result: null,
      lostAt: loss.lostAt, lostReason: 'session_ended' });
    expect((await register('relay-v2-session')).status).toBe(201);
    await ended();
    expect((await lifecycle(id)).taskState).toBe('running');
    if (action === 'update') expect((await control(id, 'pause', 3, await state(id))).status).toBe(200);
    const end = await testRequest('DELETE', `https://test.local/api/sessions/${sessionId}`, authHeaders());
    expect(end.status).toBe(200);
    expect(await lifecycle(id)).toMatchObject({ taskState: 'lost', lostReason: 'session_ended' });
  } finally { producer.socket.close(); }
});

it('checks observations and blocking input before settling a silent running panel', async () => {
  const silent = await publish();
  const observed = await publish();
  const blocked = await publish();
  expect((await create(blocked)).status).toBe(201);
  const producer = await connect(observed);
  const epoch = await claim(producer);
  producer.send({ kind: 'state.unchanged', renewForSeconds: null, epoch, baseSequence: 0, updateId: 'fresh' });
  await producer.next('state.ack');
  producer.send({ kind: 'lease.release', epoch });
  await producer.next('lease.release.ack');
  producer.socket.close();
  await env.DB.prepare("UPDATE sessions SET status = 'working', last_seen_at = datetime('now','-2 days') WHERE id = ?")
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
    producer.send({ kind: 'state.update', renewForSeconds: null, epoch, baseSequence: 0, updateId: 'before-loss',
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
    producer.send({ kind: 'state.update', renewForSeconds: null, epoch, baseSequence: 1, updateId: 'fenced',
      ops: [{ op: 'replace', path: '/task/done', value: 0 }] });
    expect(await producer.next('error')).toMatchObject({ code: 'fenced_epoch' });
    const operation = await env.DB.prepare(`SELECT o.idempotency_key, b.delivered_at FROM panel_operations o
      JOIN panel_outbox b ON b.event_id = o.operation_id WHERE o.panel_id = ?`).bind(id).first();
    expect(operation).toMatchObject({ idempotency_key: 'system:lost:session_ended:1',
      delivered_at: expect.any(String) });
  } finally { producer.socket.close(); }
});

it.each([['fail', 'failed'], ['cancel', 'cancelled']])('allows a late %s', async (action, taskState) => {
  const id = await publish();
  await ended();
  expect((await control(id, action, 2, await state(id))).status).toBe(200);
  expect(await lifecycle(id)).toMatchObject({ taskState, lostReason: 'session_ended' });
});

it('projects legacy metadata, frozen snapshots and receipts without exposing obsolete expiry fields', async () => {
  const id = await publish();
  await ended();
  await env.DB.prepare(`UPDATE panels SET lifecycle_json = json_set(lifecycle_json,
    '$.ttlSeconds', 3600, '$.expiresAt', 'old', '$.dismissAt', 'old', '$.dismissalPolicy', 'manual'),
    final_snapshot_json = json_set(final_snapshot_json, '$.expiresAt', 'old') WHERE panel_id = ?`).bind(id).run();
  const op = await env.DB.prepare(`UPDATE panel_operations SET receipt_json = json_set(receipt_json,
    '$.ttlSeconds', 3600, '$.lifecycle.expiresAt', 'old', '$.finalSnapshot.expiresAt', 'old')
    WHERE panel_id = ? RETURNING operation_id`).bind(id).first<string>('operation_id');
  const get = async (suffix: string) => (await SELF.fetch(`${url}/${id}${suffix}`, { headers: bossHeaders }))
    .json<{ lifecycle: Lifecycle; finalSnapshot: unknown }>();
  const metadata = await get('');
  const receipt = await get(`/operations/${op}`);
  for (const response of [metadata, receipt]) {
    expect(response.lifecycle).toMatchObject({ taskState: 'lost', lostReason: 'session_ended' });
    for (const key of ['ttlSeconds', 'expiresAt', 'dismissAt', 'dismissalPolicy']) {
      expect(response.lifecycle).not.toHaveProperty(key);
    }
    expect(response.finalSnapshot).not.toHaveProperty('expiresAt');
  }
  expect(receipt).not.toHaveProperty('ttlSeconds');
  expect(await state(id)).not.toHaveProperty('expiresAt');
  expect((await control(id, 'complete', 2, await state(id))).status).toBe(200);
  const stored = await env.DB.prepare('SELECT lifecycle_json FROM panels WHERE panel_id = ?')
    .bind(id).first<string>('lifecycle_json');
  expect(JSON.parse(stored!)).toMatchObject({ taskState: 'completed', expiresAt: 'old',
    ttlSeconds: 3600, dismissAt: 'old', dismissalPolicy: 'manual' });
});
