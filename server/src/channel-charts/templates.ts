// Resolves unfamiliar fill labels outside webhook delivery using closed-set TypeSafe choices.
// Only labels leave the Worker. Local title and signed USD field values must agree before pricing a fill.
import type { Env } from '../types';

interface Choice { choice?: string; confidence?: number }
const retrySeconds = 300;
const dailyLimit = 8;

async function infer(key: string, template: string): Promise<string | null> {
  const labels: string[] = JSON.parse(template);
  const ids = labels.map((_, i) => 'field_' + i);
  const criteria = Object.fromEntries(labels.map((label, i) => [ids[i], label]));
  criteria.absent = 'No field explicitly reports realized net profit after costs';
  const response = await fetch('https://api.typesafe.ai/v1/systemone', {
    method: 'POST', signal: AbortSignal.timeout(8000), redirect: 'error',
    headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
    body: JSON.stringify({ model: 'jev-latest', state: { fields: labels }, questions: {
      net: { type: 'choice', criteria, instructions: 'Select the field for realized net profit in USD.' },
    } }),
  });
  if (!response.ok) throw new Error('Template lookup unavailable');
  const result = await response.json<{ answers?: { net?: Choice } }>();
  const answer = result?.answers?.net;
  if (typeof answer?.confidence !== 'number' || answer.confidence < 0.95) return null;
  return labels[ids.indexOf(answer.choice ?? '')] ?? null;
}

async function apply(db: D1Database, session: string, template: string, field: string): Promise<void> {
  const path = '$."' + field + '"';
  await db.prepare(`UPDATE channel_fills SET net_units = json_extract(candidates, ?),
    template = NULL, candidates = NULL WHERE session_id = ? AND template = ?
    AND json_type(candidates, ?) = 'integer'`).bind(path, session, template, path).run();
}

export async function resolveTemplate(env: Env, session: string, template: string): Promise<void> {
  if (!env.TYPESAFE_API_KEY) return;
  const stored = await env.DB.prepare('SELECT field FROM channel_templates WHERE session_id = ? AND template = ?')
    .bind(session, template).first<{ field: string | null }>();
  if (stored?.field) return apply(env.DB, session, template, stored.field);
  const now = Math.floor(Date.now() / 1000);
  const lease = await env.DB.prepare(`INSERT INTO channel_templates (session_id, template, next_attempt)
    VALUES (?, ?, ?)
    ON CONFLICT(session_id, template) DO UPDATE SET next_attempt = excluded.next_attempt
      WHERE field IS NULL AND next_attempt <= ? RETURNING template`)
    .bind(session, template, now + retrySeconds, now)
    .first();
  if (!lease) return;
  const day = Math.floor(now / 86400);
  const allowed = await env.DB.prepare(`INSERT INTO channel_template_usage VALUES (?, ?, 1)
    ON CONFLICT(session_id) DO UPDATE SET day = excluded.day,
      calls = CASE WHEN day < excluded.day THEN 1 ELSE calls + 1 END
      WHERE day < excluded.day OR (day = excluded.day AND calls < ?) RETURNING calls`)
    .bind(session, day, dailyLimit).first();
  if (!allowed) return;
  let field: string | null;
  try {
    field = await infer(env.TYPESAFE_API_KEY, template);
  } catch {
    // A timeout or a failed response is no answer: give the call back and retry after the lease.
    await env.DB.prepare(`UPDATE channel_template_usage SET calls = calls - 1
      WHERE session_id = ? AND day = ? AND calls > 0`).bind(session, day).run();
    return;
  }
  if (!field) {
    await env.DB.prepare('UPDATE channel_templates SET next_attempt = ? WHERE session_id = ? AND template = ?')
      .bind(now + 86400, session, template).run();
    return;
  }
  await env.DB.prepare('UPDATE channel_templates SET field = ? WHERE session_id = ? AND template = ?')
    .bind(field, session, template).run();
  await apply(env.DB, session, template, field);
}
