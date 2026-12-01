// Template routes through the Worker: list, create, update, delete, shapes, propose and records, the
// role and visibility checks, the active limit, the admin-agent PUT and the removal of /fill-chart.
import { env } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import {
  call, createChannel, createTemplate, deploy, deploySpec, post, seedTemplateFixtures, setStatus, type TestChannel,
} from '../records/test-channel';

let channel: TestChannel;
const path = (suffix = '') => `/api/sessions/${channel.session_id}/templates${suffix}`;

beforeAll(async () => {
  await seedTemplateFixtures();
  channel = await createChannel('deploy-bot routes');
});

it('creates a proposed template with lowercased labels and lists it with its matches', async () => {
  await post(channel, { embeds: [deploy('api', '1', '1 s')] });
  const created = await createTemplate(channel);
  expect(created).toMatchObject({ status: 'proposed', source: 'boss', seen: 1 });
  expect(created.spec.match.fields).toEqual(['service', 'build']);
  const listed = await (await call(path(), { as: 'viewer' })).json<{ templates: { id: string; seen: number }[] }>();
  expect(listed.templates.find((row) => row.id === created.id)).toMatchObject({ seen: 1 });
  // A proposed template reads nothing.
  expect(await (await call(`/api/sessions/${channel.session_id}/records`, { as: 'viewer' })).json()).toEqual({ charts: [] });
});

it('refuses invalid specs, statuses and bodies', async () => {
  const bad = [{ spec: { ...deploySpec, version: 2 } }, { spec: { ...deploySpec, name: 'x'.repeat(41) } },
    { spec: { ...deploySpec, columns: Array.from({ length: 9 }, (_, i) => `c${i}`) } }, { spec: 'nope' },
    { spec: { ...deploySpec, name: 'y'.repeat(9000) } }];
  for (const body of bad) expect((await call(path(), { body, as: 'manager' })).status).toBe(400);
  const { id } = await createTemplate(channel);
  expect((await call(path(`/${id}`), { method: 'PUT', body: { status: 'live' }, as: 'manager' })).status).toBe(400);
  expect((await call(path(`/${id}`), { method: 'PUT', body: {}, as: 'manager' })).status).toBe(400);
  expect((await call(path('/missing'), { method: 'PUT', body: { status: 'active' }, as: 'manager' })).status).toBe(404);
});

it('lets admins and managers write, viewers read, and hides the channel from everyone else', async () => {
  const { id } = await createTemplate(channel, deploySpec, 'admin');
  expect((await call(path(), { body: { spec: deploySpec }, as: 'viewer' })).status).toBe(403);
  expect((await setStatus(channel, id, 'active', 'viewer')).status).toBe(403);
  expect((await call(path(`/${id}`), { method: 'DELETE', as: 'viewer' })).status).toBe(403);
  expect((await call(path('/propose'), { method: 'POST', as: 'viewer' })).status).toBe(403);
  expect((await call(path(), { as: 'viewer' })).status).toBe(200);
  expect((await call(path('/shapes'), { as: 'viewer' })).status).toBe(200);
  for (const suffix of ['', '/shapes']) expect((await call(path(suffix), { as: 'outsider' })).status).toBe(404);
  expect((await call(`/api/sessions/${channel.session_id}/records`, { as: 'outsider' })).status).toBe(404);
  expect((await setStatus(channel, id, 'active', 'outsider')).status).toBe(404);
  // An agent key is not a boss, not even the admin agent's.
  expect((await call(path())).status).toBe(403);
  expect((await call(`/api/sessions/${channel.session_id}/records`)).status).toBe(403);
});

it('answers 404 for an agent conversation', async () => {
  await env.DB.prepare(`INSERT OR IGNORE INTO sessions (id, agent_id, label) VALUES ('tpl-agent-session', 'test-agent-id', 'x')`).run();
  expect((await call('/api/sessions/tpl-agent-session/templates', { as: 'admin' })).status).toBe(404);
  expect((await call('/api/sessions/tpl-agent-session/records', { as: 'admin' })).status).toBe(404);
});

it('keeps at most 8 active templates per channel and deletes a template with its records', async () => {
  const own = await createChannel('deploy-bot limits');
  const ids: string[] = [];
  for (let index = 0; index < 9; index += 1) {
    ids.push((await createTemplate(own, { ...deploySpec, name: `Deploys ${index}`,
      match: { titlePrefix: `Deploy ${index}`, fields: [] } })).id);
  }
  for (const id of ids.slice(0, 8)) expect((await setStatus(own, id, 'active')).status).toBe(200);
  expect((await setStatus(own, ids[8], 'active')).status).toBe(409);
  await post(own, { embeds: [{ ...deploy('api', '1', '1 s'), title: 'Deploy 0 finished' }] });
  const counted = await env.DB.prepare('SELECT COUNT(*) AS n FROM channel_records WHERE template_id = ?').bind(ids[0]);
  expect(await counted.first('n')).toBe(1);
  expect((await call(`/api/sessions/${own.session_id}/templates/${ids[0]}`, { method: 'DELETE', as: 'admin' })).status).toBe(204);
  expect(await counted.first('n')).toBe(0);
  expect(await env.DB.prepare('SELECT COUNT(*) AS n FROM channel_record_hours WHERE template_id = ?').bind(ids[0])
    .first('n')).toBe(0);
  expect((await setStatus(own, ids[8], 'active')).status).toBe(200);
});

it('groups recent embeds into shapes by sorted labels, largest first', async () => {
  const own = await createChannel('billing-bot shapes');
  for (const id of ['1', '2', '3']) {
    await post(own, { embeds: [{ title: `Invoice paid INV-${id}`, fields: [{ name: 'Customer', value: 'Acme Test' },
      { name: 'Amount', value: '$4.00' }] }] });
  }
  await post(own, { embeds: [{ title: 'Card declined', fields: [{ name: 'customer', value: 'Acme Test' }] }] });
  const { shapes } = await (await call(`/api/sessions/${own.session_id}/templates/shapes`, { as: 'viewer' }))
    .json<{ shapes: { titlePrefix: string; labels: string[]; count: number; example: unknown }[] }>();
  expect(shapes.map(({ titlePrefix, labels, count }) => ({ titlePrefix, labels, count }))).toEqual([
    { titlePrefix: 'Invoice paid', labels: ['amount', 'customer'], count: 3 },
    { titlePrefix: 'Card declined', labels: ['customer'], count: 1 },
  ]);
  expect(shapes[0].example).toEqual({ title: expect.stringMatching(/^Invoice paid INV-[123]$/),
    fields: [{ name: 'Customer', value: 'Acme Test' }, { name: 'Amount', value: '$4.00' }] });
  // Without TYPESAFE_API_KEY a repeating shape cannot be proposed; a channel with no repeat says so.
  expect(await (await call(`/api/sessions/${own.session_id}/templates/propose`, { method: 'POST', as: 'manager' })).json())
    .toEqual({ reason: 'unavailable' });
  const quiet = await createChannel('billing-bot quiet');
  const res = await call(`/api/sessions/${quiet.session_id}/templates/propose`, { method: 'POST', as: 'manager' });
  expect(res.status).toBe(404);
  expect(await res.json()).toEqual({ reason: 'nothing_repeats' });
});

it('lets an admin agent propose a spec, never activate one, and replaces its own proposal', async () => {
  const own = await createChannel('deploy-bot agent');
  const put = (spec: unknown, headers?: 'other') => call(`/api/integrations/${own.agent_id}/templates`,
    { method: 'PUT', body: { spec } , ...(headers ? { as: 'viewer' as const } : {}) });
  const first = await (await put({ ...deploySpec, status: 'active' })).json<{ id: string; status: string; source: string }>();
  expect(first).toMatchObject({ status: 'proposed', source: 'agent' });
  const second = await (await put({ ...deploySpec, columns: ['service'] })).json<{ id: string; status: string }>();
  expect(second).toMatchObject({ id: first.id, status: 'proposed' });
  expect((await put({ ...deploySpec, version: 3 })).status).toBe(400);
  expect((await call('/api/integrations/missing-agent/templates', { method: 'PUT', body: { spec: deploySpec } })).status)
    .toBe(404);
  // A boss token is not an agent; a plain agent is not an admin.
  expect((await put(deploySpec, 'other')).status).toBe(401);
  await env.DB.prepare('UPDATE api_keys SET is_admin = 0 WHERE id = ?').bind('test-agent-id').run();
  expect((await put(deploySpec)).status).toBe(403);
  await env.DB.prepare('UPDATE api_keys SET is_admin = 1 WHERE id = ?').bind('test-agent-id').run();
  const stored = await env.DB.prepare('SELECT status FROM channel_templates WHERE session_id = ?').bind(own.session_id)
    .all<{ status: string }>();
  expect(stored.results).toEqual([{ status: 'proposed' }]);
});

it('no longer serves the fill chart', async () => {
  expect((await call(`/api/sessions/${channel.session_id}/fill-chart`, { as: 'admin' })).status).toBe(404);
});
