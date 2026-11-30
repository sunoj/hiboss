// Validates retained boss preferences and rejects removed notification settings.
// Exports validatePreferences and KEEP_CHANNEL_LEVELS_SQL; depends only on typed JSON records.
export function validatePreferences(prefs: Record<string, unknown>): string | null {
  if ('preferred_channel' in prefs || 'notify_priorities' in prefs) return 'use destination notification settings';
  if ('channel_notify' in prefs) return 'use PUT /api/sessions/:id/notify for a channel notify level';
  if ('quiet_hours' in prefs && prefs.quiet_hours !== null) {
    const qh = prefs.quiet_hours as Record<string, unknown>;
    if (typeof qh !== 'object' || typeof qh.start !== 'string' || typeof qh.end !== 'string') {
      return 'quiet_hours must have start and end time strings (HH:MM)';
    }
  }
  return null;
}

/**
 * The value of `preferences = …` for a whole-object write, binding the new JSON twice. The stored
 * channel_notify levels are carried over inside the same statement, so a settings save that read
 * the row before a concurrent PUT /api/sessions/:id/notify cannot undo that level.
 */
export const KEEP_CHANNEL_LEVELS_SQL = `CASE WHEN json_type(preferences, '$.channel_notify') = 'object'
  THEN json_set(?, '$.channel_notify', json(json_extract(preferences, '$.channel_notify'))) ELSE ? END`;
