// Fans out content-free wall invalidations.
// Exports WallSignals; dependencies: DO storage and authenticated socket attachments.

import type { ConnectionAttachment } from '../ticket-store';
import type { SubscriberGate } from '../subscriber-gate';

export class WallSignals {
  constructor(private ctx: DurableObjectState, private attachment: (ws: WebSocket) => ConnectionAttachment | null,
    private gate: SubscriberGate) {}

  async changed(agentId: string): Promise<void> {
    const sockets = this.ctx.getWebSockets().filter(socket => {
      const ticket = this.attachment(socket);
      if (!ticket?.operations.includes('wall.subscribe') || ticket.subscribedPanelId !== 'wall') return false;
      return ticket.role !== 'producer' || ticket.identity === agentId;
    });
    for (const socket of await this.gate.admit(sockets, null)) {
      // No panel identifiers or metadata: REST rechecks current access after invalidation.
      try { socket.send(JSON.stringify({ kind: 'wall.changed' })); } catch { /* Reconnect reconciles. */ }
    }
  }

}
