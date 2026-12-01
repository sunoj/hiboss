// Validates an owner observation against the frozen checkpoint before revival.
// A durable operation carries the fresh lease so an interrupted observation can retry.

import { bodyHash } from '../../definition/helpers';
import type { PanelRecord } from '../../lifecycle/repository';
import { validateTask } from '../../lifecycle/repository';
import { LEASE_MS, PanelFault, type Checkpoint } from '../../lifecycle/types';
import { applyTaskPatch } from './patch';

export interface ProducerLease {
  epoch: string;
  expiresAt: number;
  requestId: string;
  hash: string;
  revivalHash?: string;
}

export async function revivalLease(row: PanelRecord, snapshot: Checkpoint,
  body: Record<string, unknown>): Promise<ProducerLease> {
  if (body.epoch !== null) throw new PanelFault('fenced_epoch');
  if (body.baseSequence !== snapshot.sequence) throw new PanelFault('resync_required');
  if (typeof body.updateId !== 'string' || !body.updateId || body.updateId.length > 128) {
    throw new PanelFault('invalid_update', 422);
  }
  if (body.kind === 'state.update') validateTask(row, applyTaskPatch(snapshot.task, body.ops));
  else if (body.kind !== 'state.unchanged' || (body.ops !== undefined
    && (!Array.isArray(body.ops) || body.ops.length))) throw new PanelFault('invalid_update', 422);
  const hash = await bodyHash(body);
  return { epoch: crypto.randomUUID(), expiresAt: Date.now() + LEASE_MS, requestId: body.updateId,
    hash, revivalHash: hash };
}
