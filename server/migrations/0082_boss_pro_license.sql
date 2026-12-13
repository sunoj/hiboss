-- Records submitted by authenticated clients. Purchase verification remains on the client.
-- Per-boss HiBoss Pro lifetime license synced across iOS and macOS clients.
CREATE TABLE boss_licenses (
  boss_id TEXT PRIMARY KEY REFERENCES bosses(id) ON DELETE CASCADE,
  plan TEXT NOT NULL CHECK (plan = 'pro_lifetime'),
  source TEXT NOT NULL CHECK (source IN ('app_store', 'license_key')),
  product_id TEXT,
  transaction_id TEXT,
  license_key TEXT,
  license_id TEXT,
  purchased_at TEXT NOT NULL,
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);
