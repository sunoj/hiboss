<!-- Hourly fill volume, realized net and provider totals for a webhook session.
     Uses the transcript refresh marker to update the same window as new cards arrive. -->
<script lang="ts">
	import { t } from '$lib/i18n';
  import type { BossApiClient } from '$lib/api/client';
  let { client, session, revision }: { client: BossApiClient; session: string; revision: string } = $props();
  interface Totals { fills: number; priced: number; net_units: number }
  interface Chart { buckets: (Totals & { hour: string })[]; providers: (Totals & { provider: string })[] }
  let chart = $state<Chart | null>(null);
  let error = $state(false);
  let attempts = $state(0);
  const usd = (units: number) => (units / 10000).toLocaleString(undefined,
    { style: 'currency', currency: 'USD', minimumFractionDigits: 4, maximumFractionDigits: 4 });
  const count = $derived(chart?.buckets.reduce((sum, row) => sum + row.fills, 0) ?? 0);
  const priced = $derived(chart?.buckets.reduce((sum, row) => sum + row.priced, 0) ?? 0);
  const net = $derived(chart?.buckets.reduce((sum, row) => sum + row.net_units, 0) ?? 0);
  const peak = $derived(Math.max(1, ...chart?.buckets.map(row => row.fills) ?? []));
  const cumulative = $derived.by(() => {
    let running = 0;
    return chart?.buckets.map(row => (running += row.net_units)) ?? [];
  });
  const low = $derived(Math.min(0, ...cumulative));
  const high = $derived(Math.max(0, ...cumulative));
  const points = $derived(cumulative.map((v, i) => [i * 10 + 1, 50 - 48 * (v - low) / (high - low || 1)].join(',')).join(' '));

  $effect(() => {
    void revision;
    void attempts;
    const controller = new AbortController();
    const url = client.baseUrl + '/api/sessions/' + encodeURIComponent(session) + '/fill-chart';
    fetch(url, { headers: { Authorization: 'Bearer ' + client.token }, signal: controller.signal })
      .then(async r => { if (!r.ok) throw new Error(); return await r.json() as Chart; })
      .then(value => { if (!controller.signal.aborted) { chart = value; error = false; } })
      .catch(() => { if (!controller.signal.aborted) error = true; });
    return () => controller.abort();
  });
</script>

{#if error}
  <p role="status">{t('fills.unavailable')} <button onclick={() => attempts++}>{t('common.retry')}</button></p>
{/if}
{#if chart && count}
  <section aria-label={t('fills.title')}>
    <header><h2>{t('fills.title')}</h2><span>{t('fills.window')}</span></header>
    <div class="charts">
      <figure>
        <figcaption>{t('fills.net')} <strong>{priced ? usd(net) : '—'}</strong></figcaption>
        {#if priced}
          <svg viewBox="0 0 232 52" role="img" aria-label={t('fills.netChart')}>
            <polyline {points} fill="none" stroke="currentColor" stroke-width="2" />
          </svg>
        {/if}
        {#if priced < count}<small>{t('fills.unpriced', { count: count - priced })}</small>{/if}
      </figure>
      <figure>
        <figcaption>{t('fills.hourly')} <strong>{count}</strong></figcaption>
        <div class="bars">{#each chart.buckets as row (row.hour)}
          <span title={row.hour + ':00 UTC · ' + row.fills} style:height={(row.fills / peak) * 100 + '%'}></span>
        {/each}</div>
      </figure>
    </div>
    <table><thead><tr><th>{t('fills.provider')}</th><th>{t('fills.count')}</th><th>{t('fills.net')}</th></tr></thead>
      <tbody>{#each chart.providers as row (row.provider)}
        <tr><td>{row.provider}</td><td>{row.fills}</td><td>{row.priced ? usd(row.net_units) : '—'}</td></tr>
      {/each}</tbody>
    </table>
  </section>
{:else if chart}
  <p>{t('fills.none')}</p>
{/if}

<style>
  section { border-block: 1px solid var(--hairline); padding-block: 1rem; }
  header, figcaption { display: flex; align-items: baseline; justify-content: space-between; gap: .5rem; flex-wrap: wrap; }
  h2, figure { margin: 0; }
  header span, small { color: var(--text-3); }
  .charts { display: grid; grid-template-columns: repeat(auto-fit,minmax(12rem,1fr)); gap: 1rem; margin: 1rem 0; }
  figure { padding: .75rem; border: 1px solid var(--hairline); border-radius: var(--r-m); }
  svg, .bars { width: 100%; height: 3.25rem; color: var(--live); margin-top: .75rem; }
  .bars { display: flex; align-items: end; gap: 2px; }
  .bars span { background: currentColor; flex: 1; }
  table { border-collapse: collapse; width: 100%; font-variant-numeric: tabular-nums; }
  th, td { text-align: end; padding: .35rem; }
  th:first-child, td:first-child { text-align: start; }
</style>
