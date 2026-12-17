<!-- Agent guide to the reference panel fixtures and their authoring patterns. -->
<!-- Dependencies: panel-runtime catalog, protocol state ownership, and macOS demo captures. -->

# Live panel authoring examples

Run `hiboss panel example` to list the built-in publication examples, or `hiboss panel example NAME` to print their JSON from any project.

The catalog is the space an agent composes in. These examples are a handful of points
inside that space, not a menu or a boundary. Compose freely across the catalog: an agent
is expected to invent arrangements nobody has written down, and a panel that resembles
none of these examples is a success rather than a mistake.

## What these examples happen to demonstrate

| Example | What it happens to demonstrate | Pattern to preserve |
| --- | --- | --- |
| Long transfer or build with a known total | `download-progress.json` | A named stage, a fraction backed by completed/total work, and a throughput trend |
| Named end-to-end test suite | `e2e-test-run.json` | A display-only `Table` for each test plus passed, failed, running, and total counts |
| Bounded configuration sweep | `benchmark-sweep.json` | A native metric group for the winner and summary values plus a `BarChart` for comparisons |
| Continuous monitoring with no end | `service-monitor.json` | Stage, duration, observed values, and freshness; never invent completion |
| An ordered session checklist | `todo.json` | Per-item status in a bound table, and a completed fraction over the item count |

The download, service monitor and benchmark templates bind their plots to `/task/rateSeries`,
`/task/latencySeries` and `/task/comparisonSeries` respectively. Send the new array in each chart
update. Session cards and Home Screen widgets read the same points, including any explicit gaps.

`mixed-panel.json` happens to demonstrate an interactive decision form, while
`metric-panel.json` happens to be a smallest display-only smoke test for one scalar.
`fixtures/questionnaires/research-intake.json` combines free text, a longer text area, multiple
selection, a bounded slider, and submission. None of these arrangements is a template.

In a form, the question is the input's `label`. An option's `label` is the short choice and
its trade-off is the option's `description`; both clients render each option as a full-width
row with the description beneath it. On iOS, a root `Stack` or `Grid` with three or more
input children becomes one step per child, then a review page; a `Section` that groups several
inputs stays on one step (see [questionnaires](questionnaires.md#native-clients)).

## Session checklist

`todo.json` is one reference point for a session checklist, not a required layout. Keep an
ordered JSON array in `items.json`. Each item has a title of at most 160 characters, a status
(`Pending`, `In progress`, `Blocked`, or `Done`), and an optional note of at most 400 characters;
a list holds at most 200 items.

```json
[
  {"title": "Reproduce the issue", "status": "Done"},
  {"title": "Verify the fix", "status": "Blocked", "note": "Waiting for a test device"}
]
```

From the registered execution session, create a panel for this checklist. Choose a task key and title
for the work. The card shows the completed fraction as a progress bar, initially half, and the Today
tile uses the same fraction. The example declares the [checklist completion rule](protocol.md#checklist-completion).

```sh
hiboss panel todo-state items.json > task.json
hiboss panel example todo | jq --slurpfile task task.json \
  '.taskKey = "verify-fix" | .title = "Verify the fix" | .initialState.task = $task[0]' > panel.json
hiboss panel validate panel.json
panel_id=$(hiboss panel publish panel.json | jq -er .panelId)
```

After editing the items, update the same card. Each snapshot replaces the entire list in the supplied
order, including additions and removals. An empty list has no denominator, so its fraction is `null`
and no percentage is shown. `todo-state` refuses a list too large for one checkpoint (49,152 UTF-16 code units in compact JSON).

```sh
hiboss panel todo-state items.json > task.json && hiboss panel update "$panel_id" --keep-deadline --file task.json
```

When the work finishes, save the last checklist as the panel's final state.

```sh
hiboss panel todo-state items.json > task.json && hiboss panel complete "$panel_id" --final-task @task.json
```

## The real boundaries

Guessing at the limits wastes authoring time, so the contracts are explicit:

- The component set is the 18 catalog 1 entries and two catalog 2 inputs in `COMPONENT_TYPES` and their prop schemas in
  `panel-runtime/src/catalog.ts`, mirrored by the protocol in `docs/live-panels/protocol.md`.
- Supported expressions are `$state`, `$bindState`, `$item`, `$index`, and `$bindItem`,
  defined in `panel-runtime/src/catalog.ts` and checked in `panel-runtime/src/spec.ts`.
- Every component renders natively in `HibossKit/Sources/HibossKit/`: controls in
  `PanelRenderer.swift`; `Table`, `LineChart`, and `BarChart` in `Panels/PanelNativeTable.swift`
  and `Panels/PanelNativeChart.swift`, drawn from the models in `Panels/PanelDisplayModels.swift`.
- Validation bounds are the catalog prop schemas plus the bounded answer-schema subset
  in `panel-runtime/src/answer-schema.ts`; tree element and depth limits are named in
  `panel-runtime/src/spec.ts`.

## Contract reminders

Every publication has a `stateSchema` for the object mounted at `/task`, and its
`initialState.task` must validate against that schema. Bind live producer values with
`$state` paths declared by the schema. Form answers are a separate `/form` draft and
are not part of the producer's task state.

The renderer split is deliberate: `Table`, `LineChart`, and `BarChart` are display-only
web leaves. They may receive rows or finite chart values, but they never contain an
input, button, action, or child control. `Stack`, `Grid`, `Section`, `Text`, `Metric`,
`Progress`, and `Status` remain native. Keep leaves at the edge of the tree.

## Two easy rules to get wrong

1. A gap is an explicit `null`, never a zero. A zero is an observed value and will draw
   a real point or bar. Use `null` when no sample exists or a series is discontinuous;
   the chart renderer preserves the break.

2. A task without a meaningful denominator does not get a percentage. Continuous work
   has no synthetic completion fraction. Show its stage, elapsed duration, current
   observations, and freshness instead, as `service-monitor.json` does. Use `Progress`
   only when the producer can explain what the numerator and denominator mean.

## Visual verification notes

The gated Panels destination was launched with `HIBOSS_PANELS_DEMO=1` and paged through
all seven fixtures. Final captures are in `screenshots/`:

- mixed decision form
- metric smoke test
- download progress
- end-to-end test run
- benchmark sweep
- service monitor
- service monitor dark-mode spot check
- research intake

The first visual pass exposed two issues: new fixtures inherited the old “Metric
fixture” fallback title, and horizontal metric cells wrapped values and units. Both
were corrected before the final captures. The final light and dark panels showed the
expected charts, table, fraction, units, and monitor freshness without a synthetic
completion percentage. For the research intake pass, I typed into both native text
controls, selected multiple evidence options, moved the bounded confidence slider, and
submitted. The captured answer contained the entered fields, an array of stable option
ids, and the changed slider value. The final screenshot shows the native checkboxes and
slider on Example 7 of 7. No keychain prompt appeared during this run; no password was
entered.

Screenshot captures under `docs/live-panels/screenshots/` are local artifacts and are not
tracked in git.
