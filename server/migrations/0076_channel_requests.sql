-- A human decision authorizes one channel and binds its credential to the requesting agent.
-- The access decision and the resulting webhook are linked to the original message.
CREATE TABLE channel_requests (
  id TEXT PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE,
  requester TEXT NOT NULL REFERENCES api_keys(id),
  name TEXT NOT NULL,
  priority TEXT NOT NULL CHECK (priority IN ('low','normal','high')),
  expires INTEGER NOT NULL,
  decision TEXT CHECK (decision IN ('Approve','Decline')),
  boss_id TEXT REFERENCES bosses(id),
  webhook_id TEXT REFERENCES agent_webhooks(id)
);
