# Message cards: catalog elements inside a message

A message's Markdown details can carry display cards between paragraphs, so an agent can
answer with text, a chart, a table and more text, in that order. A card is a fenced block
whose info string is `hiboss-card` and whose body is one JSON object. Cards are static:
they show the values the agent sent and never update, take input or run an action. Anything
that changes while a task runs is a [live panel](protocol.md); anything that is only words is
Markdown.

````markdown
The overnight sweep finished. Latency stayed flat until the cache was cold:

```hiboss-card
{"catalogVersion": 3,
 "spec": {"root": "chart", "elements": {
   "chart": {"type": "LineChart", "props": {"label": "p95 latency", "unit": "ms",
     "values": {"$state": "/p95"}}, "children": []}}},
 "state": {"p95": [184, 191, 188, null, 203, 640, 197]}}
```

The spike at sample 6 is the cold cache; nothing else moved.
````

## Finding a card

Both the server and the apps scan the details line by line, exactly as the native Markdown
parser does, so they find the same cards:

- A line whose trimmed text starts with three backticks or three tildes opens a fence. The
  rest of that line, trimmed, is the info string; its first word decides the fence's kind.
- Inside a fence no other line opens anything. The fence closes at the first line whose
  trimmed text starts with the same three characters.
- A closed fence whose first info word is exactly `hiboss-card` is a card. An unclosed fence,
  or a fence with any other info word (including four backticks), is not a card.

`panel-runtime/fixtures/message-cards/fences.json` is the shared case table that the
TypeScript and Swift scanners are both tested against.

## The card body

| Key | Rule |
| --- | --- |
| `catalogVersion` | A catalog version the server accepts (1–4 today); newer components need the newer version, as in a panel |
| `spec` | A panel spec (`root`, `elements`) with the same element shapes and limits as a panel; `tile` is refused |
| `state` | Optional JSON object that bindings (`$state`) point into. Its schema is derived, so no `stateSchema` is sent |

No other key is allowed. Literal props need no state: a `Metric` value, a chart's `values`
and a table's `rows` may be written in place. State is for the props that must bind
(`Metric.trend`, `BarChart.categories`, `Distribution.values`, `Table.rowsBinding`, and at
version 4 `Steps.items` and `Timeline.events`) and for
values the author would rather keep apart from the layout.

The derived schema declares every key it finds and constrains only what a binding checks:
an array of numbers and nulls is a series, an array of strings is a string list, an array
of objects declares every key any row has, an object of numbers is a numeric object, and every
other value is left open. An empty array is typed
by the prop that binds it (a series for `trend` and chart values, a string list for
`categories`, rows for `rowsBinding`, and rows with the fields each reads for `Steps.items`,
`Timeline.events` and a bound `Compare.rows`).

## What a card may contain

Display components only: `Stack`, `Grid`, `Section`, `Text`, `Metric`, `Progress`, `Status`,
`Table`, `LineChart`, `BarChart`, `Distribution`, and at version 4 `Steps`, `Timeline`,
`Image`, `Tabs` and `Compare` ([catalog v4](catalog-v4.md)). Inputs (`TextInput` … `Button`,
`RankedChoice`, `ItemReview`) and any `on` action are refused: an answer needs an ask, and a
card has no request to submit to. A card must contain at least one element other than
`Stack`, `Grid`, `Section`, `Tabs` and `Text`; a card of only words is Markdown in the wrong place.

The live-panel rule that every display card needs a state-backed visualization does not
apply: a card is a snapshot, not a task. The other display rules do: a gap is `null`, and a
`Progress` or `Distribution` states a real denominator.

## Limits

At most 4 cards per message, each body at most 12 KiB of JSON and all of them together at
most 32 KiB. Details without cards keep having no limit of their own. A card that fails
validation fails the send with `400` and a message naming the card's position and the JSON
Pointer inside it, such as `hiboss-card 2: /spec/elements/chart/props/values: …`. The server
validates without rewriting the details, so a signed message stays as it was signed.

## Every surface that shows details

| Surface | Shows |
| --- | --- |
| iOS and macOS message detail, session transcript, history | The card, drawn by the panel renderer where the fence was |
| A card the app cannot read (newer catalog, damaged body), text inside an embed or card | One line, "Card · needs a newer HiBoss" or the card's first label; never raw JSON |
| Push subtitle, Live Activity, Watch excerpt and detail, session and thread previews, search | The details with each card replaced by `[card: <first label>]` |
| Web console | The same placeholder line, shipped with the Worker that accepts cards |
| Apps released before cards | The fence as a code block (raw JSON); agents are told about cards only once the apps that draw them are out |

## Acceptance

The baseline is today: a report's numbers arrive as Markdown tables and prose. The change
ships when one message with prose, a `LineChart` with a gap, a typed `Table` and a
`Distribution` renders in place on iPhone and on the Mac, in light and dark; when the push
subtitle, the Watch excerpt and the session preview of that message show placeholders and
no JSON; when the server refuses an input component, a fifth card and an oversized card with
the card's position and pointer; when the TypeScript and Swift scanners agree on every case
in the shared table; and when a message without cards renders exactly as before.

## Release order

Server, then the apps, then the guide that tells agents about cards. Until the apps ship,
an app that predates cards shows the fence as a code block; the server accepts cards from
its release on, so agents are not told about them until the apps are out.
