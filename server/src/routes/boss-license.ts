// Boss Pro license sync endpoints (GET/PUT /api/boss/me/license).
// Exports bossLicenseRouter and validateProLicensePayload for cross-device license sync.
// Depends on Hono, bossAuth context helpers, D1 bindings, and audit logging.

import { Hono } from 'hono';
import type { Env } from '../types';
import { getBossId } from '../middleware/auth';
import { logAudit } from '../audit';

export interface BossLicenseRow {
  plan: 'pro_lifetime';
  source: 'app_store' | 'license_key';
  product_id: string | null;
  transaction_id: string | null;
  license_key: string | null;
  license_id: string | null;
  purchased_at: string;
}

const MAX_KEY_LENGTH = 1024;
const MAX_FIELD_LENGTH = 128;

function trimString(value: unknown, maxLength: number): string | null {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  if (!trimmed || trimmed.length > maxLength) return null;
  return trimmed;
}

export function validateProLicensePayload(
  raw: unknown,
): { value: BossLicenseRow } | { error: string } {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return { error: 'license payload must be an object' };
  }
  const body = raw as Record<string, unknown>;
  if (body.plan !== 'pro_lifetime') {
    return { error: 'plan must be pro_lifetime' };
  }
  const source = body.source;
  if (source !== 'app_store' && source !== 'license_key') {
    return { error: 'source must be app_store or license_key' };
  }
  const purchasedAt = trimString(body.purchased_at, 64);
  if (!purchasedAt || Number.isNaN(Date.parse(purchasedAt))) {
    return { error: 'purchased_at must be a valid ISO timestamp' };
  }

  return licenseFields(body, source, purchasedAt);
}

function licenseFields(
  body: Record<string, unknown>,
  source: BossLicenseRow['source'],
  purchasedAt: string,
): { value: BossLicenseRow } | { error: string } {
  if (source === 'app_store') {
    const transactionId = trimString(body.transaction_id, MAX_FIELD_LENGTH);
    if (!transactionId) return { error: 'transaction_id is required for app_store' };
    const productId = trimString(body.product_id, MAX_FIELD_LENGTH);
    const licenseId = trimString(body.license_id, MAX_FIELD_LENGTH) ?? transactionId;
    return {
      value: {
        plan: 'pro_lifetime',
        source,
        product_id: productId,
        transaction_id: transactionId,
        license_key: null,
        license_id: licenseId,
        purchased_at: purchasedAt,
      },
    };
  }

  const licenseKey = trimString(body.license_key, MAX_KEY_LENGTH);
  if (!licenseKey || !licenseKey.startsWith('HIBOSS-PRO-')) {
    return { error: 'license_key must start with HIBOSS-PRO-' };
  }
  const licenseId = trimString(body.license_id, MAX_FIELD_LENGTH);
  return {
    value: {
      plan: 'pro_lifetime',
      source,
      product_id: null,
      transaction_id: null,
      license_key: licenseKey,
      license_id: licenseId,
      purchased_at: purchasedAt,
    },
  };
}

const routes = new Hono<{ Bindings: Env }>({});

/** GET /api/boss/me/license — returns this boss's synced HiBoss Pro license, or null. */
routes.get('/me/license', async (c) => {
  c.header('Cache-Control', 'private, no-store');
  const bossId = getBossId(c);
  const row = await c.env.DB.prepare(
    `SELECT plan, source, product_id, transaction_id, license_key, license_id, purchased_at
     FROM boss_licenses WHERE boss_id = ?`,
  )
    .bind(bossId)
    .first<BossLicenseRow>();
  return c.json({ license: row ?? null });
});

/** PUT /api/boss/me/license — saves or updates this boss's synced HiBoss Pro license. */
routes.put('/me/license', async (c) => {
  c.header('Cache-Control', 'private, no-store');
  const bossId = getBossId(c);
  let payload: unknown;
  try {
    payload = await c.req.json();
  } catch {
    return c.text('invalid JSON body', 400);
  }
  const validated = validateProLicensePayload(payload);
  if ('error' in validated) return c.text(validated.error, 400);

  const row = validated.value;
  await c.env.DB.prepare(
    `INSERT INTO boss_licenses (
       boss_id, plan, source, product_id, transaction_id, license_key, license_id, purchased_at, updated_at
     ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, datetime('now'))
     ON CONFLICT(boss_id) DO UPDATE SET
       plan = excluded.plan,
       source = excluded.source,
       product_id = excluded.product_id,
       transaction_id = excluded.transaction_id,
       license_key = excluded.license_key,
       license_id = excluded.license_id,
       purchased_at = excluded.purchased_at,
       updated_at = datetime('now')`,
  )
    .bind(
      bossId,
      row.plan,
      row.source,
      row.product_id,
      row.transaction_id,
      row.license_key,
      row.license_id,
      row.purchased_at,
    )
    .run();

  c.executionCtx.waitUntil(
    logAudit(c.env, 'boss', bossId, 'boss.pro_license', 'boss', bossId, row.source),
  );
  return c.json({ license: row });
});

export const bossLicenseRouter = routes;
