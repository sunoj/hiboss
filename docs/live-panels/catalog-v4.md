# Catalog v4: steps, timelines, images, tabs and comparisons

Catalog `hiboss.panel` version 4 is version 3 plus the five display components below. They let
an agent show a task as it happens, a record of what happened, a picture, an explanation in
parts and a choice between options. The design is the "HiBoss catalog v4" canvas. The fixture
`panel-runtime/fixtures/examples/agent-task.json` is the reference publication that every
validator and renderer is tested against. Its CLI name is `hiboss panel example agent-task`.
`hiboss panel example task-progress` is the smaller card for ordinary work: steps and a log.

## Catalog identity

A publication that uses any component below declares `catalogVersion: 4`. Versions 1–3 reject
the new components as unknown. The server accepts versions 1–4. A client that cannot render a
declared version shows the summary and an update-required state (protocol §2). Message cards
(`message-cards.md`) accept the same components at version 4.

## New components

None takes input, runs an action or reaches the agent.

| Component | Props | Rules |
| --- | --- | --- |
| `Steps` | `label`, `items` (bound array), `startedAt?`, `endedAt?` | See [Steps](#steps) |
| `Timeline` | `label`, `events` (bound array), `limit?` (1–50, default 20) | See [Timeline](#timeline) |
| `Image` | `box`, `alt`, `caption?`, `fit?` (`contain` default, `cover`) | See [Image](#image) |
| `Tabs` | `label`, `tabs` (2–6 `{id, label}`, distinct ids) | One child per tab, in tab order. The app shows one child at a time. The choice stays on the device: it is not state and never reaches the agent |
| `Compare` | `label`, `options` (2–3 `{id, label}`, distinct ids), `rows` (literal array or binding), `recommend?` (`{id, reason}`) | See [Compare](#compare) |

### Steps

`items` binds to an array of objects. Each object's schema declares `title` (string) and
`status` (string). The statuses are the checklist's: `Pending`, `In progress`, `Blocked`,
`Done`. A Steps element can therefore bind to the `/task/items` of a card that uses the
[checklist completion rule](protocol.md#checklist-completion). Optional row fields:

| Field | Meaning |
| --- | --- |
| `note` | A muted second line, such as the reason a step is blocked |
| `agent` | The runtime doing the step: `claude`, `codex`, `gemini` and other known names get their colour and initial; any other name gets a neutral monogram |
| `activity` | What the step is doing now; shown only while the step is `In progress`, with a light shimmer that stops under Reduce Motion |
| `retries` | Non-negative integer; shown as ↻ n beside the step when above 0 |

An unknown status reads as `Pending`. Progress is a bar with one segment per step, and only
`Done` fills one. The header reads "n of m steps". A `Blocked` step turns its segment orange.
No percentage is drawn.

`startedAt` and `endedAt` are ISO 8601 strings, given literally or bound. The app counts the
runtime from `startedAt` to `endedAt`, or to now while `endedAt` is absent or null, so an agent
never updates state only to advance a clock. Without `startedAt`, no runtime is shown.

The expanded form lists every step on a rail. The collapsed form is the title, "n of m
steps", the segmented bar, the runtime, the agents once each in step order and the active step's
activity. A `Steps` element may be a `spec.tile` entry; its tile is the collapsed form.

### Timeline

`events` binds to an array of objects. Each object's schema declares `at` (ISO 8601 string)
and `label` (string). The optional `detail` is a muted second line, and the optional `tone` is
a tone from catalog v3. The app sorts events newest first and writes times relative to now. It
shows the latest `limit` events and states how many more there are. An event whose `at` does
not parse is listed last, without a time. Steps is the plan; Timeline is the record.

### Image

`box` is the id of a Box item, given literally or bound to a string. The app loads the item's
image through the boss's own Box access, so a card can show only what the boss can already
open, and it cannot load an outside URL. `alt` is required and is read by VoiceOver. A missing,
unreadable or non-image item shows the alt text in a bordered box of the image's place, never
an empty box. Tapping a loaded image opens it full screen.

### Compare

Each row is `{label, values, better?, unit?}`. `values` maps an option id to a number, a
string or null. `better` is `higher` or `lower` and applies only to numeric rows. The best
numeric value in such a row is marked, and a tie marks every tied cell. A null reads as "—". A
bound `rows` points to an array of objects whose schema declares `label` (string) and `values`
(object). `recommend.id` must be one of the option ids. The app states it under the table as
"Recommended: label, reason", so the recommendation is never implied by colour alone. On a
narrow screen the options stay side by side, at most three.

## Message cards

`Steps`, `Timeline`, `Image`, `Tabs` and `Compare` join the components a message card may use.
The [message card rules](message-cards.md) still apply. A message card is a snapshot, so a
`Steps` card without `endedAt` keeps counting its runtime. An agent that reports finished work
sets `endedAt`.

## Unchanged rules

- A gap in a series is `null`, never 0.
- No percentage without a real denominator. Steps counts steps; it never estimates time left.
- Labels, tab, option and row definitions are literal. Live values such as steps, events,
  image ids and bound rows bind to state.

## Acceptance

The baseline is the boss's reference "Agent task card" (Flo, 2026-12) and today's `todo.json`
card. On that card a checklist is a status table, with no agent, activity, retry or runtime.
The change ships when the following all hold:

- `agent-task.json` renders as the canvas shows, light and dark, on the Mac and on iPhone.
- The same card is accepted at version 4 and rejected at version 3 by `panel-runtime`, the
  server, the CLI and HibossKit's decoder.
- A version 3 card renders unchanged.

Release order: server, then apps, then CLI and publishers.
