// Exercises checklist completion at publication, relay and durable settlement boundaries.
// Uses the exported todo document and authenticated Worker HTTP/WebSocket entry points.
import { SELF } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import todoJson from '../../../../panel-runtime/fixtures/examples/todo.json?raw';
import { authHeaders } from '../../test-helpers';
import { bossId, claim, connect, control, seed, state, url } from './runtime/test-support';

const todo = JSON.parse(todoJson) as {
  initialState: { task: { items: { title: string; status: string }[]; fraction: number } };
};
beforeAll(seed);

function publish(fraction: number) {
  return SELF.fetch(url, {
    method: 'POST',
    headers: { ...authHeaders(), 'Idempotency-Key': crypto.randomUUID() },
    body: JSON.stringify({
      ...todo, targetBossId: bossId, sessionId: 'relay-v2-session', taskKey: 'checklist',
      initialState: { task: { ...todo.initialState.task, fraction } },
    }),
  });
}

it('rejects conflicting totals and freezes the last coherent observation', async () => {
  const invalid = await publish(1);
  expect(invalid.status).toBe(422);
  expect(await invalid.json()).toMatchObject({ error: { path: '/initialState/task/fraction' } });
  const created = await publish(1 / 3);
  expect(created.status).toBe(201);
  const { panelId } = await created.json<{ panelId: string }>();
  const producer = await connect(panelId);
  try {
    const epoch = await claim(producer);
    const update = { kind: 'state.update', epoch, baseSequence: 0, renewForSeconds: null };
    const items = todo.initialState.task.items.map(item => ({ ...item, status: 'Done' }));
    const rows = { op: 'replace', path: '/task/items', value: items };
    producer.send({ ...update, updateId: 'stale', ops: [rows] });
    expect(await producer.next('error')).toMatchObject({ code: 'invalid_checklist' });
    expect(await state(panelId)).toMatchObject({ sequence: 0, task: { fraction: 1 / 3 } });
    producer.send({ ...update, updateId: 'done', ops: [rows, { op: 'replace', path: '/task/fraction', value: 1 }] });
    expect(await producer.next('state.ack')).toMatchObject({ sequence: 1, task: { fraction: 1, items } });
    const current = await state(panelId);
    const wrong = await SELF.fetch(url + '/' + panelId + '/lifecycle', {
      method: 'POST', headers: { ...authHeaders(), 'Idempotency-Key': crypto.randomUUID() },
      body: JSON.stringify({
        protocolVersion: 2, action: 'complete', expectedMetadataVersion: 1, expectedDefinitionRevision: 1,
        expectedEpoch: epoch, expectedState: { epoch, sequence: 1 }, openRequests: 'reject',
        finalTask: { fraction: 0, items },
      }),
    });
    expect(wrong.status).toBe(422);
    expect((await control(panelId, 'complete', 1, current)).status).toBe(200);
    expect(await state(panelId)).toMatchObject({ task: { fraction: 1, items } });
  } finally {
    producer.socket.close();
  }
});
