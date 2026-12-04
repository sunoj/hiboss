-- Per-boss "handled" state for bot-channel alerts: display state only, never notifications.
-- One row per alert a boss marked, and one watermark per boss and channel for "mark all".
CREATE TABLE channel_alerts_handled (
  boss_id TEXT NOT NULL REFERENCES bosses(id) ON DELETE CASCADE,
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  message_id TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
  handled_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  PRIMARY KEY (boss_id, message_id)
);

CREATE INDEX idx_channel_alerts_handled_session ON channel_alerts_handled(boss_id, session_id);

-- Every alert of the channel created at or before handled_through (messages.created_at as stored) is handled.
CREATE TABLE channel_alert_watermarks (
  boss_id TEXT NOT NULL REFERENCES bosses(id) ON DELETE CASCADE,
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  handled_through TEXT NOT NULL,
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  PRIMARY KEY (boss_id, session_id)
);

-- Only alert messages: a stamped alert, or an unstamped webhook message of high or critical priority.
-- CASE keeps json_extract away from rows whose metadata is not valid JSON, so their inserts never fail.
-- The expression must match ALERT_SQL in src/integrations/channel-alerts-query.ts exactly, or no query uses it.
CREATE INDEX idx_messages_channel_alerts ON messages(session_id, created_at DESC)
  WHERE CASE WHEN json_valid(metadata) THEN json_extract(metadata, '$.channel.kind') = 'alert'
    OR (json_extract(metadata, '$.channel') IS NULL AND json_extract(metadata, '$.source') = 'webhook'
      AND priority IN ('high', 'critical')) ELSE 0 END;
