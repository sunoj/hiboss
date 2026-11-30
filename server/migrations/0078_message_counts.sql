-- Message totals per agent and direction, kept by triggers, so a history page reads one row per
-- agent instead of counting every message it can see. Statements are separated by blank lines
-- because trigger bodies hold inner semicolons.
CREATE TABLE message_counts (
  agent_id TEXT NOT NULL,
  direction TEXT NOT NULL,
  total INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (agent_id, direction)
) WITHOUT ROWID;

CREATE TRIGGER message_counts_insert AFTER INSERT ON messages
BEGIN
  INSERT OR IGNORE INTO message_counts (agent_id, direction, total) VALUES (NEW.agent_id, NEW.direction, 0);
  UPDATE message_counts SET total = total + 1 WHERE agent_id = NEW.agent_id AND direction = NEW.direction;
END;

CREATE TRIGGER message_counts_delete AFTER DELETE ON messages
BEGIN
  UPDATE message_counts SET total = total - 1 WHERE agent_id = OLD.agent_id AND direction = OLD.direction;
END;

CREATE TRIGGER message_counts_move AFTER UPDATE OF agent_id, direction ON messages
WHEN OLD.agent_id IS NOT NEW.agent_id OR OLD.direction IS NOT NEW.direction
BEGIN
  UPDATE message_counts SET total = total - 1 WHERE agent_id = OLD.agent_id AND direction = OLD.direction;
  INSERT OR IGNORE INTO message_counts (agent_id, direction, total) VALUES (NEW.agent_id, NEW.direction, 0);
  UPDATE message_counts SET total = total + 1 WHERE agent_id = NEW.agent_id AND direction = NEW.direction;
END;

-- Backfilled after the triggers exist, so a write that lands meanwhile is never lost: the
-- replace sets each total from a full count that already includes it.
INSERT OR REPLACE INTO message_counts (agent_id, direction, total)
SELECT agent_id, direction, COUNT(*) FROM messages GROUP BY agent_id, direction;

-- The agent list collects each agent's distinct projects with one index seek per project.
CREATE INDEX idx_sessions_agent_project ON sessions(agent_id, project_id) WHERE project_id IS NOT NULL;
