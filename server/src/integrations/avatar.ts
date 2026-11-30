// Integration avatars: an admin's fixed choice, or one copy of a webhook sender's avatar_url, both
// served from HiBoss attachments so the apps never load an image from the sender's host.
// Exports setIntegrationAvatar and cacheSenderAvatar; depends on D1 and the ATTACHMENTS bucket.
import type { Env } from '../types';

const MAX_BYTES = 1024 * 1024;
const TYPES: Record<string, string> = { 'image/png': 'png', 'image/jpeg': 'jpg', 'image/gif': 'gif', 'image/webp': 'webp' };

/** Only an image already stored on this server, so a fixed avatar never points devices elsewhere. */
export async function setIntegrationAvatar(env: Env, agentId: string, avatarUrl: string | null, origin: string):
  Promise<'ok' | 'invalid' | 'not_found'> {
  if (avatarUrl !== null && !avatarUrl.startsWith(`${origin}/api/attachments/`)) return 'invalid';
  const updated = await env.DB.prepare(`UPDATE api_keys SET avatar_url = ?, avatar_source = ?
    WHERE id = ? AND kind = 'integration' RETURNING id`)
    .bind(avatarUrl, avatarUrl === null ? null : 'manual', agentId).first<{ id: string }>();
  return updated ? 'ok' : 'not_found';
}

async function digest(value: string): Promise<string> {
  const bytes = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value)));
  return [...bytes.slice(0, 8)].map(byte => byte.toString(16).padStart(2, '0')).join('');
}

/** Reads at most MAX_BYTES; a longer or untyped body is refused rather than stored. */
async function fetchImage(source: URL): Promise<{ bytes: ArrayBuffer; type: string } | null> {
  const response = await fetch(source.toString(), { redirect: 'follow', signal: AbortSignal.timeout(5000) });
  const type = (response.headers.get('content-type') ?? '').split(';', 1)[0].trim().toLowerCase();
  if (!response.ok || !TYPES[type]) return null;
  const declared = Number(response.headers.get('content-length') ?? '0');
  if (declared > MAX_BYTES) return null;
  const bytes = await response.arrayBuffer();
  return bytes.byteLength > 0 && bytes.byteLength <= MAX_BYTES ? { bytes, type } : null;
}

/**
 * Stores one copy of a sender's https avatar for the integration, unless an admin fixed its avatar
 * or this source is already stored. Runs after the webhook response; failures leave the avatar as is.
 */
export async function cacheSenderAvatar(env: Env, agentId: string, avatarUrl: string, requestUrl: string): Promise<void> {
  let source: URL;
  try { source = new URL(avatarUrl); } catch { return; }
  const origin = new URL(requestUrl);
  if (source.protocol !== 'https:' || source.host === origin.host) return;
  const row = await env.DB.prepare("SELECT avatar_source FROM api_keys WHERE id = ? AND kind = 'integration'")
    .bind(agentId).first<{ avatar_source: string | null }>();
  if (!row || row.avatar_source === 'manual' || row.avatar_source === source.toString()) return;
  const image = await fetchImage(source);
  if (!image) return;
  const key = `avatars/${agentId}-${await digest(source.toString())}.${TYPES[image.type]}`;
  await env.ATTACHMENTS.put(key, image.bytes, { httpMetadata: { contentType: image.type } });
  await env.DB.prepare(`UPDATE api_keys SET avatar_url = ?, avatar_source = ?
    WHERE id = ? AND kind = 'integration' AND (avatar_source IS NULL OR avatar_source <> 'manual')`)
    .bind(`${origin.protocol}//${origin.host}/api/attachments/${key}`, source.toString(), agentId).run();
}
