# Catalog v3: charts, distributions and typed tables

Catalog `hiboss.panel` version 3 is version 2 plus the display features below. They let a
monitor card say what it shows, instead of the renderer guessing from a sentence and a
web-drawn table. The design is the "HiBoss live cards v3" canvas (Watching board and
Catalog v3 components board); the fixture `panel-runtime/fixtures/examples/fleet-monitor.json`
(`hiboss panel example fleet-monitor`) is the reference publication every validator and renderer
is tested against.

## Catalog identity

A publication that uses any feature below declares `catalogVersion: 3`; versions 1 and 2
reject the new component and props as unknown, because every prop schema is strict. The
server accepts versions 1–3. A client that cannot render a declared version shows the
summary and an update-required state (protocol §2). Publishers keep emitting version 1
or 2 until apps that render version 3 are released.

## Native rendering for every version

`Table`, `LineChart` and `BarChart` render natively on macOS and iOS for all catalog
versions, and the web leaf is removed: nothing else mounted a web view. A version 1 card keeps
its content and gains the native look: names that do not wrap, numbers aligned right, a
chart that states how many samples it has instead of drawing an empty box.

## New component

| Component | Props | Rules |
| --- | --- | --- |
| `Distribution` | `label`, `segments` (2–8 `{id, label, tone}`, distinct ids), `values` (bound object keyed by segment id), `headline?` (segment ids), `of?` (label of the whole) | The bound object's schema declares every segment id as a numeric property (the state-schema subset has no schema-valued `additionalProperties`). Values are non-negative numbers; a missing id counts as 0 and an unknown id is ignored. `headline` sums those segments as the hero number "N of total". Tones: `positive`, `active`, `warning`, `danger`, `muted` |

Tones differ in lightness as well as hue, so a bar still reads without colour.

## New props on existing components

| Component | Prop | Meaning |
| --- | --- | --- |
| `Metric` | `trend?` | Bound array (≤120) of number or null; drawn as a sparkline under the value. A null is a gap |
| `Metric` | `note?` | Text or binding shown under the trend, such as the change or its source |
| `Metric` | `tone?` | Colours the trend; same tones as `Distribution` |
| `LineChart` | `window?` | Number of latest samples drawn (≤120); the caption reads "n of window samples", and a chart without samples reads "Collecting · n of window samples" |
| `LineChart` | `min?`, `max?` | Fixed vertical range; otherwise from the data |
| `LineChart` | `markLast?` | Marks and labels the last sample; on unless set to `false` |
| `BarChart` | `categories?` | Bound array of labels, one per value; a length mismatch draws the shorter and states it |
| `BarChart` | `orientation?` | `vertical` (default) or `horizontal`; horizontal suits long labels |
| `BarChart` | `scale?` | `linear` (default) or `log`; a log chart says so and draws non-positive values as gaps |
| `BarChart` | `threshold?` | `{below, tone}` or `{above, tone}`; bars past it take the tone |
| `Table` column | `kind?` | `key` (bold, never wraps), `text` (default), `number` (right-aligned, tabular), `status` (pill) |
| `Table` column | `tones?` | Only with `kind: status`: cell word → tone; other words are `muted` |
| `Table` column | `detail?` | Row field shown as a muted second line under the cell |

A row may carry fields that no column shows, so a `detail` field needs no column of its own.

## The wall tile

`spec.tile` lists 1–3 element ids, in order, that the Watching tile shows: the first is the
hero. Each must be a `Metric`, `Distribution`, `Progress`, `Status`, `LineChart` or `BarChart`
in `spec.elements`. Without `spec.tile` the tile keeps today's glance. The tile replaces the
heuristics in `PanelGlance`, `PanelDashboardContent`, `PanelCardShape`, `SessionCardDigest`,
`PanelWallLayout`, `PanelTypes`, `summary.ts`, `visualization.ts`, the web console and the
Live Activity summary, which all read it before guessing.

## Unchanged rules

- A gap in a series is `null`, never 0. A line chart or a trend bridges a gap inside the
  series with a thin dashed line between the samples either side, which claims no values; a gap
  at either end has nothing to bridge, and the caption counts every gap.
- No percentage without a real denominator: a `Distribution` is counts, and its whole is the
  sum of its values.
- Labels, column definitions, segment definitions and `spec.tile` are literal; values, rows,
  series and categories bind to state.

## Acceptance

The baseline is the rbox fleet card as the boss saw it on 2026-12-17: a 40 pt sentence as the
hero, a blank chart, box names wrapped over three lines in a web table. The change ships when
the same card, republished at version 3, renders as the canvas shows in light and dark on the
Mac and on iPhone; when the fixture is accepted at version 3 and rejected at version 2 by
`panel-runtime`, the server, the CLI and HibossKit's decoder; and when a version 1 card renders
natively with no lost content. Release order: server, then apps, then CLI and publishers.
