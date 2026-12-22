# HiBoss delivery and durable questionnaires

Prefer HiBoss for boss-facing delivery during substantive tasks, without waiting
for the user to name the channel. Honor an explicit channel preference or opt-out.
Display cards require a state-backed series, progress, numeric metric, status table, steps or timeline.

| Need | Preferred command |
| --- | --- |
| Steps of a task with three or more steps or over about ten minutes (`hiboss panel example task-progress`), or other state that changes: a series, per-test status, sweep counters, a monitor | `hiboss panel`, one card per task, published when the plan is clear |
| Progress note, result, final report | `hiboss send` |
| One question, or one choice among a few labels (incl. A/B images) | `hiboss ask` — pushes, blocks until answered; labels name the action or actor, never I/you |
| An intake with two or more fields, or a free-form typed value | `hiboss request` — durable, attached to the card; blocking pushes once, optional never |
| One-shot notice or urgent blocker | `hiboss send` |
| A milestone worth showing with images or video | `hiboss progress post` — quiet timeline, no push |

A completion report needs no blocking question. If HiBoss is unavailable, report
the delivery failure here and continue work independent of the missing answer.

## Choose elements by data shape

| Data shape | Element |
| --- | --- |
| A count with a real denominator | `Progress`: bind `value` to a 0..1 fraction, or use `min`/`max` for the count range |
| A number without a denominator | `Metric`: `value` is a number or a short word (it renders large and bold) |
| A live sentence or a list of names | `Text` with `text` bound to one state string (join the names yourself); never a `Metric` |
| A value over time | `LineChart` or `BarChart`, with `values` bound to a state array; a gap is explicit `null`, never 0. Resend the whole array each update (`update` merges objects and replaces arrays); keep a bounded window such as the last 60 points |
| A stage or health word | `Status` (its props are literal; put the changing word in a `Metric` or `Text`) |
| Per-item outcomes | `Table` with `rowsBinding: {"$state": "/task/rows"}` bound to a state array of row objects keyed by column id; literal `rows` never change after publication |
| Counts that make up a whole (catalog 3) | `Distribution`: literal `segments` (2–8 `{id, label, tone}`), `values` bound to an object declaring each segment id as a number |

No `Progress` without a real denominator; never invent a completion percentage. Catalog 3 (`catalogVersion: 3`; apps 1.10.0/TestFlight 64 and later) adds `Distribution`, Metric `trend`/`note`/`tone`, LineChart `window`/`min`/`max`/`markLast`,
BarChart `categories`/`orientation`/`scale`/`threshold`, Table column `kind`/`tones`/`detail` and `spec.tile` (1–3 element ids for the wall tile): see `hiboss panel example fleet-monitor`.

Catalog 4 (`catalogVersion: 4`) adds `Steps`, `Timeline`, `Image` from Box, `Tabs` and `Compare`.
`hiboss panel example task-progress` is the default work card (`Steps` and a `Timeline` log); `agent-task` adds tabs, an image and a comparison.
Live `$state` bindings reach the boss through `Metric.value`, `Text.text`, `Progress.value`, chart `values`
and `Table.rowsBinding`; input elements bind through `$bindState` for questionnaires. Labels, `Status` props and table columns are literal. Series and tables use a wide wall tile.
For a plain checklist table that older apps can show, export `hiboss panel example todo`. Build `initialState.task` and later snapshots
with `hiboss panel todo-state items.json`. The template declares `summary.completion: "checklist"`.
Updates recalculate the fraction from the merged rows. An empty list has no percentage. Apply each snapshot with `hiboss panel update ID --keep-deadline --file task.json`.
Run `hiboss panel example` for names and descriptions. Set the exported panel's `taskKey` and replace illustrative
values with observed state. The registered session supplies `sessionId`; set `targetBossId` when needed. Bind chart and table data to state for live updates.

## Discover the installed interface

Run `hiboss panel --help` and `hiboss request --help` once. This guide describes protocol v2. The required
commands are `example`, `todo-state`, `validate`, `publish`, `update`, `stream`, `state`, `complete`,
`fail`, `cancel`, `pause`, `resume`, `doctor`, and `show`.
If the CLI lacks a required command, report the version mismatch; never invent flags or search unrelated
repositories or repeatedly scan configuration. Never display API keys or notification credentials.
Acknowledge boss replies with `hiboss reply <reply-id> "..."` or `hiboss react <reply-id> 👍`.

`unsupported_protocol` requires the matching v2 server rollout; do not fall back
to an older protocol or claim delivery.

## Choose the recipient and execution session

Use the authenticated agent's actual session. `hiboss panel doctor` prints the
server's default boss and named candidates with roles and full IDs. Omit
`targetBossId` to use that default, or set it to override/resolve ambiguity.
Never guess identities or use another agent's session.

## Publish a live download

Create `download-panel.json` with a stable task key and the actual session ID.
Here the known total is 10 GiB: 6.8 GiB downloaded gives a fraction of 0.68.

```json
{
  "protocolVersion": 2, "sessionId": "SESSION_ID",
  "taskKey": "artifact-download", "title": "Artifact download",
  "catalogId": "hiboss.panel", "catalogVersion": 1,
  "lifecycle": { "mode": "run", "expectedUpdateIntervalSeconds": 15 },
  "spec": {
    "root": "download",
    "elements": {
      "download": { "type": "Stack", "props": { "direction": "vertical" }, "children": ["stage", "progress", "metrics", "throughput"] },
      "stage": { "type": "Status", "props": { "label": "Stage", "status": "active", "message": "Downloading artifacts" }, "children": [] },
      "progress": { "type": "Progress", "props": { "label": "Artifact transfer (10 GiB total)", "value": { "$state": "/task/fraction" }, "min": 0, "max": 1 }, "children": [] },
      "metrics": { "type": "Grid", "props": { "columns": 2 }, "children": ["rate", "eta"] },
      "rate": { "type": "Metric", "props": { "label": "Rate", "value": { "$state": "/task/rate" }, "unit": "MB/s" }, "children": [] },
      "eta": { "type": "Metric", "props": { "label": "ETA", "value": { "$state": "/task/etaSeconds" }, "unit": "s" }, "children": [] },
      "throughput": { "type": "LineChart", "props": { "label": "Recent throughput", "values": { "$state": "/task/rateSeries" }, "unit": "MB/s" }, "children": [] }
    }
  },
  "stateSchema": {
    "type": "object", "required": ["task"], "additionalProperties": false,
    "properties": {
      "task": {
        "type": "object", "required": ["fraction", "rate", "etaSeconds", "rateSeries"], "additionalProperties": false,
        "properties": {
          "fraction": { "type": "number", "minimum": 0, "maximum": 1 },
          "rate": { "type": "number", "minimum": 0 },
          "etaSeconds": { "type": "number", "minimum": 0 },
          "rateSeries": { "type": "array", "items": { "type": ["number", "null"] }, "maxItems": 60 }
        }
      }
    }
  },
  "initialState": { "task": { "fraction": 0.68, "rate": 202, "etaSeconds": 17, "rateSeries": [184, null, 196, 202] } }
}
```

Send the completed report with `hiboss send`, including fixes and untested scope.
A panel does not upload artifacts: give the host/workspace path or an authorized
accessible URL, never an invented public link.

```bash
hiboss panel validate download-panel.json
hiboss panel publish download-panel.json --run-id RUN_ID
```

Keep the returned `panelId`. The key identifies this execution: reuse it with the same document on retry; use a new
run ID for a new attempt. A new attempt of the same task keeps its `taskKey`; put the commit or attempt number in the
title or summary, not in the key. The server links the new card to the latest ended card with that `taskKey`, and the superseded card leaves the boss's current view; `--supersedes PANEL_ID` names an explicit ended predecessor. Do not republish a new card for every progress update.

For a test run, start with the shorter built-in example (counts plus a `Table`):

```bash
hiboss panel example e2e-test-run > test-panel.json
# Fill taskKey/sessionId/targetBossId and actual observations before publication.
hiboss panel validate test-panel.json
hiboss panel publish test-panel.json --run-id TEST_RUN_ID
```

## Update the same card

`update` applies one partial task object and exits after the accepted sequence:

```bash
hiboss panel update PANEL_ID --renew-for 3600 '{"fraction":0.72,"rate":210,"etaSeconds":14,"rateSeries":[184,null,196,202,210]}'
hiboss panel update PANEL_ID --keep-deadline --file progress.json
```

Without JSON or `--file`, `update` reads one object from stdin. It claims a lease,
merges the observation, sends `state.update` (or `state.unchanged`), waits for the
acknowledgement, releases the lease, and prints the accepted sequence.

`stream` consumes newline-delimited partial task objects, without a `task` wrapper:

```bash
printf '%s\n' '{"fraction":0.76,"rate":215,"etaSeconds":12,"rateSeries":[184,null,196,202,210,215]}' | hiboss panel stream PANEL_ID --renew-for 3600
```

Each update or stream requires either `--renew-for SECONDS` or `--keep-deadline`.
The former sets the deadline from each accepted observation, including an unchanged reading.
The latter keeps the current deadline. Publication defaults to one hour. Set
`lifecycle.initialVisibilitySeconds` to override it. Both durations accept 1 to 86400 seconds.
On expiry the card leaves Watching. Its task, history and requests stay available.
An explicit renewal returns the same automatic card. Pins and manual archives take precedence.

A stream renews its lease every 15 seconds and releases it after the final EOF
acknowledgement. Repeated observations use `state.unchanged`; submit only checked
observations. Lease renewal does not refresh old data.

Complete or fail the card before ending the session. Ending the session marks running or paused
cards lost. After 24 hours without panel or session contact, a running card with no active lease
or open blocking request becomes lost. An owner can reclaim it or report the final outcome.

A new producer must not steal another executor's live lease. The CLI records the
epoch it claimed for this session. After a crash, a `lease_conflict` is taken over
automatically only when the live epoch equals that recorded epoch. Otherwise inspect
the state and use the exact command named by the error:

```bash
hiboss panel state PANEL_ID
hiboss panel stream PANEL_ID --renew-for 3600 --takeover-epoch EXACT_EPOCH
```

Do not fight another executor in a retry loop.

## Finish and verify

The normal finish commands read `show` and `state` themselves and fill every
metadata, definition, epoch, and state cursor field. Use the same command and its
default idempotency key when retrying:

```bash
hiboss panel complete PANEL_ID --title "10 GiB downloaded" \
  --message "Artifact transfer completed and verified." \
  --final-task '{"fraction":1,"rate":0,"etaSeconds":0,"rateSeries":[184,null,196,202,210,215]}'
hiboss panel fail PANEL_ID --title "Artifact download failed" --code transfer_failure \
  --message "See the transfer log"
hiboss panel cancel PANEL_ID --title "Cancelled by operator"
```

`pause` and `resume` take only the panel ID. `--final-task` accepts inline JSON or
`@path/to/task.json`; `--title`, `--message`, and `--code` are result fields, with
`--code` valid only for `fail`. `--idempotency-key` overrides the retry-safe key.
Use `lifecycle <file>` only when the full versioned command is intentionally needed.

For an intentional `lifecycle <file>` on a just-published card with no stream:

```json
{
  "protocolVersion": 2,
  "action": "complete",
  "expectedMetadataVersion": 1,
  "expectedDefinitionRevision": 1,
  "expectedEpoch": null,
  "expectedState": { "epoch": null, "sequence": 0 },
  "openRequests": "reject",
  "finalTask": { "fraction": 1, "rate": 0, "etaSeconds": 0, "rateSeries": [184, null, 196, 202, 210, 215] },
  "result": { "title": "10 GiB downloaded", "message": "Artifact transfer completed and verified." }
}
```

```bash
hiboss panel lifecycle PANEL_ID finish.json --idempotency-key download-RUN_ID-finish
hiboss panel show PANEL_ID --json
hiboss panel state PANEL_ID
```

Report delivery only after the server confirms a terminal lifecycle and the final
snapshot matches the evidence. A pending/saving response is not completion: retry
the exact same file and key. A revision conflict requires reading the new state;
never overwrite newer work blindly.

Before relying on the channel, run `hiboss panel doctor`. It checks authentication,
session/boss resolution, v2 `lease.release`, and subscription without claiming a lease.
A non-zero result includes corrective action. Boss defaults come from the server;
deploy its default-target support before installing the matching CLI.

Other actions are `pause`, `resume`, `fail`, and `cancel`. Failure needs a result
with a stable `code` and `title`; cancellation needs a reason in `title`.
Paused cards stop accepting observations until resumed and claimed again. Ended
cards cannot reopen. A retry is a new publication with the same `taskKey`; it supersedes the ended card.

Boss pin/archive/acknowledgement preferences are separate from task execution.
Do not cancel work because the boss archived a card. Standalone catalog previews
capture local answers; use `hiboss request` to publish a real durable questionnaire.

## Durable intake questionnaires

Attach a questionnaire to an existing panel with `hiboss request publish <panel-id>
<file> --idempotency-key <key>`. The document declares `kind: "intake"`, title, blocking,
priority, catalogId/version, formSpec, answerSchema, defaults, immutable context, and
optional expiresAt. Inputs require `$bindState` under `/form/`; stable evidence uses
`$state` under `/context`. Defaults are drafts only. A questionnaire needs at least two
fields or a free-form value; a lone choice is `hiboss ask`. `blocking: true` pushes once
on publication; `blocking: false` is silent and relies on the Needs input filter.
Put the question in the input's `label`. An option `label` is a short choice; its
trade-off goes in the option's `description`, never in parentheses inside the label.
iOS and macOS show three or more top-level input groups as steps followed by a review page. Wrap related
inputs in a `Section` to keep them on one step. Adapt this `intake.json` schema:

```json
{
  "kind": "intake",
  "title": "Confirm research scope",
  "blocking": true,
  "priority": "normal",
  "catalogId": "hiboss.panel",
  "catalogVersion": 1,
  "context": { "goal": "Prepare the requested research brief" },
  "defaults": {},
  "answerSchema": {
    "type": "object",
    "properties": {
      "topic": { "type": "string", "minLength": 1, "maxLength": 500 },
      "depth": { "type": "string", "enum": ["overview", "detailed"] }
    },
    "required": ["topic", "depth"],
    "additionalProperties": false
  },
  "formSpec": {
    "root": "form",
    "elements": {
      "form": { "type": "Stack", "props": { "direction": "vertical" }, "children": ["goal", "topic", "depth"] },
      "goal": { "type": "Text", "props": { "text": { "$state": "/context/goal" } }, "children": [] },
      "topic": { "type": "TextInput", "props": { "label": "Research topic", "value": { "$bindState": "/form/topic" } }, "children": [] },
      "depth": { "type": "Select", "props": { "label": "Depth", "value": { "$bindState": "/form/depth" }, "options": [{ "id": "overview", "label": "Overview", "description": "One page, ready today" }, { "id": "detailed", "label": "Detailed", "description": "Full report, about two days" }] }, "children": [] }
    }
  }
}
```

```bash
hiboss request publish PANEL_ID intake.json --idempotency-key RUN_ID-intake-1
hiboss request wait REQUEST_ID --timeout 1800
hiboss request ack REQUEST_ID SUBMISSION_ID
```

Keep `requestId` from publication and `submissionId` from the accepted response. Use
a tracked tool call while waiting; continue independent work where possible.
Native panel details provide the Submit action for this form. Publication does not
create a discovery push yet; when immediate attention is needed, send one HiBoss
notice identifying the panel and questionnaire. Do not duplicate the form as an ask.

Inspect state with `hiboss request list <panel-id>` or `hiboss request show <request-id>`.
`hiboss request wait <request-id> --timeout 1800` returns the accepted submission or an
explicit open/expired/withdrawn state; a timeout never supplies an answer. Deduplicate by
submissionId; `hiboss request ack` only after receiving it. Receipt is not execution.

Replace an open questionnaire with `hiboss request replace <request-id> <file>
--expected-revision <revision>`. Old drafts cannot submit against the new version.
Withdraw with `hiboss request withdraw <request-id> --expected-revision <revision>
--reason "..."`. Ending a panel rejects open questionnaires unless the terminal
command explicitly provides `--withdraw-requests "reason"`. Accepted answers remain
immutable. This intake release has no execution authorization kinds or callback delivery.
