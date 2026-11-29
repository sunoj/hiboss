// Invalidates questionnaire discovery after a committed mutation or safe retry.
// Exports notifyRequestWall; dependencies: authoritative panel records and notifyWall.

import type { Env } from '../../types';
import { readRecord } from '../lifecycle/repository';
import { notifyWall } from '../relay/wall';

export async function notifyRequestWall(env: Env, panelId: string): Promise<void> {
  try {
    const panel = await readRecord(env.DB, panelId);
    await notifyWall(env, panel.target_boss_id, panel.panel_id, panel.agent_id);
  } catch {
    // The mutation is committed; as with panel publication, reconciliation recovers a lost signal.
  }
}
