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

## Contract changes

### `lost`: a server-authored ending

`lost` is a new terminal task state: HiBoss lost contact with the producer and no result
was reported. It is never a success and never implies an answer to an open request.

| Trigger | When | `result.code` |
|---|---|---|
| Session end | The owning session is explicitly ended (`PATCH /api/sessions/:id` to `completed`, or `DELETE`). Each running or paused panel of it is settled through the per-panel ending path after the session's end commits | `session_ended` |
| No contact | Hourly sweep: a running panel with no panel write (observation, lease, lifecycle command) **and** no heartbeat from its session for 24 h, and no open blocking request | `no_contact` |

Facts behind the triggers (checked 2026-11-29): no CLI path ends a session today. The Claude
Code Stop hook marks the session `waiting` because Stop fires on every turn boundary
(`cli/src/commands/hook.rs`), and a gone session only falls out of the active window by the
server's 15-minute `last_seen_at` cutoff. So session end fires only once a client sends it (a
SessionEnd hook is package 2's question), and no contact carries the 9 cards found. A one-shot
`hiboss panel update` sets `lastObservedAt` and releases its lease; those 9 were never updated
after publication. A paused panel becomes `lost` only on session end.

The settlement is a terminal transition like any other and runs through the same per-panel
prepare/commit path as `complete` (`lifecycle.md` §7): the DO freezes the final checkpoint
(provenance `initial` when nothing was observed) and fences the epoch, then one conditional D1
batch commits the ending, withdraws open requests with the reason "The agent's session ended"
and writes the outbox event. It never runs as a bare UPDATE beside the session's own batch.

**The agent can always come back** (decision 2). Any write from the owning
agent replaces `lost`: an observation or lease claim returns the panel to `running` under a
new epoch, so a task handed to a new session keeps its card (`lifecycle.md` §2: `sessionId`
attributes work and does not own its lifetime); `complete`, `fail` or `cancel` ends it with
that outcome. Both times are recorded. A revived card that the boss had acknowledged returns
to the wall. The alternative keeps `lost` final and makes continuing work republish with
`supersedesPanelId`, which turns every handoff into a Lost card plus a new one.

### Removed

- `ttlSeconds`, `expiresAt`, `POST /api/panels/:id/renew` and `hiboss panel renew`. Visibility
  follows task state and boss placement only.
- `dismissalPolicy`, `dismissAt` and the 10 min / 1 min timers. An ended card leaves when it
  has been seen (completed, cancelled) or acknowledged (failed, lost).

The wire protocol stays at version 2: fields are removed, not reinterpreted. A publication or
renewal that still sends `ttlSeconds`, or a lifecycle command with `dismissal`, is refused with
`invalid_lifecycle` and the message "Cards stay visible until they end; ttlSeconds was
removed", and `POST /api/panels/:id/renew` is removed. A version bump was rejected because the
installed native clients accept only `protocolVersion: 2` checkpoints
(`HibossKit/Sources/HibossKit/PanelRelay.swift`), so v3 would break every live card on them.

**Release order.** Installed native clients decode `taskState` into a closed enum
(`PanelTaskState`), so the first `lost` panel would fail their panel list. The native releases
that decode `lost` (packages 3 and 4 on macOS, the HibossKit change on iOS) ship first; the
server and CLI (packages 1 and 2) deploy after them. Until then the new clients run against the
current server: no card is lost yet, and they ignore `expiresAt`/`dismissAt`.

### Kept

Producer lease and epochs, `staleAt`, `state.unchanged`, idempotency keys, CAS versions,
`seenTerminalVersion`, `acknowledgedTerminalVersion`, pin/archive/restore, `supersedesPanelId`,
and the rule that no data tick, stale transition or ending opens the Island.

## Seen and acknowledged

- **Seen** (completed, cancelled): the tile was fully visible for 2 s in the key main window,
  or the boss opened the panel. The outcome is on the tile, so seeing the tile is seeing the
  result. Recorded as `seenTerminalVersion`; syncs to the boss's other devices.
- **Acknowledged** (failed, lost): the tile's "Acknowledge" button, the detail's button, or
  "Acknowledge all" in Now. Unacknowledged failed and lost tiles stay in Now. Recorded as `acknowledgedTerminalVersion`.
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
| Ended | Acknowledged failed or lost tiles and seen completed or cancelled tiles, newest ending first |
| Today | Watching summary shows the first three Now cards and links with the wall's count ("All 9"); its header names "9 on the wall · 3 need a look" |
| Sidebar | Current layout kept; the Watching badge counts what needs a look on the wall (needs input, failed, lost), from the same projection |

The Island and notifications do not change.

Baseline: v5.2 starts from the shipped app, not from the v5.1 canvas. It adopts from v5.1
only the wall tile anatomy (state word and glyph first, value, one footer line, an even grid)
and the panel detail layout. The sidebar, Today's layout, the toolbar chip and the Island stay
as shipped; the boards draw v5.1-style Today and toolbar chrome only as context, and where it
differs from the shipped app the shipped app wins and only the Watching content changes.

The boss is satisfied with v5.1's Settings boards (M7: a separate Settings window opened only by
⌘, with a six-pane toolbar — General, Connection, Devices, Notifications, Advanced, About — and the
toolbar gear removed). v5.2 keeps that design as the Settings target (package 5).

Device Requests (decided 2026-11-29): the list moves out of the main sidebar's History section into
Settings › Devices, with waiting requests on top. A new join request opens its review window at
once, in front, without waiting for the boss to find it: one window per new request, shown once,
never reopened for a request already reviewed, closed by Approve, Reject or Later. The notification
and the menu bar item stay as the way back when the window was dismissed with Later.

## Decisions

The boss chose both recommendations on 2026-11-29:

1. **No-contact rule.** A panel turns lost after 24 h with neither a panel write nor a session
   heartbeat, and never while it has an open blocking request.
2. **Lost is reversible by its owner.** Any owner write revives it: an observation or lease
   claim returns it to running, and a lifecycle report ends it with that outcome.

## Packages

Each package lands on its own branch and merges only when the app is coherent with it.

| # | Package | Change | Status |
|---|---|---|---|
| 0 | Design | This document and the v5.2 canvas (8 boards); decisions recorded | done |
| 1 | Server | `lost`, session-end settlement, the no-contact sweep (registered in the read-budget gate), owner writes reviving `lost`, TTL/renew/dismissal removed; `lifecycle.md` rewritten | |
| 2 | CLI and guides | `renew` and `--ttl` removed, `lost` shown by `show`/`list`; panel guide and CLAUDE.md say a session end settles open cards | |
| 3 | HibossKit | `PanelWall.place`, freshness phrases, seen-on-visible, acknowledge all; iOS compiles and renders `lost` | |
| 4 | macOS | Watching filter, tiles, lost tile, detail footer, Ended list, Today and sidebar counts | |
| 5 | macOS Settings | v5.1 M7 Settings window (⌘, only, six-pane toolbar, toolbar gear removed); Devices pane holds Device Requests, removed from the sidebar; a new join request opens its review window at once | |

Release order: 3 and 4 (and iOS with the same HibossKit) ship first; 5 is independent and can ship in any macOS release; 1 and 2 deploy together
after them. iOS v5.1 package 5 (Watching) adopts the same projection.

## Rules every package keeps

- An ending is reported or settled, never inferred from a timer on the client.
- `lost` never counts as completed and never answers a request.
- A series gap is drawn as a gap; a percentage appears only with a real denominator.
- New strings carry every locale and pass `python3 macos/scripts/i18n-audit.py`.
