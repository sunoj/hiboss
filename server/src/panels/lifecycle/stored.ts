// Projects durable panel metadata and operation receipts onto the current wire contract.
// Only metadata fields are filtered. The producer's task payload is opaque.
import type { Checkpoint, Lifecycle } from './types';

function strip(value: Record<string, unknown>): void {
  for (const key of ['ttlSeconds', 'expiresAt', 'dismissAt', 'dismissalPolicy']) delete value[key];
}

export function storedLifecycle(json: string): Lifecycle {
  const value = JSON.parse(json);
  strip(value);
  delete value.lastContactAt;
  value.lostAt ??= null;
  value.lostReason ??= null;
  return value as Lifecycle;
}

export function storedCheckpoint(json: string): Checkpoint {
  const value = JSON.parse(json);
  delete value.expiresAt;
  return value as Checkpoint;
}

export function storedReceipt(json: string): unknown {
  const value = JSON.parse(json);
  strip(value);
  if (value.lifecycle) value.lifecycle = storedLifecycle(JSON.stringify(value.lifecycle));
  if (value.finalSnapshot) delete value.finalSnapshot.expiresAt;
  return value;
}
