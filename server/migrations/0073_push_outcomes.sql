-- One row per message push attempt per boss device, so a missed notification can be traced
-- to the server, the push provider or the device. `device` is the token's first 8 hex digits, never
-- the token. A push the boss's preferences suppressed is recorded too. Rows older than 30 days are
-- swept by cron.
CREATE TABLE push_outcomes (
  id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
  message_id TEXT NOT NULL,
  boss_id TEXT NOT NULL,
  device TEXT,
  environment TEXT NOT NULL,
  transport TEXT NOT NULL,
  ok INTEGER NOT NULL,
  reason TEXT,
  pruned INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE INDEX idx_push_outcomes_message ON push_outcomes(message_id);
CREATE INDEX idx_push_outcomes_created ON push_outcomes(created_at);
