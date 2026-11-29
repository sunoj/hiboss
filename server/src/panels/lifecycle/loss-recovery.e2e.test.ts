// Exercises settlement fences and interrupted loss/revival operations against real room storage.
// The batch hook injects concurrent D1 mutations immediately before the conditional commit.
import { env, runInDurableObject } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import { getTestAgentId } from '../../test-helpers';
import { PanelEngine } from '../relay/runtime/engine';
import { bossId, publish, seed } from '../relay/runtime/test-support';
import type { PanelRoom } from '../relay/room';
import { settleSilentPanels } from './settlement';

beforeAll(seed);
const room = () => env.PANEL_ROOM!.get(env.PANEL_ROOM!.idFromName(bossId)) as DurableObjectStub<PanelRoom>;
const dayAgo = () => new Date(Date.now() - 2 * 86_400_000).toISOString();
const claim = { protocolVersion: 2, definitionRevision: 1, action: 'claim', requestId: 'lease' };
const observe = { protocolVersion: 2, definitionRevision: 1, kind: 'state.unchanged',
  epoch: null, baseSequence: 0, updateId: 'recover' };
const producer = getTestAgentId;

function engine(storage: DurableObjectStorage, beforeBatch?: () => Promise<void>): PanelEngine {
  const db = new Proxy(env.DB, { get(target, key) {
    if (key === 'batch' && beforeBatch) return async (statements: D1PreparedStatement[]) => {
      await beforeBatch();
      return target.batch(statements);
    };
    const value: unknown = Reflect.get(target, key);
    return typeof value === 'function' ? value.bind(target) : value;
  } });
  return new PanelEngine(storage, db, async () => {}, async () => {});
}

async function age(id: string): Promise<void> {
  await env.DB.prepare('UPDATE panels SET created_at = ? WHERE panel_id = ?').bind(dayAgo(), id).run();
  await env.DB.prepare("UPDATE sessions SET last_seen_at = datetime('now', '-2 days')").run();
}

async function version(id: string): Promise<number | null> {
  return env.DB.prepare('SELECT metadata_version FROM panels WHERE panel_id = ?')
    .bind(id).first<number>('metadata_version');
}

it.each(['settle', 'revive'])('repairs a pending %s exactly once', async action => {
  const id = await publish();
  await runInDurableObject(room(), async (_, { storage }) => {
    const recovered = engine(storage);
    const interrupted = engine(storage, async () => { throw new Error('interrupted commit'); });
    if (action === 'revive') await recovered.settle(id, 'session_ended');
    if (action === 'settle') expect(await interrupted.settle(id, 'session_ended')).toMatchObject({ status: 'pending' });
    else await expect(interrupted.execute(id, producer(), 'producer', 'update', observe))
      .rejects.toMatchObject({ code: 'operation_pending' });
    await recovered.repair();
    expect(await storage.get(`pending:${id}`)).toBeUndefined();
    if (action === 'settle') expect(await recovered.settle(id, 'session_ended')).toBeNull();
    else expect(await recovered.execute(id, producer(), 'producer', 'update', observe))
      .toMatchObject({ kind: 'state.ack' });
    expect(await version(id)).toBe(action === 'settle' ? 2 : 3);
  });
});

it('preserves a lease when settlement loses its commit fence', async () => {
  const id = await publish();
  await runInDurableObject(room(), async (_, { storage }) => {
    const racing = engine(storage, async () => {
      await env.DB.prepare('UPDATE panels SET metadata_version = metadata_version + 1 WHERE panel_id = ?')
        .bind(id).run();
    });
    const owner = await racing.execute(id, producer(), 'producer', 'lease', claim);
    await expect(racing.settle(id, 'session_ended')).rejects.toMatchObject({ code: 'revision_conflict' });
    expect(await racing.execute(id, producer(), 'producer', 'lease', claim)).toMatchObject({
      epoch: (owner as { epoch: string }).epoch,
    });
  });
});

it.each(['live', 'recent claim', 'heartbeat'])('skips no-contact settlement after %s', async activity => {
  const id = await publish();
  await age(id);
  await runInDurableObject(room(), async (_, { storage }) => {
    const runner = engine(storage, async () => {
      await env.DB.prepare("UPDATE sessions SET last_seen_at = datetime('now') WHERE id = 'relay-v2-session'").run();
    });
    if (activity !== 'heartbeat') {
      await runner.execute(id, producer(), 'producer', 'lease', claim);
      const lease = await storage.get<{ expiresAt: number }>(`lease:${id}`);
      const snapshot = await storage.get<Record<string, unknown>>(`snapshot:${id}`);
      await storage.put(`snapshot:${id}`, { ...snapshot, lastObservedAt: dayAgo() });
      if (activity === 'recent claim') await storage.put(`lease:${id}`, { ...lease, expiresAt: Date.now() - 1 });
      else await storage.put(`contact:${id}`, Date.parse(dayAgo()));
    }
    expect(await runner.settle(id, 'no_contact')).toBeNull();
    expect(await version(id)).toBe(1);
  });
});

it('serializes completion and settlement and rejects revival by another agent', async () => {
  const id = await publish();
  await runInDurableObject(room(), async (_, { storage }) => {
    const runner = engine(storage);
    const ending = runner.settle(id, 'session_ended');
    const completion = runner.execute(id, producer(), 'producer', 'lifecycle', {
      protocolVersion: 2, action: 'complete', expectedMetadataVersion: 1, expectedDefinitionRevision: 1,
      expectedEpoch: null, expectedState: null, openRequests: 'reject',
    }, 'finish');
    const results = await Promise.allSettled([ending, completion]);
    expect(results[0].status).toBe('fulfilled');
    expect(results[1]).toMatchObject({ status: 'rejected', reason: { code: 'revision_conflict' } });
    await expect(runner.execute(id, 'another-agent', 'producer', 'lease', claim))
      .rejects.toMatchObject({ code: 'not_found' });
    expect(await version(id)).toBe(2);
  });
});

it('selects at most fifty eligible panels and repairs paused panels of completed sessions', async () => {
  const id = await publish();
  await env.DB.prepare("UPDATE sessions SET status = 'completed' WHERE id = 'relay-v2-session'").run();
  await env.DB.prepare(`WITH RECURSIVE n(x) AS (VALUES(1) UNION ALL SELECT x+1 FROM n WHERE x < 50)
    INSERT INTO panels (panel_id, agent_id, target_boss_id, task_key, session_id, title, catalog_id,
      catalog_version, summary_json, idempotency_key, request_hash, created_at, lifecycle_json)
    SELECT 'batch-' || x, agent_id, target_boss_id, task_key, session_id, title, catalog_id, catalog_version,
      summary_json, 'batch-' || x, request_hash, '2020-01-01', '{"taskState":"paused"}'
    FROM panels, n WHERE panel_id = ?`).bind(id).run();
  const calls: { panelId: string; reason: string }[] = [];
  const namespace = { idFromName: String, get: () => ({ fetch: async (request: Request) => {
    calls.push(await request.json());
    return new Response(null, { status: 204 });
  } }) };
  await settleSilentPanels({ ...env, PANEL_ROOM: namespace as unknown as DurableObjectNamespace });
  expect(calls).toHaveLength(50);
  expect(calls.every(call => call.reason === 'session_ended' && call.panelId.startsWith('batch-'))).toBe(true);
});
