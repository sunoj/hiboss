// Integration avatars: an admin's fixed choice, or one copy of a webhook sender's avatar_url, both
// served from HiBoss attachments so the apps never load an image from the sender's host.
// Exports setIntegrationAvatar and cacheSenderAvatar; depends on D1, ATTACHMENTS and the audit log.
import type { Env } from '../types';
import { getAttachmentKey } from '../routes/progress-helpers';
import { readImage } from './avatar-image';

const COOLDOWN = '-1 hour';
const PREFIX = 'avatar-';

/** Only a flat, existing image key on this server, so a fixed avatar never points devices elsewhere. */
export async function setIntegrationAvatar(env: Env, agentId: string, avatarUrl: string | null, requestUrl: URL,
  actor: string): Promise<'ok' | 'invalid' | 'not_found'> {
  if (avatarUrl !== null) {
    const key = getAttachmentKey(avatarUrl, requestUrl);
    const object = key ? await env.ATTACHMENTS.head(key) : null;
    if (!object?.httpMetadata?.contentType?.startsWith('image/')) return 'invalid';
  }
  const [updated] = await env.DB.batch([
    env.DB.prepare(`UPDATE api_keys SET avatar_url = ?, avatar_source = ?, avatar_updated_at = datetime('now')
      WHERE id = ? AND kind = 'integration' RETURNING id`).bind(avatarUrl, avatarUrl === null ? null : 'manual', agentId),
    env.DB.prepare(`INSERT INTO audit_log (actor_type, actor_id, action, resource_type, resource_id, details)
      SELECT 'agent', ?, 'integration.avatar', 'integration', id, ? FROM api_keys WHERE id = ? AND kind = 'integration'`)
      .bind(actor, JSON.stringify({ avatar_url: avatarUrl }), agentId),
  ]);
  return updated.results.length ? 'ok' : 'not_found';
}

async function digest(value: string): Promise<string> {
  const bytes = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value)));
  return [...bytes.slice(0, 8)].map(byte => byte.toString(16).padStart(2, '0')).join('');
}

/**
 * Stores one copy of a sender's https avatar for the integration, unless an admin fixed its avatar,
 * this source is already stored, or the source changed within the last hour. The previous sender
 * copy is deleted, so a stream of new URLs never grows storage.
 */
export async function cacheSenderAvatar(env: Env, agentId: string, avatarUrl: string, requestUrl: string): Promise<void> {
  const origin = new URL(requestUrl);
  const row = await env.DB.prepare(`SELECT avatar_url, avatar_source,
      avatar_updated_at > datetime('now', '${COOLDOWN}') AS recent
    FROM api_keys WHERE id = ? AND kind = 'integration'`).bind(agentId)
    .first<{ avatar_url: string | null; avatar_source: string | null; recent: number | null }>();
  if (!row || row.avatar_source === 'manual' || row.avatar_source === avatarUrl || row.recent) return;
  const image = await readImage(avatarUrl, origin.host);
  if (!image) return;
  const key = `${PREFIX}${agentId}-${await digest(avatarUrl)}.${image.extension}`;
  await env.ATTACHMENTS.put(key, image.bytes, { httpMetadata: { contentType: image.type } });
  const stored = await env.DB.prepare(`UPDATE api_keys SET avatar_url = ?, avatar_source = ?,
      avatar_updated_at = datetime('now')
    WHERE id = ? AND kind = 'integration' AND (avatar_source IS NULL OR avatar_source <> 'manual') RETURNING id`)
    .bind(`${origin.origin}/api/attachments/${key}`, avatarUrl, agentId).first<{ id: string }>();
  if (!stored) { await env.ATTACHMENTS.delete(key); return; }
  const previous = row.avatar_url ? getAttachmentKey(row.avatar_url, origin) : null;
  if (previous && previous !== key && previous.startsWith(`${PREFIX}${agentId}-`)) await env.ATTACHMENTS.delete(previous);
}
