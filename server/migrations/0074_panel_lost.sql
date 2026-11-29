-- Preserve existing lifecycle and checkpoint fields for older Workers.
-- Add loss history only where the stored object has no value for that key.
UPDATE panels SET lifecycle_json = json_insert(lifecycle_json, '$.lostAt', NULL, '$.lostReason', NULL)
WHERE json_type(lifecycle_json, '$.lostAt') IS NULL OR json_type(lifecycle_json, '$.lostReason') IS NULL;

CREATE INDEX IF NOT EXISTS idx_panels_active_created ON panels(created_at)
WHERE json_extract(lifecycle_json, '$.taskState') IN ('running', 'paused');

CREATE INDEX IF NOT EXISTS idx_panels_agent_session ON panels(agent_id, session_id);
