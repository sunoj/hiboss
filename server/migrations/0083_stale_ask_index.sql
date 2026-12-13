-- Restrict the hourly sweep to unresolved asks without deadlines.
-- Match OPEN_ASK_SQL and STALE_ASK_SQL. The clock belongs in the query, never in the index.
CREATE INDEX idx_messages_stale_asks ON messages(julianday(created_at))
  WHERE expires_at IS NULL AND direction = 'agent_to_boss' AND status IN ('sent', 'delivered', 'read')
    AND (CASE WHEN json_valid(metadata) THEN json_array_length(metadata, '$.options') > 0 ELSE 0 END
         OR mode = 'blocking');
