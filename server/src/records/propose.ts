// Proposes a template for a channel's most frequent untemplated shape. Only the shape's field labels
// leave the Worker (never values or titles): Typesafe answers three closed-set choices over them.
// Exports askRoles, takeProposalSlot, releaseProposalSlot, buildProposal, canPropose, readsShape and the limits.
import { cutUnits, extractRecord, parseAmount } from './extract';
import type { Shape } from './shapes';
import { label, parseSpec, SPEC_LIMITS, type TemplateSpec } from './spec';

export interface Roles { amount: string | null; identity: string | null; category: string | null }
export const NO_ROLES: Roles = { amount: null, identity: null, category: null };
interface Choice { choice?: unknown; confidence?: unknown }

export const PROPOSAL_ENDPOINT = 'https://api.typesafe.ai/v1/systemone';
export const DAILY_PROPOSALS = 8;
export const MIN_SHAPE_EMBEDS = 3;
const LEASE_SECONDS = 30;
const CONFIDENCE = 0.95;
const NONE = 'none';

const QUESTIONS: Record<keyof Roles, { absent: string; instructions: string }> = {
  amount: { absent: 'No field holds an amount worth totalling',
    instructions: 'Select the field holding the numeric amount to total across events (a price, profit, cost or duration).' },
  identity: { absent: 'No field identifies one event',
    instructions: 'Select the field whose value identifies one event uniquely (an id, hash, build or reference).' },
  category: { absent: 'No field names a category',
    instructions: 'Select the field naming the category that splits events into groups (a provider, service or region).' },
};

/** Labels only: the request body carries the labels and fixed instructions, nothing a sender wrote as a value. */
export async function askRoles(key: string, labels: string[]): Promise<Roles> {
  const ids = labels.map((_, index) => `field_${index}`);
  const criteria = (absent: string) => ({ ...Object.fromEntries(labels.map((name, index) => [ids[index], name])),
    [NONE]: absent });
  const questions = Object.fromEntries(Object.entries(QUESTIONS).map(([role, question]) =>
    [role, { type: 'choice', criteria: criteria(question.absent), instructions: question.instructions }]));
  const response = await fetch(PROPOSAL_ENDPOINT, {
    method: 'POST', signal: AbortSignal.timeout(8000), redirect: 'manual',
    headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ model: 'jev-latest', state: { fields: labels }, questions }),
  });
  if (!response.ok) throw new Error('Template proposal unavailable');
  const result = await response.json<{ answers?: Record<string, Choice> }>();
  const pick = (role: keyof Roles): string | null => {
    const answer = result?.answers?.[role];
    if (typeof answer?.confidence !== 'number' || answer.confidence < CONFIDENCE) return null;
    const index = ids.indexOf(typeof answer.choice === 'string' ? answer.choice : '');
    return index >= 0 ? labels[index] : null;
  };
  return { amount: pick('amount'), identity: pick('identity'), category: pick('category') };
}

/** One call in flight per channel and at most DAILY_PROPOSALS a UTC day: 'limit', 'busy' or the slot's day. */
export async function takeProposalSlot(db: D1Database, session: string, now = Date.now()): Promise<number | 'limit' | 'busy'> {
  const seconds = Math.floor(now / 1000);
  const day = Math.floor(seconds / 86400);
  const taken = await db.prepare(`INSERT INTO channel_template_usage (session_id, day, calls, next_attempt)
    VALUES (?, ?, 1, ?) ON CONFLICT(session_id) DO UPDATE SET day = excluded.day,
      calls = CASE WHEN day < excluded.day THEN 1 ELSE calls + 1 END, next_attempt = excluded.next_attempt
      WHERE (day < excluded.day OR calls < ?) AND next_attempt <= ? RETURNING calls`)
    .bind(session, day, seconds + LEASE_SECONDS, DAILY_PROPOSALS, seconds).first();
  if (taken) return day;
  const row = await db.prepare('SELECT day, calls FROM channel_template_usage WHERE session_id = ?')
    .bind(session).first<{ day: number; calls: number }>();
  return row && row.day === day && row.calls >= DAILY_PROPOSALS ? 'limit' : 'busy';
}

/** Ends the lease; a failed lookup also gives its call back. */
export async function releaseProposalSlot(db: D1Database, session: string, day: number, failed: boolean): Promise<void> {
  await db.prepare(`UPDATE channel_template_usage SET next_attempt = 0,
    calls = CASE WHEN ? AND day = ? AND calls > 0 THEN calls - 1 ELSE calls END WHERE session_id = ?`)
    .bind(failed ? 1 : 0, day, session).run();
}

/** Unit and decimals come from the shape's own values, read locally; the model never sees them. */
function valueOf(shape: Shape, field: string): TemplateSpec['value'] {
  const values = shape.embeds.map((embed) => embed.fields.find((item) => item.name.trim().toLowerCase() === field)?.value ?? '');
  const decimals = Math.min(SPEC_LIMITS.decimals, Math.max(0, ...values.map((value) => /\.(\d+)/.exec(value)?.[1].length ?? 0)));
  if (!values.some((value) => parseAmount(value, decimals) !== null)) return null;
  const sample = values.find((value) => parseAmount(value, decimals) !== null) ?? '';
  const unit = /[$€£¥]/.exec(sample)?.[0] ?? /[^\d\s.,]{1,8}$/u.exec(sample.trim())?.[0] ?? '';
  return { field, unit: cutUnits(unit, SPEC_LIMITS.unit), decimals };
}

/** The proposed spec, or null when no valid spec can be formed from the shape. */
export function buildProposal(shape: Shape, roles: Roles): TemplateSpec | null {
  const value = roles.amount ? valueOf(shape, roles.amount) : null;
  const chosen = [roles.identity, roles.category, value?.field].filter((name): name is string => !!name);
  const fields = [...new Set([...chosen, ...shape.labels])].slice(0, SPEC_LIMITS.list);
  const columns = [...new Set(chosen.length ? chosen : shape.labels.slice(0, 3))].slice(0, SPEC_LIMITS.list);
  const name = cutUnits(shape.titlePrefix || 'Events', SPEC_LIMITS.name).trim();
  const parsed = parseSpec({ version: 1, name, match: { titlePrefix: shape.titlePrefix, fields },
    identity: roles.identity ? [roles.identity] : [], series: roles.category, value, columns });
  return 'spec' in parsed ? parsed.spec : null;
}

/** The spec reads at least MIN_SHAPE_EMBEDS of the shape's own embeds (a proposal that reads nothing is no proposal). */
export function readsShape(spec: TemplateSpec, shape: Shape): boolean {
  const at = new Date(0).toISOString();
  return shape.embeds.filter((embed) => extractRecord(spec, embed, at)).length >= MIN_SHAPE_EMBEDS;
}

/**
 * Whether a proposal can be built for the shape, checked before any lookup is spent: every label is a valid
 * spec label (1 to 40 characters, still distinct as cut for display), and a spec with no roles validates
 * (a title prefix or at least one field) and reads the shape's embeds.
 */
export function canPropose(shape: Shape): boolean {
  const labels = (shape.embeds[0]?.fields ?? []).map((field) => label(field.name));
  if (labels.some((name) => !name || name.length > SPEC_LIMITS.label)) return false;
  if (new Set(shape.labels).size !== shape.labels.length) return false;
  const spec = buildProposal(shape, NO_ROLES);
  return spec !== null && readsShape(spec, shape);
}
