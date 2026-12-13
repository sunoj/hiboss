// Stripe webhook HMAC-SHA256 verification and fulfillment logic.
// Exports verifyStripeSignature and processStripeEvent.
// Follows Stripe best practices: handles completed + async_payment_succeeded gated on payment_status.

import type { D1Database } from '@cloudflare/workers-types';
import { signLicenseKey } from './signing.ts';
import type { LicensePayload, StoredLicense } from './types';

const SIGNATURE_TOLERANCE_SECONDS = 300;

export interface StripeCheckoutSessionObject {
  id: string;
  metadata?: { plan?: string };
  payment_status?: string;
  amount_total?: number | null;
  currency?: string | null;
}

export interface StripeEventEnvelope {
  id: string;
  type: string;
  data: {
    object: StripeCheckoutSessionObject;
  };
}

function hexEncode(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

export async function verifyStripeSignature(
  rawBody: string,
  signatureHeader: string | null,
  webhookSecret: string,
  nowSeconds: number = Math.floor(Date.now() / 1000),
): Promise<boolean> {
  if (!signatureHeader || !webhookSecret) return false;
  const pairs = signatureHeader.split(',').map((part) => part.trim().split('=', 2));
  const timestamp = pairs.find(([k]) => k === 't')?.[1];
  const signatures = pairs.filter(([k, v]) => k === 'v1' && Boolean(v)).map(([, v]) => v);
  if (!timestamp || signatures.length === 0) return false;

  const tsNum = Number(timestamp);
  if (!Number.isFinite(tsNum) || Math.abs(nowSeconds - tsNum) > SIGNATURE_TOLERANCE_SECONDS) {
    return false;
  }

  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(webhookSecret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const mac = await crypto.subtle.sign(
    'HMAC',
    key,
    new TextEncoder().encode(`${timestamp}.${rawBody}`),
  );
  const expected = hexEncode(new Uint8Array(mac));
  return signatures.some((sig) => timingSafeEqual(sig, expected));
}

export interface FulfillmentResult {
  action: 'fulfilled' | 'pending' | 'failed' | 'ignored';
  license?: StoredLicense;
}

export async function processStripeEvent(
  event: StripeEventEnvelope,
  db: D1Database,
  privateKeyPkcs8Base64: string,
  nowIso: string = new Date().toISOString(),
): Promise<FulfillmentResult> {
  const session = event.data?.object;
  if (!session?.id || session.metadata?.plan !== 'pro_lifetime') return { action: 'ignored' };
  const failed = event.type === 'checkout.session.async_payment_failed';
  if (!failed && event.type !== 'checkout.session.completed'
      && event.type !== 'checkout.session.async_payment_succeeded') {
    return { action: 'ignored' };
  }

  const status = session.payment_status;
  if (!failed && status !== 'unpaid' && status !== 'paid' && status !== 'no_payment_required') {
    return { action: 'ignored' };
  }
  const row = await reserveLicense(db, session, failed);
  if (row.status === 'fulfilled') return { action: 'fulfilled', license: row };
  if (failed || status === 'unpaid') return { action: row.status };

  const payload: LicensePayload = {
    v: 1,
    id: row.license_id,
    plan: 'pro_lifetime',
    issued_at: nowIso,
  };
  const key = await signLicenseKey(payload, privateKeyPkcs8Base64);
  await db.prepare(
    `UPDATE licenses SET license_key = ?, status = 'fulfilled', amount_total = ?, currency = ?,
       updated_at = datetime('now') WHERE checkout_session_id = ? AND status != 'fulfilled'`,
  ).bind(key, session.amount_total ?? null, session.currency ?? null, session.id).run();
  return { action: 'fulfilled', license: await readLicense(db, session.id) };
}

async function readLicense(db: D1Database, id: string): Promise<StoredLicense> {
  const row = await db.prepare('SELECT * FROM licenses WHERE checkout_session_id = ?')
    .bind(id).first<StoredLicense>();
  if (!row) throw new Error('License reservation missing');
  return row;
}

// Reserve one ID before signing. Concurrent deliveries share the winner's ID and signed key.
async function reserveLicense(
  db: D1Database,
  session: StripeCheckoutSessionObject,
  failed: boolean,
): Promise<StoredLicense> {
  const id = `lic_${crypto.randomUUID().replace(/-/g, '').slice(0, 16)}`;
  await db.prepare(
    `INSERT INTO licenses (checkout_session_id, license_id, status, amount_total, currency)
     VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(checkout_session_id) DO UPDATE SET status = 'failed', updated_at = datetime('now')
     WHERE excluded.status = 'failed' AND licenses.status = 'pending'`,
  ).bind(session.id, id, failed ? 'failed' : 'pending', session.amount_total ?? null,
    session.currency ?? null).run();
  return readLicense(db, session.id);
}
