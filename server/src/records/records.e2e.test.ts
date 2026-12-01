// Records through the Worker: the stamp written at arrival, dedupe of a repeated delivery, the daily
// series cap, the activation backfill (equal to arrival), spec changes, disabling and last_record_at.
import { env } from 'cloudflare:test';
import { beforeAll, expect, it } from 'vitest';
import {
  call, charts, createChannel, createTemplate, deploy, deploySpec, messageIds, post, seedTemplateFixtures, setStatus,
  stampOf, type ChartJson, type TestChannel,
} from './test-channel';

beforeAll(seedTemplateFixtures);

// The single-embed title is hoisted into the message title, where "|" becomes two spaces: the
// separators are written against that displayed text.
const invoiceSpec = {
  version: 1, name: 'Invoices', match: { titlePrefix: 'Invoice paid', fields: ['customer'] },
  title: { separators: [' — ', '  '], names: ['_', 'invoice', 'amount'] }, identity: ['invoice'],
  value: { field: 'amount', unit: '$', decimals: 2 }, columns: ['invoice', 'amount', 'customer'],
};
const invoice = (id: string, amount: string) =>
  ({ embeds: [{ title: `Invoice paid — ${id} | ${amount}`, fields: [{ name: 'customer', value: 'Acme Test' }] }] });

async function activeTemplate(channel: TestChannel, spec: object): Promise<string> {
  const { id } = await createTemplate(channel, spec);
  expect((await setStatus(channel, id, 'active')).status).toBe(200);
  return id;
}

it('stamps a matching message as a record and counts a repeated delivery once', async () => {
  const channel = await createChannel('deploy-bot stamp');
  const id = await activeTemplate(channel, deploySpec);
  const message = { embeds: [deploy('api', '101', '42.5 s'), deploy('web', '7', '1,234 s'),
    { title: 'Disk almost full', color: 0xed4245 }] };
  await post(channel, message);
  await post(channel, message);
  await post(channel, { embeds: [{ title: 'Disk almost full', color: 0xed4245 }] });
  await post(channel, { embeds: [deploy('api', '102', '1 s')], flags: 4096 });
  const [first, repeated, alert, quiet] = await messageIds(channel);
  const records = [
    { template: id, embed: 0, units: 425, columns: { service: 'api', build: '101', duration: '42.5 s' } },
    { template: id, embed: 1, units: 12340, columns: { service: 'web', build: '7', duration: '1,234 s' } },
  ];
  // The red embed beside the records still alerts; the repeat is neither counted nor stamped again.
  expect(await stampOf(first)).toEqual({ kind: 'alert', severity: 'critical', suppressed: false, records });
  expect(await stampOf(repeated)).toEqual({ kind: 'alert', severity: 'critical', suppressed: false, records: [] });
  expect(await stampOf(alert)).toEqual({ kind: 'alert', severity: 'critical', suppressed: false });
  expect((await stampOf(quiet))?.suppressed).toBe(true);
  const [chart] = await charts(channel);
  expect(chart).toMatchObject({ template_id: id, name: 'Deploys', unit: 's', decimals: 1, has_value: true, columns: ['service', 'build', 'duration'] });
  expect(chart.buckets).toHaveLength(24);
  expect(chart.series).toEqual([
    { series: 'web', events: 1, valued: 1, value_units: 12340 },
    { series: 'api', events: 2, valued: 2, value_units: 435 },
  ]);
  expect(chart.last_record_at).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:00:00Z$/);
});

it('keeps at most 24 series names a day and counts the rest under Other', async () => {
  const channel = await createChannel('deploy-bot series');
  await activeTemplate(channel, { version: 1, name: 'Builds', match: { titlePrefix: 'Build' }, series: 'region',
    columns: ['region'] });
  const embed = (index: number) => ({ title: 'Build done', fields: [{ name: 'region', value: `region-${index}` }] });
  for (let start = 0; start < 30; start += 10) {
    await post(channel, { embeds: Array.from({ length: 10 }, (_, offset) => embed((start + offset) % 27)) });
  }
  const [chart] = await charts(channel);
  expect(chart.has_value).toBe(false);
  expect(chart.series).toHaveLength(25);
  expect(chart.series.find((row) => row.series === 'Other')).toMatchObject({ events: 3 });
  // A name admitted earlier in the day keeps its own row after the cap is reached.
  expect(chart.series.find((row) => row.series === 'region-0')).toMatchObject({ events: 2 });
  expect(chart.series.reduce((sum, row) => sum + row.events, 0)).toBe(30);
});

const feed = [
  { embeds: [deploy('api', '1', '10.0 s'), deploy('web', '1', '2.5 s')] },
  invoice('INV-1', '$49.00'), invoice('INV-1', '$49.00'), invoice('INV-2', '-$5.50'),
  { embeds: [deploy('api', '1', '10.0 s')] },
  { embeds: [{ title: 'Disk almost full', color: 0xed4245 }] },
  { content: 'nightly report done' },
];

/** Charts and stamps with template ids replaced by names, so two channels compare. */
async function snapshot(channel: TestChannel, names: Record<string, string>) {
  const read = (chart: ChartJson) => ({ ...chart, template_id: names[chart.template_id] });
  const stamps = await Promise.all((await messageIds(channel)).map(stampOf));
  return { charts: (await charts(channel)).map(read), stamps: JSON.parse(JSON.stringify(stamps,
    (key, value: unknown) => (key === 'template' && typeof value === 'string' ? names[value] : value))) as unknown };
}

it('backfills the last 24 hours on activation exactly as arrival records them', async () => {
  const live = await createChannel('billing-bot live');
  const liveIds = { [await activeTemplate(live, deploySpec)]: 'deploys', [await activeTemplate(live, invoiceSpec)]: 'invoices' };
  for (const message of feed) await post(live, message);

  const later = await createChannel('billing-bot later');
  await post(later, invoice('INV-0', '$1.00'));
  await env.DB.prepare(`UPDATE messages SET created_at = datetime('now', '-2 days') WHERE session_id = ?`)
    .bind(later.session_id).run();
  for (const message of feed) await post(later, message);
  const deploys = await createTemplate(later, deploySpec);
  const invoices = await createTemplate(later, invoiceSpec);
  expect(deploys.seen).toBe(3);
  expect(await charts(later)).toEqual([]);
  for (const id of [deploys.id, invoices.id]) expect((await setStatus(later, id, 'active')).status).toBe(200);
  const laterIds = { [deploys.id]: 'deploys', [invoices.id]: 'invoices' };

  const [expected, actual] = [await snapshot(live, liveIds), await snapshot(later, laterIds)];
  // The message older than the window is never reprocessed, so it keeps its arrival stamp.
  expect(actual.stamps).toEqual([{ kind: 'status', severity: null, suppressed: false }, ...expected.stamps as unknown[]]);
  expect(actual.charts).toEqual(expected.charts);
  expect(expected.charts[1].series).toEqual([{ series: '', events: 2, valued: 2, value_units: 4350 }]);
});

it('rebuilds a template whose spec changed and restamps when one is disabled', async () => {
  const channel = await createChannel('deploy-bot rebuild');
  const id = await activeTemplate(channel, deploySpec);
  await post(channel, { embeds: [deploy('api', '5', '3.0 s')] });
  const changed = { ...deploySpec, value: null, columns: ['service'] };
  const res = await call(`/api/sessions/${channel.session_id}/templates/${id}`, { method: 'PUT', body: { spec: changed }, as: 'admin' });
  expect(res.status).toBe(200);
  const [chart] = await charts(channel);
  expect(chart).toMatchObject({ has_value: false, series: [{ series: 'api', events: 1, valued: 0, value_units: 0 }] });
  const [message] = await messageIds(channel);
  expect(await stampOf(message)).toMatchObject({ kind: 'record',
    records: [{ template: id, embed: 0, units: null, columns: { service: 'api' } }] });
  expect((await setStatus(channel, id, 'disabled')).status).toBe(200);
  expect(await stampOf(message)).toEqual({ kind: 'status', severity: null, suppressed: false });
  expect(await charts(channel)).toEqual([]);
});

it('reports the hour of the last record, never one in the future', async () => {
  const channel = await createChannel('deploy-bot last');
  await activeTemplate(channel, deploySpec);
  expect((await charts(channel))[0].last_record_at).toBeNull();
  await post(channel, { embeds: [deploy('api', '1', '1 s')] });
  const first = (await charts(channel))[0].last_record_at;
  expect(first).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:00:00Z$/);
  await post(channel, { embeds: [deploy('api', '2', '1 s', { timestamp: '2030-01-01T00:00:00Z' })] });
  expect((await charts(channel))[0].last_record_at).toBe(first);
});
