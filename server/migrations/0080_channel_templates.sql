-- Generic channel templates replace the sender-specific fill reader. The old rows are dropped without an
-- import: an imported identity would not equal the one a template mints, so import plus the activation
-- backfill would count every event twice. Activation rebuilds the 24-hour window the chart shows.
DROP TRIGGER IF EXISTS channel_fill_count;

DROP TRIGGER IF EXISTS channel_fill_price;

DROP INDEX IF EXISTS idx_channel_fill_template;

DROP TABLE IF EXISTS channel_fill_hours;

DROP TABLE IF EXISTS channel_fills;

DROP TABLE IF EXISTS channel_templates;

DROP TABLE IF EXISTS channel_template_usage;

-- One row per channel and message shape; spec is validated JSON (at most 2 KiB).
CREATE TABLE channel_templates (
  id TEXT PRIMARY KEY,
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  spec TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('proposed', 'active', 'disabled')),
  source TEXT NOT NULL CHECK (source IN ('ai', 'boss', 'agent')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- The per-post lookup: a channel's active templates in creation order.
CREATE INDEX idx_channel_templates_session ON channel_templates(session_id, status, created_at);

-- One event per template identity (a SHA-256 hex digest), so a repeated delivery counts once.
CREATE TABLE channel_records (
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  template_id TEXT NOT NULL REFERENCES channel_templates(id) ON DELETE CASCADE,
  identity TEXT NOT NULL,
  message_id TEXT NOT NULL,
  hour TEXT NOT NULL,
  series TEXT NOT NULL,
  value_units INTEGER,
  PRIMARY KEY (session_id, template_id, identity)
);

-- Leads with template_id: the cascade from a deleted template and a rebuild's window delete by hour.
CREATE INDEX idx_channel_records_template ON channel_records(template_id, hour);

CREATE TABLE channel_record_hours (
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  template_id TEXT NOT NULL REFERENCES channel_templates(id) ON DELETE CASCADE,
  hour TEXT NOT NULL,
  series TEXT NOT NULL,
  events INTEGER NOT NULL,
  valued INTEGER NOT NULL,
  value_units INTEGER NOT NULL,
  PRIMARY KEY (session_id, template_id, hour, series)
);

CREATE INDEX idx_channel_record_hours_template ON channel_record_hours(template_id, hour);

-- The series names admitted per template and UTC day (at most 24; the rest count under "Other"), so the
-- daily cap is an indexed count of at most 24 rows instead of a distinct count over hourly rows.
CREATE TABLE channel_record_series (
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  template_id TEXT NOT NULL REFERENCES channel_templates(id) ON DELETE CASCADE,
  day TEXT NOT NULL,
  series TEXT NOT NULL,
  PRIMARY KEY (session_id, template_id, day, series)
);

CREATE INDEX idx_channel_record_series_template ON channel_record_series(template_id, day);

-- Hourly totals change in the same transaction as each new record; a conflicting insert fires nothing.
CREATE TRIGGER channel_record_count AFTER INSERT ON channel_records BEGIN
  INSERT INTO channel_record_hours VALUES (NEW.session_id, NEW.template_id, NEW.hour, NEW.series, 1,
    NEW.value_units IS NOT NULL, COALESCE(NEW.value_units, 0))
  ON CONFLICT(session_id, template_id, hour, series) DO UPDATE SET events = events + 1,
    valued = valued + excluded.valued, value_units = value_units + excluded.value_units;
END;

-- A record under its own series name admits that name for its day, in the same transaction.
CREATE TRIGGER channel_record_admit AFTER INSERT ON channel_records WHEN NEW.series <> 'Other' BEGIN
  INSERT OR IGNORE INTO channel_record_series VALUES (NEW.session_id, NEW.template_id, substr(NEW.hour, 1, 10),
    NEW.series);
END;

-- One daily proposal counter per channel, including calls given back after a provider failure.
CREATE TABLE channel_template_usage (
  session_id TEXT PRIMARY KEY REFERENCES sessions(id) ON DELETE CASCADE,
  day INTEGER NOT NULL,
  calls INTEGER NOT NULL,
  next_attempt INTEGER NOT NULL DEFAULT 0
);
