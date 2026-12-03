// Looks up idempotent observation receipts within the active producer epoch.
// Returning the original acknowledgement preserves its original visibility deadline.
import { bodyHash } from '../../definition/helpers';
import { PanelFault, type Checkpoint } from '../../lifecycle/types';

interface UpdateReceipt { id: string; hash: string; expiresAt: number; frame: Checkpoint & { kind: string }; }

export async function updateReceipts(storage: DurableObjectStorage, id: string,
  body: Record<string, unknown>, now: number) {
  const hash = await bodyHash(body);
  const saved = await storage.get<UpdateReceipt[]>(`receipts:${id}`);
  const receipts = (saved ?? []).filter(receipt => receipt.expiresAt > now);
  const previous = receipts.find(receipt => receipt.id === body.updateId);
  if (previous) {
    if (previous.hash !== hash) throw new PanelFault('idempotency_conflict');
    if ('expiresAt' in previous.frame) delete previous.frame.expiresAt;
  }
  return { hash, receipts, previous };
}
