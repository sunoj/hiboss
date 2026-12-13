// Shared environment bindings and license types for the HiBoss Pro license Worker.
// Exports Env, LicensePayload, and StoredLicense.

import type { D1Database } from '@cloudflare/workers-types';

export interface Env {
  DB: D1Database;
  PUBLIC_ORIGIN: string;
  STRIPE_API_KEY: string;
  STRIPE_WEBHOOK_SECRET: string;
  STRIPE_PRICE_ID?: string;
  LICENSE_SIGNING_PRIVATE_KEY: string;
}

export interface LicensePayload {
  id: string;
  issued_at: string;
  plan: 'pro_lifetime';
  v: 1;
}

export interface StoredLicense {
  checkout_session_id: string;
  license_id: string;
  license_key: string | null;
  status: 'pending' | 'fulfilled' | 'failed';
  amount_total: number | null;
  currency: string | null;
  created_at: string;
}
