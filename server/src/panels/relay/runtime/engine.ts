// Serializes per-panel producer ownership and durable lifecycle recovery.
// Exports PanelEngine used by HTTP control and WebSocket state operations.
// Dependencies: DO storage, D1 lifecycle repository, and safe patch application.

import { panelTargetAccessSql } from '../../access';
import { bodyHash, isRecord } from '../../definition/helpers';
import { commitControl, parseControl, prepareControl, type PendingControl } from '../../lifecycle/control';
import { authorize, initialCheckpoint, initialVisibilityDeadline, operationReceipt, readRecord, validateTask, type PanelRecord } from '../../lifecycle/repository';
import { LEASE_MS, PanelFault, terminal, type Checkpoint, type Lifecycle } from '../../lifecycle/types';
import { prepareDefinition } from '../../lifecycle/definition';
import { blockingRequest, silentSession } from '../../lifecycle/settlement';
import type { LostReason } from '../../lifecycle/types';
import { renewalSeconds, visibleUntil } from '../../lifecycle/visibility';
import { applyTaskPatch } from './patch';

import { storedReceipt, storedCheckpoint, storedLifecycle } from '../../lifecycle/stored';
import { revivalLease, type ProducerLease as Lease } from './revival';
import { updateReceipts } from './update-receipts';
export class PanelEngine {
  private queues = new Map<string, Promise<unknown>>();
  constructor(private storage: DurableObjectStorage, private db: D1Database, private broadcast: (panelId: string, frame: unknown) => Promise<void>,
    private wallChanged: (agentId: string) => Promise<void>) {}

  async execute(panelId: string, identity: string, role: 'producer' | 'subscriber', action: string, body: unknown, key = ''): Promise<unknown> {
    return this.enqueue(panelId, async () => this.run(panelId, identity, role, action, body, key));
  }

  private async enqueue(panelId: string, work: () => Promise<unknown>): Promise<unknown> {
    const previous = this.queues.get(panelId) ?? Promise.resolve();
    const next = previous.catch(() => {}).then(work);

    this.queues.set(panelId, next);
    try { return await next; } finally { if (this.queues.get(panelId) === next) this.queues.delete(panelId); }
  }

  private async run(panelId: string, identity: string, role: 'producer' | 'subscriber',
    action: string, body: unknown, key: string): Promise<unknown> {
    const row = await readRecord(this.db, panelId);
    await authorize(this.db, row, identity, role);
    if (action === 'operation') return await this.operation(row, body);
    if (action === 'state') return await this.snapshot(row);
    if (role !== 'producer') throw new PanelFault('permission_denied', 403);
    if (action === 'lifecycle' || action === 'definition') return await this.control(row, identity, body, key, action);
    await this.recover(panelId);
    let current = await readRecord(this.db, panelId);
    if (!isRecord(body) || body.protocolVersion !== 2) throw new PanelFault('unsupported_protocol', 400);
    const seconds = action === 'update' ? renewalSeconds(body.renewForSeconds) : null;
    if ((action === 'lease' && body.action === 'claim') || action === 'update') {
      const lifecycle = storedLifecycle(current.lifecycle_json);
      if (lifecycle.taskState === 'lost') {
        if (body.definitionRevision !== current.definition_revision) throw new PanelFault('revision_conflict');
        const snapshot = await this.snapshot(current);
        const lease = action === 'update' ? await revivalLease(current, snapshot, body) : undefined;
        if (action === 'lease' && (typeof body.requestId !== 'string' || !body.requestId
          || body.takeoverEpoch !== undefined)) throw new PanelFault('invalid_lease', 422);
        const session = typeof body.sessionId === 'string'
          ? await this.db.prepare("SELECT id FROM sessions WHERE id = ? AND agent_id = ? AND status IS NOT 'completed'")
            .bind(body.sessionId, current.agent_id).first<string>('id')
          : null;
        const revived = await this.transition(current, snapshot, lifecycle, 'revive', lease, false, session ?? undefined);
        if (isRecord(revived) && revived.status === 'pending') throw new PanelFault('operation_pending');
        current = await readRecord(this.db, panelId);
      }
    }
    if (action === 'lease') return await this.lease(current, body);
    if (action === 'update') return await this.update(current, body, seconds);
    throw new PanelFault('invalid_command', 422);
  }

  private async operation(row: PanelRecord, body: unknown): Promise<unknown> {
    if (!isRecord(body) || typeof body.operationId !== 'string') throw new PanelFault('invalid_command', 400);
    const committed = await this.db.prepare('SELECT receipt_json FROM panel_operations WHERE panel_id = ? AND operation_id = ?')
      .bind(row.panel_id, body.operationId).first<{ receipt_json: string }>();
    if (committed) return storedReceipt(committed.receipt_json);
    const pending = await this.storage.get<PendingControl>(`pending:${row.panel_id}`);
    if (pending?.operationId === body.operationId) return { status: 'pending', operationId: pending.operationId };
    throw new PanelFault('not_found', 404);
  }

  private async snapshot(row: PanelRecord): Promise<Checkpoint> {
    if (row.final_snapshot_json) {
      const final = storedCheckpoint(row.final_snapshot_json);
      return { ...final, visibleUntil: final.visibleUntil ?? initialVisibilityDeadline(row), serverTime: Date.now() };
    }
    const snapshot = await this.storage.get<Checkpoint>(`snapshot:${row.panel_id}`);
    if (snapshot && 'expiresAt' in snapshot) delete snapshot.expiresAt;
    const checkpoint = snapshot?.definitionRevision === row.definition_revision ? snapshot : initialCheckpoint(row);
    const lease = await this.storage.get<Lease>(`lease:${row.panel_id}`);
    return { ...checkpoint, visibleUntil: checkpoint.visibleUntil ?? initialVisibilityDeadline(row), serverTime: Date.now(), leaseExpiresAt: lease ? new Date(lease.expiresAt).toISOString() : null };
  }

  private requireRunning(row: PanelRecord): Lifecycle {
    const lifecycle = storedLifecycle(row.lifecycle_json);
    if (terminal(lifecycle.taskState)) throw new PanelFault('panel_ended');
    if (lifecycle.taskState !== 'running') throw new PanelFault('panel_paused');
    return lifecycle;
  }

  private async lease(row: PanelRecord, body: Record<string, unknown>): Promise<unknown> {
    this.requireRunning(row);
    if (body.definitionRevision !== row.definition_revision) throw new PanelFault('revision_conflict');
    const existing = await this.storage.get<Lease>(`lease:${row.panel_id}`);
    const now = Date.now();
    if (body.action === 'release') {
      if (!existing || body.epoch !== existing.epoch) throw new PanelFault('fenced_epoch');
      await this.storage.put(`contact:${row.panel_id}`, now);
      await this.storage.delete(`lease:${row.panel_id}`);
      return { kind: 'lease.release.ack', epoch: existing.epoch };
    }
    if (body.action === 'renew') {
      if (!existing || existing.expiresAt <= now || body.epoch !== existing.epoch) throw new PanelFault('fenced_epoch');
      const renewed = { ...existing, expiresAt: now + LEASE_MS };
      await this.storage.put({ [`lease:${row.panel_id}`]: renewed, [`contact:${row.panel_id}`]: now });
      const state = await this.snapshot(row);
      await this.broadcast(row.panel_id, { ...state, kind: 'state.observation' });
      return { kind: 'lease.ack', epoch: renewed.epoch, leaseExpiresAt: new Date(renewed.expiresAt).toISOString(), snapshot: state };
    }
    if (body.action !== 'claim' || typeof body.requestId !== 'string' || !body.requestId) throw new PanelFault('invalid_lease', 422);
    const hash = await bodyHash(body);
    if (existing?.requestId === body.requestId) {
      if (existing.hash !== hash) throw new PanelFault('idempotency_conflict');
      if (existing.expiresAt <= now) throw new PanelFault('lease_expired');
      return { kind: 'lease.ack', epoch: existing.epoch, leaseExpiresAt: new Date(existing.expiresAt).toISOString(), snapshot: await this.snapshot(row) };
    }
    if (existing && existing.expiresAt > now && body.takeoverEpoch !== existing.epoch) throw new PanelFault('lease_conflict');
    if (body.takeoverEpoch !== undefined && body.takeoverEpoch !== existing?.epoch) throw new PanelFault('fenced_epoch');
    const lease: Lease = { epoch: crypto.randomUUID(), expiresAt: now + LEASE_MS, requestId: body.requestId, hash };
    const baseline = { ...await this.snapshot(row), epoch: lease.epoch, sequence: 0, leaseExpiresAt: new Date(lease.expiresAt).toISOString() };
    await this.storage.put({ [`lease:${row.panel_id}`]: lease, [`contact:${row.panel_id}`]: now, [`snapshot:${row.panel_id}`]: baseline, [`receipts:${row.panel_id}`]: [] });
    await this.broadcast(row.panel_id, { ...baseline, kind: 'state.snapshot' });
    return { kind: 'lease.ack', epoch: lease.epoch, leaseExpiresAt: new Date(lease.expiresAt).toISOString(), snapshot: baseline };
  }

  private async update(row: PanelRecord, body: Record<string, unknown>, seconds: number | null): Promise<unknown> {
    const lifecycle = this.requireRunning(row);
    const now = Date.now();
    const lease = await this.storage.get<Lease>(`lease:${row.panel_id}`);
    if (lease?.revivalHash && body.epoch === null && await bodyHash(body) === lease.revivalHash) {
      body = { ...body, epoch: lease.epoch, baseSequence: 0 };
    }
    if (!lease || lease.expiresAt <= now || body.epoch !== lease.epoch) throw new PanelFault('fenced_epoch');
    if (body.definitionRevision !== row.definition_revision) throw new PanelFault('revision_conflict');
    if (typeof body.updateId !== 'string' || !body.updateId || body.updateId.length > 128) throw new PanelFault('invalid_update', 422);
    const { hash, receipts, previous } = await updateReceipts(this.storage, row.panel_id, body, now);
    if (previous) return previous.frame;
    const snapshot = await this.snapshot(row);
    if (body.baseSequence !== snapshot.sequence) throw new PanelFault('resync_required');
    if (!['state.update', 'state.unchanged'].includes(String(body.kind))) throw new PanelFault('invalid_update', 422);
    const changed = body.kind === 'state.update';
    if (!changed && body.ops !== undefined && (!Array.isArray(body.ops) || body.ops.length)) throw new PanelFault('invalid_update', 422);
    const task = changed ? applyTaskPatch(snapshot.task, body.ops) : snapshot.task;
    validateTask(row, task);
    const next: Checkpoint = { ...snapshot, serverTime: now, task,
      visibleUntil: seconds === null ? snapshot.visibleUntil : visibleUntil(now, seconds),
      sequence: snapshot.sequence + (changed ? 1 : 0), observationVersion: snapshot.observationVersion + 1,
      lastObservedAt: new Date(now).toISOString(), staleAt: new Date(now + Math.max(15, 2 * lifecycle.expectedUpdateIntervalSeconds) * 1000).toISOString(), persistedAt: now };
    const frame = { ...next, kind: 'state.ack' };
    receipts.push({ id: body.updateId, hash, expiresAt: now + 600_000, frame });
    await this.storage.put({ [`snapshot:${row.panel_id}`]: next, [`receipts:${row.panel_id}`]: receipts.slice(-256) });
    await this.broadcast(row.panel_id, { ...next, kind: changed ? 'state.patch' : 'state.observation', baseSequence: snapshot.sequence, ops: changed ? body.ops : undefined });
    return frame;
  }

  private async control(row: PanelRecord, agentId: string, value: unknown, key: string, action: 'lifecycle' | 'definition'): Promise<unknown> {
    if (!key) throw new PanelFault('idempotency_key_required', 400);
    if (key.startsWith('system:')) throw new PanelFault('invalid_command', 422);
    const command = action === 'lifecycle' ? parseControl(value) : value;
    const hash = await bodyHash(command);
    const receipt = await operationReceipt(this.db, row.panel_id, agentId, key, hash);
    if (receipt !== null) return receipt;
    const existing = await this.storage.get<PendingControl>(`pending:${row.panel_id}`);
    if (existing) {
      if (existing.key !== key || existing.hash !== hash) throw new PanelFault('operation_pending');
      return this.finish(existing);
    }
    const lease = await this.storage.get<Lease>(`lease:${row.panel_id}`);
    const epoch = lease && lease.expiresAt > Date.now() ? lease.epoch : null;
    const snapshot = await this.snapshot(row);
    const pending = action === 'definition'
      ? await prepareDefinition(row, snapshot, agentId, key, command, epoch)
      : await prepareControl(row, snapshot, agentId, key, parseControl(command), epoch);
    return this.persist(pending);
  }

  async settle(panelId: string, reason: LostReason, sweep = false, sessionId?: string): Promise<unknown> {
    return this.enqueue(panelId, async () => {
      await this.recover(panelId);
      const row = await readRecord(this.db, panelId);
      const lifecycle = storedLifecycle(row.lifecycle_json);
      if (sessionId !== undefined && row.session_id !== sessionId) return null;
      if (terminal(lifecycle.taskState)) return null;
      const snapshot = await this.snapshot(row);
      if (reason === 'no_contact' || sweep) {
        const activity = await this.storage.get<number>(`contact:${panelId}`);
        const lease = await this.storage.get<Lease>(`lease:${panelId}`);
        const last = Math.max(activity ?? 0, lease ? lease.expiresAt - LEASE_MS : 0,
          snapshot.lastObservedAt ? Date.parse(snapshot.lastObservedAt) : 0, Date.parse(row.created_at));
        if ((lease && lease.expiresAt > Date.now()) || last >= Date.now() - 86_400_000) {
          const observed = new Date(last).toISOString();
          await this.db.prepare(`UPDATE panels
            SET lifecycle_json = json_set(lifecycle_json, '$.lastContactAt', ?)
            WHERE panel_id = ? AND metadata_version = ? AND ${panelTargetAccessSql('panels')}
            AND COALESCE(json_extract(lifecycle_json, '$.lastContactAt'), '') < ?`)
            .bind(observed, panelId, row.metadata_version, observed).run();
          return null;
        }
      }
      if (reason === 'session_ended' && sweep && lifecycle.lostAt) return null;
      if (reason === 'no_contact') {
        if (lifecycle.taskState !== 'running') return null;
        if (!await this.db.prepare(`SELECT 1 FROM panels WHERE panel_id = ?
          AND ${silentSession} AND NOT ${blockingRequest}`).bind(panelId).first()) return null;
      }
      return this.transition(row, snapshot, lifecycle, reason, undefined, sweep);
    });
  }

  private async transition(row: PanelRecord, snapshot: Checkpoint, lifecycle: Lifecycle,
    reason: LostReason | 'revive', lease?: Lease, sweep = false, revivalSession?: string): Promise<unknown> {
    const now = new Date().toISOString();
    const revive = reason === 'revive';
    if (revive) {
      Object.assign(lifecycle, { taskState: 'running', terminalAt: null, result: null });
    } else {
      Object.assign(lifecycle, { taskState: 'lost', lostAt: now, lostReason: reason, terminalAt: now,
        result: { title: 'Lost contact', code: reason } });
    }
    const action = revive ? 'revive' : `lost:${reason}`;
    const key = `system:${action}:${row.metadata_version}`;
    return this.persist({ panelId: row.panel_id, agentId: row.agent_id, key, hash: await bodyHash(key),
      operationId: crypto.randomUUID(), expectedVersion: row.metadata_version, lifecycle,
      definitionRevision: row.definition_revision, revivalLease: lease, revivalSession, sweep,
      snapshot: lease ? { ...snapshot, epoch: lease.epoch, sequence: 0,
        leaseExpiresAt: new Date(lease.expiresAt).toISOString() } : { ...snapshot, leaseExpiresAt: null },
      createdAt: now, withdrawalReason: revive ? undefined : reason === 'session_ended'
        ? "The agent's session ended" : 'Lost contact with the agent' });
  }

  private async persist(pending: PendingControl): Promise<unknown> {
    await this.storage.transaction(async transaction => {
      await transaction.put(`pending:${pending.panelId}`, pending);
      await transaction.setAlarm(Math.min(await transaction.getAlarm() ?? Infinity, Date.now() + 5000));
    });
    return this.finish(pending);
  }

  private async finish(pending: PendingControl): Promise<unknown> {
    try {
      const receipt = await commitControl(this.db, pending);
      await this.storage.put({ [`snapshot:${pending.panelId}`]: pending.snapshot,
        [`contact:${pending.panelId}`]: Date.parse(pending.createdAt) });
      if (pending.revivalLease) {
        await this.storage.put({ [`lease:${pending.panelId}`]: pending.revivalLease,
          [`receipts:${pending.panelId}`]: [] });
        await this.broadcast(pending.panelId, { ...pending.snapshot, kind: 'state.snapshot' });
      } else await this.storage.delete(`lease:${pending.panelId}`);
      await this.broadcast(pending.panelId, { kind: 'panel.changed', panelId: pending.panelId, metadataVersion: pending.expectedVersion + 1 });
      await this.wallChanged(pending.agentId);
      await this.db.prepare('UPDATE panel_outbox SET delivered_at = ? WHERE event_id = ?').bind(new Date().toISOString(), pending.operationId).run();
      await this.storage.delete(`pending:${pending.panelId}`);
      return receipt;
    } catch (error) {
      if (error instanceof PanelFault && error.status !== 503) {
        if (pending.lifecycle.taskState === 'lost' && error.code === 'revision_conflict'
          && (pending.sweep || pending.lifecycle.lostReason === 'no_contact')) {
          await this.storage.delete(`pending:${pending.panelId}`);
          return null;
        }
        if (pending.lifecycle.taskState !== 'lost') await this.storage.delete(`lease:${pending.panelId}`);
        await this.storage.delete(`pending:${pending.panelId}`);
        throw error;
      }
      await this.storage.setAlarm(Math.min(await this.storage.getAlarm() ?? Infinity, Date.now() + 5000));
      return { status: 'pending', operationId: pending.operationId };
    }
  }

  private async recover(panelId: string): Promise<void> {
    const pending = await this.storage.get<PendingControl>(`pending:${panelId}`);
    if (!pending) return;
    const result = await this.finish(pending);
    if (isRecord(result) && result.status === 'pending') throw new PanelFault('operation_pending');
  }

  async repair(): Promise<void> {
    for (;;) {
      const obsolete = await this.storage.list({ prefix: 'wall-expiry:', limit: 128 });
      if (obsolete.size === 0) break;
      await this.storage.delete([...obsolete.keys()]);
    }
    const pending = await this.storage.list<PendingControl>({ prefix: 'pending:' });
    for (const operation of pending.values()) {
      try { await this.enqueue(operation.panelId, () => this.recover(operation.panelId)); }
      catch { /* Recovery keeps transient failures pending for the next alarm. */ }
    }
  }
}
