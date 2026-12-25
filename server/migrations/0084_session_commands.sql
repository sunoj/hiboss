-- Commands an agent offers in one session, replaced as a whole list.
-- Kept off `sessions`: the inventory reads every session row on each client refresh.
CREATE TABLE session_commands (
  session_id TEXT PRIMARY KEY REFERENCES sessions(id) ON DELETE CASCADE,
  commands TEXT NOT NULL,
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);
