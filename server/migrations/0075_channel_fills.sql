-- Typed observations from Discord order-fill embeds. A retried delivery has one economic effect.
-- Hourly provider totals are maintained in the same transaction as each observation.
CREATE TABLE channel_fills (
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  chain TEXT NOT NULL,
  tx TEXT NOT NULL,
  order_id TEXT NOT NULL,
  message_id TEXT NOT NULL,
  hour TEXT NOT NULL,
  provider TEXT NOT NULL,
  net_units INTEGER,
  template TEXT,
  candidates TEXT,
  PRIMARY KEY (session_id, chain, tx, order_id)
);

CREATE INDEX idx_channel_fill_template ON channel_fills(session_id, template) WHERE template IS NOT NULL;

CREATE TABLE channel_fill_hours (
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  hour TEXT NOT NULL,
  provider TEXT NOT NULL,
  fills INTEGER NOT NULL,
  priced INTEGER NOT NULL,
  net_units INTEGER NOT NULL,
  PRIMARY KEY (session_id, hour, provider)
);

CREATE TABLE channel_templates (
  session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  template TEXT NOT NULL,
  next_attempt INTEGER NOT NULL,
  field TEXT,
  PRIMARY KEY (session_id, template)
);

CREATE TRIGGER channel_fill_count AFTER INSERT ON channel_fills BEGIN
  INSERT INTO channel_fill_hours VALUES
    (NEW.session_id, NEW.hour, NEW.provider, 1, NEW.net_units IS NOT NULL, COALESCE(NEW.net_units, 0))
  ON CONFLICT(session_id, hour, provider) DO UPDATE SET fills = fills + 1,
    priced = priced + excluded.priced, net_units = net_units + excluded.net_units;
END;

CREATE TRIGGER channel_fill_price AFTER UPDATE OF net_units ON channel_fills
WHEN OLD.net_units IS NULL AND NEW.net_units IS NOT NULL BEGIN
  UPDATE channel_fill_hours SET priced = priced + 1, net_units = net_units + NEW.net_units
    WHERE session_id = NEW.session_id AND hour = NEW.hour AND provider = NEW.provider;
END;

-- One daily inference counter per session, including retries after a provider outage.
CREATE TABLE channel_template_usage (
  session_id TEXT PRIMARY KEY REFERENCES sessions(id) ON DELETE CASCADE,
  day INTEGER NOT NULL,
  calls INTEGER NOT NULL
);
