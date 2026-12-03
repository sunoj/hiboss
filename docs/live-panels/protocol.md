# Live panel protocol v2

A panel has a versioned definition, a producer checkpoint, and a lifecycle. The same
definition can drive a session card, a Watching tile, and a full detail view. Start with
`hiboss panel example NAME` for a publishable shape. The historical design is in the
[original protocol proposal](protocol-proposal.md).

## Publication and versions

Publish with `protocolVersion: 2`, `catalogId: "hiboss.panel"`, a supported catalog
version, task and session identity, title, spec, state schema, and initial state.
The optional summary requires a stage and can declare headline, secondary value,
series and completion. Summary paths and component bindings refer to the producer schema.
Catalog 1 defines the original 18 components. Catalog 2 adds ranked choice and item review.
[Catalog definitions](../../panel-runtime/src/catalog.ts) · [Authoring examples](authoring-examples.md)

### Visualization on display cards

Each new or replacement display definition must include a visualization backed by declared task state.
Use a reachable line or bar series, a numeric metric, a progress value with a valid range, or a table
with an updating status column. A numeric array at `summary.series` also supplies a chart.
A numeric metric uses a zero-based scale in its own units. A questionnaire uses its own form contract.

Native compact cards retain the chart in the session strip and the wider column. When a historical
card has no business readings, its observation timeline labels the recorded publication and latest
observation times. A card with only a publication time shows that single event.

`GET /api/panels?active=true` returns visible running and paused panels, with the same creation-time
ordering and cursor as the full list. Repeat the filter on each page. Omit it to include ended panels.

## State and updates

| Operation | Payload and result |
| --- | --- |
| Publish | Validate the entire `initialState` object with its single `task` property. Reusing a publication key with the same body returns the original panel. |
| Observe | Claim a lease for the current definition revision. Apply a bounded patch under `/task` against its epoch and sequence. The server validates the complete candidate before acknowledging it. |
| Merge through the CLI | `panel update` and `panel stream` take partial task objects. Nested objects merge and supplied arrays replace their previous contents. |
| Reconnect | Subscribe to the current checkpoint. A producer claim returns the retained task and a baseline for the new epoch. |
| Replace a definition | Supply the expected metadata, definition, epoch and state versions. The replacement installs its validated initial state and fences the previous producer. |
| Settle | Complete, fail or cancel using the expected versions. A supplied `finalTask` is a complete task object. Omitting it freezes the last accepted observation. |

The server controls observation time, freshness and lease expiry. The producer chooses
whether each update keeps the Watching deadline or renews it. The boss controls placement.
A blocking questionnaire has its own revisions, answers and acknowledgement. See the
[wire endpoints and receipts](implementation.md), [lifecycle](lifecycle.md) and
[questionnaire contract](questionnaires.md).

## Display semantics

| Data | Display rule |
| --- | --- |
| Checklist | Ordered rows are the source of truth. Each item contributes one unit to the denominator. |
| Known range | Normalize a finite observation to `(value - min) / (max - min)` and clamp to 0–1. The default range is 0–1. Missing values and invalid ranges have no percentage. |
| Test suite | Render the published counters and the per-test status table. The producer can publish more counted tests than detailed rows. |
| Series or sweep | Plot the ordered readings and preserve explicit null gaps. A separate declared total can describe bounded work. |
| Monitor | Render the stage, measurements and observation freshness. |
| Questionnaire | Controls bind to the local draft. The submitted answer and its receipt are separate from producer state. |

### Checklist completion

Set `summary.completion` to `"checklist"` to declare the rule. The built-in todo example
uses it. Each row at `/task/items` has a status of `Pending`, `In progress`, `Blocked`
or `Done`. Store the number of `Done` rows divided by the row count at `/task/fraction`.
Use JSON null for an empty array. Round only for display. Changing lifecycle state leaves
the measured completion intact, including for interrupted or partially completed work.

Use `panel todo-state` to build publication and final snapshots. For declared checklists,
CLI updates and stream observations recalculate the fraction after merging the supplied rows.
Direct producers send rows and the corresponding fraction in one atomic observation.
A contradictory baseline fails publication validation. A contradictory relay observation
or terminal task fails with `invalid_checklist` and leaves the accepted checkpoint intact.

Native clients also derive the displayed count or fraction from rows for the two previously
shipped todo layouts. This applies to the initial state, live observations and frozen results.
