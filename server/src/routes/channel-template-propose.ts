// POST /api/sessions/:id/templates/propose: picks the channel's most frequent untemplated shape and
// asks Typesafe which of its labels play the template roles. Exports proposeForChannel.
// Missing configuration, a busy channel and a failed provider lookup have distinct responses.
import type { Env } from '../types';
import { recentMessages, type ChannelRef } from '../records/history';
import { storedSpec } from '../records/ingest';
import {
  askRoles, buildProposal, canPropose, MIN_SHAPE_EMBEDS, readsShape, releaseProposalSlot, takeProposalSlot, type Roles,
} from '../records/propose';
import { groupShapes, seenCount } from '../records/shapes';
import { createTemplate, listTemplates, type TemplateRow } from '../records/store';
import type { TemplateSpec } from '../records/spec';

const SHAPE_WINDOW = 200;

type Refusal = { status: 404; reason: 'nothing_repeats' } | { status: 503; reason: 'unavailable' }
  | { status: 429; reason: 'daily_limit' }
  | { status: 409; reason: 'too_many_templates' | 'proposal_in_progress' }
  | { status: 502; reason: 'provider_unavailable' };
export type ProposeResult = Refusal | { row: TemplateRow; seen: number };

async function lookup(env: Env, session: string, labels: string[]): Promise<Roles | Refusal> {
  if (!env.TYPESAFE_API_KEY) return { status: 503, reason: 'unavailable' };
  if (!labels.length) return { amount: null, identity: null, category: null };
  const slot = await takeProposalSlot(env.DB, session);
  if (slot === 'limit') return { status: 429, reason: 'daily_limit' };
  // Another proposal for this channel is in flight; its answer arrives within the lease.
  if (slot === 'busy') return { status: 409, reason: 'proposal_in_progress' };
  let roles: Roles;
  try {
    roles = await askRoles(env.TYPESAFE_API_KEY, labels);
  } catch {
    await releaseProposalSlot(env.DB, session, slot, true);
    return { status: 502, reason: 'provider_unavailable' };
  }
  await releaseProposalSlot(env.DB, session, slot, false);
  return roles;
}

/**
 * Templates that are active or awaiting confirmation already cover their shapes. Shapes that cannot
 * become a valid spec are passed over before any lookup; a shape whose answer still yields no spec gives
 * way to the next one. Only when none is left: nothing_repeats.
 */
export async function proposeForChannel(env: Env, channel: ChannelRef): Promise<ProposeResult> {
  const [rows, messages] = await Promise.all([listTemplates(env.DB, channel.session),
    recentMessages(env.DB, channel, SHAPE_WINDOW)]);
  const covered = rows.filter((row) => row.status !== 'disabled').map((row) => storedSpec(row.spec))
    .filter((spec): spec is TemplateSpec => spec !== null);
  const shapes = groupShapes(messages, covered).filter((shape) => shape.count >= MIN_SHAPE_EMBEDS && canPropose(shape));
  for (const shape of shapes) {
    const roles = await lookup(env, channel.session, shape.labels);
    if ('status' in roles) return roles;
    const spec = buildProposal(shape, roles);
    if (!spec || !readsShape(spec, shape)) continue;
    const row = await createTemplate(env.DB, channel.session, spec, 'ai');
    if (!row) return { status: 409, reason: 'too_many_templates' };
    return { row, seen: seenCount(spec, messages) };
  }
  return { status: 404, reason: 'nothing_repeats' };
}
