-- Remove visibility deadlines from stored panel metadata and checkpoints.
-- Preserve request and producer lease deadlines.
UPDATE panels SET lifecycle_json = json_set(
  json_remove(lifecycle_json, '$.ttlSeconds', '$.expiresAt', '$.dismissAt', '$.dismissalPolicy'),
  '$.lostAt', NULL, '$.lostReason', NULL
), final_snapshot_json = json_remove(final_snapshot_json, '$.expiresAt');

UPDATE panel_operations SET receipt_json = json_remove(receipt_json,
  '$.expiresAt', '$.ttlSeconds', '$.lifecycle.ttlSeconds', '$.lifecycle.expiresAt',
  '$.lifecycle.dismissAt', '$.lifecycle.dismissalPolicy', '$.finalSnapshot.expiresAt');
UPDATE panel_operations SET receipt_json = json_set(receipt_json,
  '$.lifecycle.lostAt', NULL, '$.lifecycle.lostReason', NULL)
WHERE json_type(receipt_json, '$.lifecycle') = 'object';
