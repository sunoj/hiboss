// Channel templates and records for the boss apps, under /api/sessions/:id (see the API contract in
// docs/reference/api.md): list, create, update, delete, shapes, propose and the records chart.
// Exports channelTemplatesRouter; depends on dual auth (boss only) and the records engine.
import { Hono } from 'hono';
import type { Env } from '../types';
import { getBossId } from '../middleware/auth';
import { logAudit } from '../audit';
import { recordCharts } from '../records/chart';
import { recentMessages, type ChannelRef } from '../records/history';
import { storedSpec } from '../records/ingest';
import { rebuildWindow } from '../records/rebuild';
import { groupShapes, seenCount } from '../records/shapes';
import { parseSpec, type TemplateSpec } from '../records/spec';
import {
  createTemplate, deleteTemplate, getTemplate, listTemplates, TEMPLATE_STATUSES, updateTemplate,
  type TemplateRow, type TemplateStatus,
} from '../records/store';
import { bossOnly, canWriteTemplates, channelOf, type ChannelContext } from './channel-access';
import { proposeForChannel } from './channel-template-propose';

export const SEEN_WINDOW = 200;
const BODY_MAX = 8192;

const routes = new Hono<{ Bindings: Env }>({});
for (const path of ['/:id/templates', '/:id/templates/*', '/:id/records']) routes.use(path, bossOnly);

export function templateJson(row: TemplateRow, seen: number) {
  const spec = storedSpec(row.spec);
  return { id: row.id, name: row.name, status: row.status, source: row.source, spec,
    created_at: row.created_at, updated_at: row.updated_at, seen };
}

async function readBody(c: ChannelContext): Promise<Record<string, unknown> | null> {
  const text = await c.req.text().catch(() => '');
  if (!text || text.length > BODY_MAX) return null;
  try {
    const value: unknown = JSON.parse(text);
    return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : null;
  } catch {
    return null;
  }
}

/** Resolves the channel, then the write gate: 404 before 403, so a hidden channel stays hidden. */
async function writable(c: ChannelContext): Promise<ChannelRef | Response> {
  const channel = await channelOf(c);
  if (!channel) return c.text('not found', 404);
  return canWriteTemplates(c) ? channel : c.text('admin or manager role required', 403);
}

function audit(c: ChannelContext, action: string, id: string, detail: string): void {
  c.executionCtx.waitUntil(logAudit(c.env, 'boss', getBossId(c), `channel.template.${action}`,
    'channel_template', id, detail));
}

routes.get('/:id/templates', async (c) => {
  const channel = await channelOf(c);
  if (!channel) return c.text('not found', 404);
  const [rows, messages] = await Promise.all([listTemplates(c.env.DB, channel.session),
    recentMessages(c.env.DB, channel, SEEN_WINDOW)]);
  return c.json({ templates: rows.map((row) => templateJson(row, seenCount(storedSpec(row.spec), messages))) });
});

routes.post('/:id/templates', async (c) => {
  const channel = await writable(c);
  if (channel instanceof Response) return channel;
  const parsed = parseSpec((await readBody(c))?.spec);
  if ('error' in parsed) return c.text(parsed.error, 400);
  const row = await createTemplate(c.env.DB, channel.session, parsed.spec, 'boss');
  if (!row) return c.text('this channel holds the most templates it can', 409);
  audit(c, 'create', row.id, 'proposed');
  const messages = await recentMessages(c.env.DB, channel, SEEN_WINDOW);
  return c.json(templateJson(row, seenCount(parsed.spec, messages)), 201);
});

routes.get('/:id/templates/shapes', async (c) => {
  const channel = await channelOf(c);
  if (!channel) return c.text('not found', 404);
  const shapes = groupShapes(await recentMessages(c.env.DB, channel, SEEN_WINDOW));
  return c.json({ shapes: shapes.map(({ embeds: _embeds, ...shape }) => shape) });
});

routes.post('/:id/templates/propose', async (c) => {
  const channel = await writable(c);
  if (channel instanceof Response) return channel;
  const result = await proposeForChannel(c.env, channel);
  if ('status' in result) return c.json({ reason: result.reason }, result.status);
  audit(c, 'propose', result.row.id, 'proposed');
  return c.json(templateJson(result.row, result.seen), 201);
});

/** `ifUpdatedAt`: the updated_at of the row the boss saw; activating requires it to be current. */
interface Change { spec: TemplateSpec | null; status: TemplateStatus | null; ifUpdatedAt: string | null }

function parseChange(body: Record<string, unknown> | null): Change | string {
  if (!body || (body.spec === undefined && body.status === undefined)) return 'spec or status is required';
  const status = body.status === undefined ? null : TEMPLATE_STATUSES.find((value) => value === body.status);
  if (status === undefined) return `status must be one of ${TEMPLATE_STATUSES.join(', ')}`;
  const ifUpdatedAt = typeof body.if_updated_at === 'string' ? body.if_updated_at : null;
  if (body.spec === undefined) return { spec: null, status, ifUpdatedAt };
  const parsed = parseSpec(body.spec);
  return 'error' in parsed ? parsed.error : { spec: parsed.spec, status, ifUpdatedAt };
}

/** Why an update wrote nothing: the row is gone, changed under the boss, or the active limit is full. */
async function refusal(c: ChannelContext, row: TemplateRow): Promise<Response> {
  const now = await getTemplate(c.env.DB, row.session_id, row.id);
  if (!now) return c.text('template not found', 404);
  if (now.updated_at !== row.updated_at) return c.json({ reason: 'changed' }, 409);
  return c.text('a channel has at most 8 active templates', 409);
}

routes.put('/:id/templates/:tid', async (c) => {
  const channel = await writable(c);
  if (channel instanceof Response) return channel;
  const change = parseChange(await readBody(c));
  if (typeof change === 'string') return c.text(change, 400);
  const row = await getTemplate(c.env.DB, channel.session, c.req.param('tid'));
  const current = row && storedSpec(row.spec);
  if (!row || !current) return c.text('template not found', 404);
  // Confirming is for the version the boss saw: an edit in between (by an agent or another boss) wins.
  const confirming = change.status === 'active';
  if (confirming && change.ifUpdatedAt !== row.updated_at) return c.json({ reason: 'changed' }, 409);
  const spec = change.spec ?? current;
  const status = change.status ?? row.status;
  const specChanged = JSON.stringify(spec) !== JSON.stringify(current);
  // Any spec change drops the template's records (in the update's transaction), whatever its status.
  const updated = await updateTemplate(c.env.DB, row, spec, status, confirming ? row.updated_at : null, specChanged);
  if (!updated) return refusal(c, row);
  // Activating always rebuilds, so repeating the PUT repairs a rebuild that failed part way.
  if (confirming || (status === 'active') !== (row.status === 'active') || (specChanged && status === 'active')) {
    await rebuildWindow(c.env.DB, channel, status === 'active' ? null : row.id);
  }
  audit(c, 'update', row.id, status);
  const messages = await recentMessages(c.env.DB, channel, SEEN_WINDOW);
  return c.json(templateJson(updated, seenCount(spec, messages)));
});

routes.delete('/:id/templates/:tid', async (c) => {
  const channel = await writable(c);
  if (channel instanceof Response) return channel;
  const row = await getTemplate(c.env.DB, channel.session, c.req.param('tid'));
  if (!row) return c.text('template not found', 404);
  await deleteTemplate(c.env.DB, channel.session, row.id);
  if (row.status === 'active') await rebuildWindow(c.env.DB, channel);
  audit(c, 'delete', row.id, row.status);
  return c.body(null, 204);
});

routes.get('/:id/records', async (c) => {
  const channel = await channelOf(c);
  if (!channel) return c.text('not found', 404);
  return c.json({ charts: await recordCharts(c.env.DB, channel.session, Date.now()) });
});

export const channelTemplatesRouter = routes;
