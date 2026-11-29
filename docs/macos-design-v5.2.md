# macOS design v5.2 — live panel lifecycle

v5.2 changes how a live panel lives and leaves, on the server, the CLI, the shared
`HibossKit` projection and the Mac. Colours, type and `DesignTokens` stay as they are. The
sidebar stays the current app's (`OverviewSidebar`: Workspace, Sessions grouped Needs you /
Working / Idle with search, History), not v5.1's destinations-only list. The canvas
("HiBoss macOS UI v5.2 — live panel lifecycle") is the reference for every screen named here. `docs/live-panels/lifecycle.md`
is updated in package 1 to match this document and stays the protocol's owner.

## Why

A sample of one agent's 17 panels on 2026-11-29: 9 were `running` and none had ever
received an observation; 8 of those had passed their one-hour `expiresAt`. The 8 completed
panels had all left the wall. Four faults follow from the v2 contract, not from the layout:

1. **A lapsed running panel is shown nowhere.** Active hides it by TTL, Results holds only
   terminal panels, Archived only archived ones. Today and the sidebar count it anyway
   (`WatchingRoute.running` ignores expiry), so the sidebar counts 9 and the wall shows 1.
2. **A panel never ends.** Lease and TTL expiry never change task state, and a session end
   expires its asks (`abandoned-asks.ts`) but skips its panels (`routes/sessions.ts`). An
   agent that stops without `panel complete` leaves a card that is running forever.
3. **The boss carries the model.** Four freshness words, five task states, three placements,
   seen and acknowledged versions, and a TTL line ("On the wall until 10:31"). A card can
   leave the wall five ways: TTL lapse, 10 min after completion, 1 min after cancellation,
   acknowledgement of a failure, archive.
4. **Visibility depends on the agent remembering.** Streaming does not extend the TTL; only
   `panel renew` does, and agents do not call it.

## The lifecycle the boss sees

One line, in words, on every tile:

| Phase | Task states | Tile says | Leaves the wall |
|---|---|---|---|
| Working | running, paused | "Updated 6 s ago", "No update for 14 min", "Waiting for the first update", "Paused 9:20" | never by time |
| Needs you | any state with an open blocking request | the request's title and deadline | when the request closes |
| Ended | completed, cancelled | outcome and time | once seen |
| Ended, attention | failed, lost | outcome, reason and time | once acknowledged |
| Archived | any | — | immediately, by the boss |

A pin keeps any card on the wall. Archive hides any card. Neither carries execution authority.

## Contract changes (protocol v3)

### `lost`: a server-authored ending

`lost` is a new terminal task state: HiBoss lost contact with the producer and no result
was reported. It is never a success and never implies an answer to an open request.

| Trigger | When | `result.code` |
|---|---|---|
| Session end | `PATCH /api/sessions/:id` to `completed`, or `DELETE /api/sessions/:id`, settles every running or paused panel of that session in the same D1 batch, as asks are expired today | `session_ended` |
| No contact | Hourly sweep: a running panel with no unexpired lease and no accepted write for `max(2 h, 4 × expectedUpdateIntervalSeconds)` since its last contact (last observation, last lease renewal, else creation) | `no_contact` |

A paused panel becomes `lost` only on session end; pausing for days is legitimate.

The settlement is a terminal transition like any other: it persists a final checkpoint
(provenance `initial` when nothing was observed), withdraws open requests with the reason
"The agent's session ended", fences the producer epoch and writes the outbox event. It runs
through the same per-panel prepare/commit path as `complete`, never as a bare UPDATE.

**A late report wins once.** The owning agent may still send `complete`, `fail` or `cancel`
to a `lost` panel; that replaces `lost` with the reported outcome and records both times.
Producer state writes and `resume` stay rejected: continuing work republishes with
`supersedesPanelId`. A network partition therefore costs a temporary "Lost contact", not a
wrong outcome.

### Removed

- `ttlSeconds`, `expiresAt`, `POST /api/panels/:id/renew` and `hiboss panel renew`. Visibility
  follows task state and boss placement only.
- `dismissalPolicy`, `dismissAt` and the 10 min / 1 min timers. An ended card leaves when it
  has been seen (completed, cancelled) or acknowledged (failed, lost).

Publication and lifecycle commands carry `protocolVersion: 3`. A v2 body is rejected with
`unsupported_protocol`, so the server deploy and the CLI release ship together (package 2).

### Kept

Producer lease and epochs, `staleAt`, `state.unchanged`, idempotency keys, CAS versions,
`seenTerminalVersion`, `acknowledgedTerminalVersion`, pin/archive/restore, `supersedesPanelId`,
and the rule that no data tick, stale transition or ending opens the Island.

## Seen and acknowledged

- **Seen** (completed, cancelled): the tile was fully visible for 2 s in the key main window,
  or the boss opened the panel. The outcome is on the tile, so seeing the tile is seeing the
  result. Recorded as `seenTerminalVersion`; syncs to the boss's other devices.
- **Acknowledged** (failed, lost): the tile's "Acknowledge" button, the detail's button, or
  "Acknowledge all" in Ended. Recorded as `acknowledgedTerminalVersion`.
- A card that qualifies to leave does not leave from under the pointer, keyboard focus or an
  open detail. It leaves when the boss next navigates away from that surface. Reduce Motion
  removes it without animation.

## One projection

`HibossKit` exposes one function, `PanelWall.place(tile, now) -> PanelWallPlace`
(`.now(group)`, `.ended`, `.archived`), used by the Watching wall, the Today summary, the
sidebar count and iOS alike. No surface filters tiles on its own.

Order within Now: needs input, failed, lost, running, paused, completed, cancelled; within
a group, creation order. Producer data never reorders the wall.

## Freshness, as words

A running tile shows one of three phrases, from the server's `staleAt` and lease:

| Server facts | Phrase |
|---|---|
| no accepted observation | Waiting for the first update |
| observation before `staleAt`, lease held | Updated 6 s ago |
| past `staleAt`, or no lease | No update for 14 min |

"Live", "Stale", "Offline" and "Awaiting data" are no longer tile words. The device's own
connection lives in the toolbar chip ("Live · updated 6 s ago" / "Offline · showing 9:32");
while offline every tile's phrase reads "as of 9:32".

## Mac surfaces

| Surface | Change |
|---|---|
| Watching toolbar | Segmented filter Now · Needs input · Ended, with counts; Archived behind a toolbar button |
| Wall tile | State word with glyph, the freshness phrase; failed and lost tiles carry Acknowledge |
| Lost tile | Grey values, "Lost contact" with the reason ("session ended 11:58" or "no update since 9:38") and "Nothing was reported as done." |
| Panel detail | Footer replaces "On the wall until 10:31" with the lifecycle line: started, last update, how it ended; Acknowledge / Pin / Archive in the toolbar |
| Ended | A list, newest ending first, unacknowledged failed and lost on top, with Acknowledge all |
| Today | Watching summary shows the first three Now cards and links with the wall's count ("All 9"); its header names "9 on the wall · 3 need a look" |
| Sidebar | Current layout kept; the Watching badge counts what needs a look on the wall (needs input, failed, lost), from the same projection |

The Island and notifications do not change.

## Packages

Each package lands on its own branch and merges only when the app is coherent with it.

| # | Package | Change | Status |
|---|---|---|---|
| 0 | Design | This document and the v5.2 canvas (8 boards) | done |
| 1 | Server | `lost`, session-end settlement, the no-contact sweep (registered in the read-budget gate), late report over `lost`, protocol v3, TTL/renew/dismissal removed; `lifecycle.md` rewritten | |
| 2 | CLI and guides | v3 bodies, `renew` and `--ttl` removed, `lost` shown by `show`/`list`; panel guide and CLAUDE.md say a session end settles open cards | |
| 3 | HibossKit | `PanelWall.place`, freshness phrases, seen-on-visible, acknowledge all; iOS compiles and renders `lost` | |
| 4 | macOS | Watching filter, tiles, lost tile, detail footer, Ended list, Today and sidebar counts | |

Release order: 1 and 2 deploy together; 3 and 4 ship in the next macOS release, with iOS
v5.1 package 5 (Watching) adopting the same projection.

## Rules every package keeps

- An ending is reported or settled, never inferred from a timer on the client.
- `lost` never counts as completed and never answers a request.
- A series gap is drawn as a gap; a percentage appears only with a real denominator.
- New strings carry every locale and pass `python3 macos/scripts/i18n-audit.py`.
