-- Record existing terminal outcomes for each panel's target boss.
-- Keep the JSON version read by clients in sync with the SQL version used for CAS.
INSERT INTO panel_preferences (panel_id, boss_id, preference_version, value_json)
SELECT panel_id, target_boss_id, 1, json_object(
  'preferenceVersion', 1,
  'placement', 'automatic',
  'seenTerminalVersion', metadata_version,
  'acknowledgedTerminalVersion', metadata_version
)
FROM panels
WHERE json_extract(lifecycle_json, '$.taskState') IN ('completed', 'cancelled', 'failed')
ON CONFLICT(panel_id, boss_id) DO UPDATE SET
  preference_version = panel_preferences.preference_version + 1,
  value_json = json_set(panel_preferences.value_json,
    '$.preferenceVersion', panel_preferences.preference_version + 1,
    '$.seenTerminalVersion', json_extract(excluded.value_json, '$.seenTerminalVersion'),
    '$.acknowledgedTerminalVersion', json_extract(excluded.value_json, '$.acknowledgedTerminalVersion')
  )
WHERE json_type(panel_preferences.value_json, '$.seenTerminalVersion') IS NOT 'integer'
   OR json_extract(panel_preferences.value_json, '$.seenTerminalVersion')
      IS NOT json_extract(excluded.value_json, '$.seenTerminalVersion')
   OR json_type(panel_preferences.value_json, '$.acknowledgedTerminalVersion') IS NOT 'integer'
   OR json_extract(panel_preferences.value_json, '$.acknowledgedTerminalVersion')
      IS NOT json_extract(excluded.value_json, '$.acknowledgedTerminalVersion');
