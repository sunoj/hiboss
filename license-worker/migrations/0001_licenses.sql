-- Issued HiBoss Pro licenses keyed by Stripe Checkout Session ID for idempotent fulfillment.
CREATE TABLE licenses (
  checkout_session_id TEXT PRIMARY KEY,
  license_id TEXT NOT NULL UNIQUE,
  license_key TEXT,
  status TEXT NOT NULL CHECK (status IN ('pending', 'fulfilled', 'failed')),
  amount_total INTEGER,
  currency TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);
