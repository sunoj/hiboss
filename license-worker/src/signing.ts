// Ed25519 offline license key signing and verification compatible with HibossKit.
// Exports signLicenseKey, verifyLicenseKey, and base64url helpers.
// Uses Web Crypto Ed25519 (Cloudflare Workers and Node 20+).

import type { LicensePayload } from './types';

export const LICENSE_PREFIX = 'HIBOSS-PRO-';

export function toBase64Url(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i += 1) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function fromBase64Flexible(input: string): Uint8Array<ArrayBuffer> {
  let normalized = input.trim().replace(/-/g, '+').replace(/_/g, '/');
  const rem = normalized.length % 4;
  if (rem === 2) normalized += '==';
  else if (rem === 3) normalized += '=';
  else if (rem === 1) throw new Error('invalid base64 length');
  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function canonicalPayloadJson(payload: LicensePayload): string {
  // Keys sorted lexicographically to match Swift's JSONEncoder.outputFormatting = [.sortedKeys].
  return JSON.stringify({
    id: payload.id,
    issued_at: payload.issued_at,
    plan: payload.plan,
    v: payload.v,
  });
}

export async function signLicenseKey(
  payload: LicensePayload,
  privateKeyPkcs8Base64: string,
): Promise<string> {
  const keyBytes = fromBase64Flexible(privateKeyPkcs8Base64);
  const privateKey = await crypto.subtle.importKey(
    'pkcs8',
    keyBytes,
    { name: 'Ed25519' },
    false,
    ['sign'],
  );
  const payloadSegment = toBase64Url(new TextEncoder().encode(canonicalPayloadJson(payload)));
  const sigBuffer = await crypto.subtle.sign(
    'Ed25519',
    privateKey,
    new TextEncoder().encode(payloadSegment),
  );
  return `${LICENSE_PREFIX}${payloadSegment}.${toBase64Url(new Uint8Array(sigBuffer))}`;
}

export async function verifyLicenseKey(
  rawKey: string,
  rawPublicKeyBase64: string,
): Promise<LicensePayload | null> {
  const key = rawKey.trim();
  if (!key.startsWith(LICENSE_PREFIX)) return null;
  const parts = key.slice(LICENSE_PREFIX.length).split('.');
  if (parts.length !== 2) return null;
  const [payloadSegment, sigSegment] = parts;
  let sigBytes: Uint8Array<ArrayBuffer>;
  let pubBytes: Uint8Array<ArrayBuffer>;
  try {
    sigBytes = fromBase64Flexible(sigSegment);
    pubBytes = fromBase64Flexible(rawPublicKeyBase64);
  } catch {
    return null;
  }
  if (sigBytes.length !== 64 || pubBytes.length !== 32) return null;

  const publicKey = await crypto.subtle.importKey(
    'raw',
    pubBytes,
    { name: 'Ed25519' },
    false,
    ['verify'],
  );
  const ok = await crypto.subtle.verify(
    'Ed25519',
    publicKey,
    sigBytes,
    new TextEncoder().encode(payloadSegment),
  );
  if (!ok) return null;
  try {
    const bytes = fromBase64Flexible(payloadSegment);
    const decoded = JSON.parse(new TextDecoder().decode(bytes)) as LicensePayload;
    if (decoded.v !== 1 || decoded.plan !== 'pro_lifetime' || !decoded.id || !decoded.issued_at) {
      return null;
    }
    return decoded;
  } catch {
    return null;
  }
}
