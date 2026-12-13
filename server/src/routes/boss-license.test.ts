// Regression tests for boss Pro license sync endpoints and payload validation.
// Depends on authenticated Worker requests and isolated boss fixtures.

import { beforeAll, describe, expect, it } from 'vitest';
import { SELF } from 'cloudflare:test';
import { seedBossToken, seedDatabase } from '../test-helpers';
import { testRequest } from '../test-request';
import { validateProLicensePayload } from './boss-license';

beforeAll(async () => {
  await seedDatabase();
  await seedBossToken('Boss A', 'admin', 'lic-boss-a', 'lic-boss-a');
  await seedBossToken('Boss B', 'viewer', 'lic-boss-b', 'lic-boss-b');
});

function headersFor(token: string): Record<string, string> {
  return { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
}

const endpoint = 'http://localhost/api/boss/me/license';

describe('Boss Pro license sync', () => {
  it('requires boss authentication for both operations', async () => {
    for (const method of ['GET', 'PUT']) {
      const response = await SELF.fetch(endpoint, { method });
      expect(response.status).toBe(401);
    }
  });

  it('returns null before any license is synced', async () => {
    const res = await SELF.fetch(endpoint, {
      headers: headersFor('lic-boss-a'),
    });
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ license: null });
  });

  it('stores and retrieves an App Store license scoped to the caller', async () => {
    const payload = {
      plan: 'pro_lifetime',
      source: 'app_store',
      product_id: 'ai.hiboss.app.pro.lifetime',
      transaction_id: '200000012345',
      purchased_at: '2026-12-02T09:00:00Z',
    };
    const putRes = await testRequest('PUT', endpoint, headersFor('lic-boss-a'), payload);
    expect(putRes.status).toBe(200);

    const getA = await SELF.fetch(endpoint, { headers: headersFor('lic-boss-a') });
    const dataA = await getA.json() as { license: Record<string, unknown> };
    expect(dataA.license.source).toBe('app_store');
    expect(dataA.license.transaction_id).toBe('200000012345');

    // Boss B remains isolated.
    const getB = await SELF.fetch(endpoint, { headers: headersFor('lic-boss-b') });
    expect(await getB.json()).toEqual({ license: null });
  });

  it('stores a client-supplied license key and rejects malformed payloads', async () => {
    const putB = await testRequest('PUT', endpoint, headersFor('lic-boss-b'), {
      plan: 'pro_lifetime',
      source: 'license_key',
      license_key: 'HIBOSS-PRO-eyJ2IjoxfQ.sig',
      license_id: 'lic_001',
      purchased_at: '2026-12-02T09:15:00Z',
    });
    expect(putB.status).toBe(200);

    const bad = await testRequest('PUT', endpoint, headersFor('lic-boss-b'), {
      plan: 'pro_lifetime',
      source: 'license_key',
      license_key: 'not-a-valid-key',
      purchased_at: '2026-12-02T09:15:00Z',
    });
    expect(bad.status).toBe(400);
  });

  it('validates payloads cleanly', () => {
    expect('error' in validateProLicensePayload(null)).toBe(true);
    expect('error' in validateProLicensePayload({ plan: 'other', source: 'app_store' })).toBe(true);
    expect('error' in validateProLicensePayload({
      plan: 'pro_lifetime',
      source: 'app_store',
      purchased_at: 'not-a-date',
      transaction_id: '1',
    })).toBe(true);
  });
});
