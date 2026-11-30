// Best-effort webhook notification to agent callback URLs.
// Exports agent callbacks and boss message/questionnaire push delivery.
// Depends on D1 for callback lookup and global fetch for delivery.

import { fetchAgentName } from './message-context';
import { pushMode, sendDevicePush, type PushDevice } from './push/send';
import { liveDeviceSql } from './push/devices';
import { devicePrefix, recordPushOutcome } from './push/outcomes';
import { prepareBossPush, type BossPushSession, type PreparedBossPush } from './push/boss-payload';
import { prepareRequestPush } from './push/request-payload';
import type { Questionnaire } from './panels/requests/types';
import type { Env, MessageRow } from './types';

interface BossRecipientRow {
  id: string;
  agent_id: string | null;
  preferences: string | null;
}

type BossDeviceRow = PushDevice;

export async function notifyAgentCallback(env: Env, agentId: string, message: MessageRow, markDelivered = false): Promise<void> {
  try {
    const row = await env.DB
      .prepare('SELECT callback_url FROM api_keys WHERE id = ?')
      .bind(agentId)
      .first<{ callback_url: string | null }>();
    if (!row?.callback_url) {
      return;
    }
    const response = await fetch(row.callback_url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(message),
    });
    if (markDelivered && response.ok && message.direction === 'agent_to_agent') {
      await env.DB
        .prepare("UPDATE messages SET status = 'delivered', updated_at = datetime('now') WHERE id = ? AND direction = 'agent_to_agent' AND status = 'sent'")
        .bind(message.id)
        .run();
    }
  } catch {
    // Best-effort: swallow errors to avoid disrupting the webhook response.
  }
}

/** Notify target agent via callback URL for agent-to-agent messages. */
export async function notifyTargetAgent(env: Env, targetAgentId: string, message: MessageRow): Promise<void> {
  await notifyAgentCallback(env, targetAgentId, message, true);
}

/** Notify boss-agents who have access to the given sub-agent. */
export async function notifyBossAgents(env: Env, subAgentId: string, message: MessageRow): Promise<void> {
  try {
    const rows = await env.DB
      .prepare(
        `SELECT b.id, b.agent_id, b.preferences FROM bosses b
         WHERE b.archived_at IS NULL AND (
           b.role = 'admin'
           OR b.id IN (SELECT boss_id FROM boss_agent_access WHERE agent_id = ?)
         )`
      )
      .bind(subAgentId)
      .all<BossRecipientRow>();
    for (const row of rows.results ?? []) {
      if (row.agent_id) {
        await notifyAgentCallback(env, row.agent_id, message);
      }
    }
    if (env.DESTINATIONS_MODE !== 'on') await notifyBossDevices(env, rows.results ?? [], subAgentId, message);
  } catch {
    // Best-effort
  }
}

async function notifyBossDevices(
  env: Env,
  bosses: BossRecipientRow[],
  subAgentId: string,
  message: MessageRow,
): Promise<void> {
  if (message.direction !== 'agent_to_boss' || bosses.length === 0 || pushMode(env) === 'none') return;
  const bossIds = bosses.map((boss) => boss.id);
  const placeholders = bossIds.map(() => '?').join(', ');
  const devices = await env.DB
    .prepare(`SELECT d.boss_id, d.device_token, d.bundle_id, d.environment, d.relay_handle, d.push_key
      FROM boss_devices d WHERE d.boss_id IN (${placeholders}) AND ${liveDeviceSql('d')}`)
    .bind(...bossIds)
    .all<BossDeviceRow>();
  if (!devices.results?.length) return;
  const agentName = message.agent_name ?? await fetchAgentName(env, subAgentId) ?? 'HiBoss';
  const session = await fetchSessionLabel(env, message.session_id);
  const preferencesByBoss = new Map(bosses.map((boss) => [boss.id, boss.preferences]));
  for (const device of devices.results) {
    const prefs = preferencesByBoss.get(device.boss_id);
    const prepared = prepareBossPush(message, agentName, session, device.boss_id, prefs);
    if (!prepared) {
      // The boss's priority tier or channel notify level asked for no alert; say so rather than look like a lost push.
      await recordPushOutcome(env, { messageId: message.id, bossId: device.boss_id,
        device: devicePrefix(device.device_token), environment: device.environment, transport: pushMode(env),
        ok: false, reason: 'not sent: the boss set no alert for this priority or channel', pruned: false });
      continue;
    }
    await sendBossDevicePush(env, device, prepared);
  }
}

export async function notifyBossRequest(env: Env, panelId: string, requestId: string, form: Questionnaire): Promise<void> {
  if (!form.blocking || env.DESTINATIONS_MODE === 'on' || pushMode(env) === 'none') return;
  try {
    const panel = await env.DB.prepare(`SELECT p.target_boss_id, p.agent_id, p.title, b.preferences
      FROM panels p JOIN bosses b ON b.id = p.target_boss_id WHERE p.panel_id = ? AND b.archived_at IS NULL`).bind(panelId)
      .first<{ target_boss_id: string; agent_id: string; title: string | null; preferences: string | null }>();
    if (!panel) return;
    const agentName = await fetchAgentName(env, panel.agent_id) ?? 'HiBoss';
    const prepared = prepareRequestPush({ panelId, requestId, bossId: panel.target_boss_id, agentName,
      panelTitle: panel.title, title: form.title, priority: form.priority }, panel.preferences);
    if (!prepared) return;
    const devices = await env.DB.prepare(`SELECT d.boss_id, d.device_token, d.bundle_id, d.environment, d.relay_handle,
      d.push_key FROM boss_devices d WHERE d.boss_id = ? AND ${liveDeviceSql('d')}`)
      .bind(panel.target_boss_id).all<BossDeviceRow>();
    for (const device of devices.results ?? []) await sendBossDevicePush(env, device, prepared);
  } catch {
    // Best-effort: publication remains successful even if push preparation fails.
  }
}

async function sendBossDevicePush(env: Env, device: BossDeviceRow, prepared: PreparedBossPush): Promise<void> {
  try {
    await sendDevicePush(
      env,
      device,
      prepared.payload,
      prepared.apnsPriority,
    );
  } catch {
    // Best-effort per device.
  }
}

async function fetchSessionLabel(
  env: Env,
  sessionId: string | null | undefined,
): Promise<BossPushSession | null> {
  if (!sessionId) return null;
  const row = await env.DB
    .prepare('SELECT label, branch FROM sessions WHERE id = ?')
    .bind(sessionId)
    .first<BossPushSession>();
  return row ?? null;
}
