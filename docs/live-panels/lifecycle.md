# Dynamic card lifecycle protocol

Scope: publication, ownership, freshness, terminal results, and wall visibility.
Durable intake questionnaires are specified in [questionnaires](questionnaires.md); the
tested contract is in [implementation](implementation.md).
This document specializes the [panel protocol](protocol.md) and
[runtime contract](runtime.md). It owns lifecycle rules where those older proposals
are less specific. Retention timings below are proposed product defaults.
[ActivityKit reference and mapping](activitykit-reference.md) explains the Apple
Live Activities model that informs stale deadlines and result dismissal.

## 1. Product contract

A panel is a durable task surface. An agent owns its task state; the boss owns its
place on the wall. Disconnecting, dismissing a card, and ending work are different
operations. None is inferred from another.

| Dimension | Values | Authority |
| --- | --- | --- |
| Task | running, paused, completed, failed, cancelled, lost | Owning agent or server, committed in D1 |
| Data freshness | awaiting_data, live, stale, offline | Server lease and observation receipts |
| Placement | automatic, pinned, archived | Boss preferences, committed in D1 |
| Local connection | connecting, connected, disconnected, resyncing | Each device |

`needs_input` is derived from open blocking requests, independent of task state.
A terminal card displays its outcome and final timestamp instead of becoming
"Offline" after its producer exits. A paused card displays "Paused" and the last
observation time instead of claiming its retained values are live.

No data tick, stale transition, or successful completion opens the interrupt island.
Only the existing attention contract determines interruptions. A failure result on
the wall is not implicitly a request for authorization or a synthetic inbox message.

## 2. Identity and publication

`panelId` identifies one task execution. `taskKey` groups related executions within
`(agentId, targetBossId)`; `sessionId` attributes work but does not own its lifetime.
A continuing task across sessions reuses its panel; a retry after a terminal outcome
creates a new panel with `supersedesPanelId`. A lost panel can reopen under a fresh producer epoch.

A retry of the same task keeps the same `taskKey`; a commit or attempt number belongs in
the title or summary, not in the key. When a publication omits `supersedesPanelId`, the
server sets it to the most recently created ended panel (`completed`, `failed`,
`cancelled` or `lost`) with the same `(agentId, targetBossId, taskKey)`. A running or
paused panel with that key is not linked. An explicit `supersedesPanelId`
(`hiboss panel publish --supersedes PANEL_ID`) must name an ended panel of the same agent
and boss, and takes precedence. A superseded card leaves the boss's current view.

Publication is idempotent by `(agentId, Idempotency-Key)`. The same key and body
returns the original panel; a changed body conflicts. A new execution requires a
new key, even if its initial document matches a prior execution. The CLI must stop
using only a document hash to identify all future runs of that document.

Creation durably records the definition, initial state, task state `running`, and a
`panel.created` outbox event. The client may display the initial state immediately,
with "Waiting for producer" until an observation is accepted. A publish receipt is
not a producer connection or proof the task's external process started.

Publication accepts `mode: run | monitor` and `expectedUpdateIntervalSeconds` (5–3600, default 15).

The full producer document is `{ "task": ... }`: `stateSchema` and `initialState`
validate that root, while wire snapshots carry only the subtree as `task`. Patches
use `/task/...`. This follows current publication fixtures and validation code.

## 3. Task transitions

```mermaid
stateDiagram-v2
    [*] --> running: publish
    running --> paused: pause
    paused --> running: resume
    running --> completed: complete
    paused --> completed: complete
    running --> failed: fail
    paused --> failed: fail
    running --> cancelled: cancel
    paused --> cancelled: cancel
    running --> lost: session ended or no contact
    paused --> lost: session ended
    lost --> running: claim or update
    lost --> completed: complete
    lost --> failed: fail
    lost --> cancelled: cancel
    completed --> [*]
    failed --> [*]
    cancelled --> [*]
```

| Command | Preconditions | Durable result |
| --- | --- | --- |
| pause | running; expected versions/epoch match | paused; revoke producer lease; retain snapshot |
| resume | paused; expected versions match | running; new producer must acquire a new epoch |
| complete | running/paused/lost; final checkpoint valid; no unresolved requests | completed plus immutable final snapshot |
| fail | running/paused/lost; failure code and readable reason | failed plus final snapshot and request handling |
| cancel | running/paused/lost; readable reason | cancelled plus final snapshot and request handling |

Lifecycle commands are reports from the owning agent. They do not kill an OS process
or prove an external operation has stopped. The producer reports pause/cancel only
when its executor has reached that condition. A future boss "Stop task" action
must request an executor operation and show acknowledgement separately. Archiving
is already a boss action and carries no execution authority.

Running panels accept updates under the current lease. On a lost panel the owning producer
can send an update with a null epoch and the frozen base sequence. The response names a new
epoch. On revival, a claim or update with an optional `sessionId` binds the panel to that
session of the owning agent. Without it the panel keeps its existing session. Migration
`0077_panel_lost.sql` adds loss history and settlement indexes. A fenced epoch cannot revive a panel.
Paused panels permit lifecycle commands and valid request submissions, but no live
producer writes. Definition replacement is allowed only while running/paused,
creates a new revision, and fences the previous epoch before new state is accepted.

Every terminal transition persists a final bounded checkpoint before acknowledging
success. If there have been no live writes, use the validated initial task state;
mark its provenance `initial`, rather than fabricating a last observation time.
A complete/fail/cancel command may supply a schema-valid `finalTask` replacement.
The command names the exact base checkpoint; intervening updates cause a conflict.

For all terminal commands, `openRequests: reject | withdraw` is explicit, with
`reject` as the default. `withdraw` closes only requests still open in the same
transaction and requires a reason. Accepted answers remain immutable. Completing
with an unanswered request must never silently imply an answer.

## 4. Producer lease and observation freshness

The server issues a random epoch and binds it to panel, definition revision, and
producer identity. Clients cannot select epochs. Lease duration is 45 seconds;
renew every 15 seconds. An expired lease cannot be renewed: claim a new one.
An unexpired lease can be replaced only by an explicit takeover naming its epoch.
All claims, renewals, updates, and control commands serialize per panel across sockets.

A new epoch begins at sequence zero with the latest compatible durable task state,
or the current definition's initial task state. The server emits that full baseline
before accepting patches. Restoring a snapshot does not refresh observation time.
Old-epoch writes, renewals, and lifecycle reports are fenced permanently.

Three events have distinct meanings:

- `lease.renew` proves producer presence and extends `leaseExpiresAt`.
- `state.update` commits observed data and updates `lastObservedAt` at server time.
- `state.unchanged` confirms the producer rechecked the source and its values remain
  unchanged. It names the exact current checkpoint and advances a separate
  `observationVersion`, without incrementing the state patch sequence.

Each accepted observation includes `staleAt`, computed by the server as
`lastObservedAt + max(15, 2 × expectedUpdateIntervalSeconds)`. It is a content
validity deadline, independent of `leaseExpiresAt`.
A new accepted observation replaces it; a duplicate receipt, heartbeat, or refetch
preserves it. Clients can mark cached data stale without another server message.

Both observation commands use an `updateId`, exact revision/epoch, and base sequence.
An idempotent retry returns the original observation time; it cannot manufacture
freshness. A socket ping, client refetch, reconnect, or lease renewal is never a data
observation. Producers must not emit `state.unchanged` merely because a timer fired.

For a connected client observing a running task, evaluate in this order:

1. Without any accepted observation: `awaiting_data` (show retained initial values).
2. Server time at or after the checkpoint's `staleAt`: `stale`.
3. Otherwise: `live`.

The lease is not part of freshness. A periodic publisher (`hiboss panel update`) claims and
releases a lease for each update, and a release reaches no viewer, so the declared
`expectedUpdateIntervalSeconds` alone decides how long an observation stays live: twice the
interval, so one late update does not flap the card. A producer that dies shows `stale` at
`staleAt`, which for the default 15-second interval is earlier than the 45-second lease.

A disconnected/resyncing viewer shows its local connection status and cached time,
even if its cached lease would otherwise imply live. Server timestamps are UTC;
clients estimate server time using response time plus monotonic elapsed time and
refresh that estimate on foreground. A device wall-clock change cannot revive a lease.

Complete or fail the card before ending the session. Ending the session marks running or paused
cards lost. After 24 hours without panel or session contact, a running card with no active lease
or open blocking request becomes lost. An owner can reclaim it or report the final outcome.
The loss receipt records `lostAt = terminalAt` and the reason in `lostReason` and `result.code`.
Revival clears the current result and terminal time. Later outcomes preserve loss history.

## 5. Visibility, results, and retention

Publication sets `visibleUntil` to the server creation time plus `lifecycle.initialVisibilitySeconds`
(default 3600 seconds). Existing checkpoints without a deadline use the original creation time.
Each `state.update` and `state.unchanged` must include `renewForSeconds`. A JSON `null` keeps the
current deadline. An integer from 1 to 86400 sets a new deadline that many seconds after acceptance.
The same bounds apply at publication. Missing declarations are rejected before observing progress.
Replaying an accepted update ID returns its original receipt. Lease activity and reconnects keep the deadline.

An automatic card leaves Watching at the deadline. Active tasks remain in Archived, ended tasks
remain in Results, and pending questionnaires stay in Needs input. Expiry preserves the task,
history and producer ownership. Explicit renewal of an active card restores the same panel ID.
Use matching server and producer CLI versions for updates. Older native clients do not apply the deadline.

Before expiry, running and paused cards remain visible. Completed and cancelled cards leave the wall once
seen. Failed and lost cards leave once acknowledged. Pins keep cards visible and archive hides
them. These preferences apply to the current terminal version. Results remain readable.

Unseen terminal results retain an unread marker in Results after leaving the wall.
Fetching a page never marks results read. Explicitly opening the final result records
`seenTerminalVersion` for that boss; acknowledging a failed or lost result is a separate
explicit action. Marking a result seen on one device syncs to the boss's other devices.

Boss preferences use their own `preferenceVersion`; producer metadata writes cannot
overwrite them. `pin` selects pinned, `archive` selects archived, and `restore`
selects automatic. Restoring an already retired terminal panel opens it in Results;
pin it to return it to the wall. A pin/retirement race resolves by the latest
committed preference, not device arrival order.

Do not remove a card from under an active pointer, keyboard focus, or open detail.
Defer visual removal locally until interaction ends; the Results destination already
contains it. Retirement never closes an editor or discards its draft. Reduced Motion
uses an immediate visibility change once that interaction boundary is reached.

Terminal snapshots, definitions, and decisions remain until an explicit future delete
operation. Wall retirement is not a storage TTL. No automatic data deletion is part
of this protocol. A future retention policy must preserve referenced decision evidence.

## 6. Commands and versioned messages

This implementation uses `protocolVersion: 2`. The previous v1 relay
cannot enforce its required fields. Catalog version stays 1 because no component
schema changes. Implementations reject unsupported protocol versions explicitly;
do not run a legacy relay path with weaker lifecycle guarantees.

All control writes require `Idempotency-Key`, `expectedMetadataVersion`, and
`expectedDefinitionRevision`. Commands from a running producer also name
`expectedEpoch` (null only when no current lease exists). Terminal commands require
`expectedState: { epoch, sequence }`, or null if only initial state exists.

```http
POST /api/panels/panel_123/lifecycle
Idempotency-Key: finish-run-42
Content-Type: application/json
```

```json
{
  "protocolVersion": 2,
  "action": "complete",
  "expectedMetadataVersion": 3,
  "expectedDefinitionRevision": 1,
  "expectedEpoch": "epoch_7",
  "expectedState": { "epoch": "epoch_7", "sequence": 18 },
  "openRequests": "reject",
  "finalTask": { "completed": 24, "failed": 0 },
  "result": { "title": "24 tests passed", "message": "Checkout suite completed." }
}
```

A 200 response contains `operationId`, `metadataVersion`, task state, `terminalAt`,
`lostAt`, `lostReason`, and the exact `finalSnapshot` reference. A 202 contains only the operation
receipt and `status: pending`; the client shows "Saving result", not "Completed".
`GET /api/panels/:id/operations/:operationId` resolves ambiguous responses.
All accepted operation receipts persist with the panel; retries return the same
outcome even after the task becomes terminal. Conflicting bodies return 409.

| Surface | Additional contract |
| --- | --- |
| POST /api/panels | v2 lifecycle policy; optional supersedesPanelId, otherwise the latest ended panel with the same taskKey |
| POST /api/panels/:id/producer-lease | claim, renew, or explicit takeover |
| POST /api/panels/:id/lifecycle | pause, resume, complete, fail, cancel |
| PUT /api/panels/:id/definition | full revision replacement and epoch fence |
| PUT /api/panels/:id/preferences | placement, and seen/acknowledged terminal version (terminal panels only), with expectedPreferenceVersion |
| GET /api/panels | scoped metadata with authoritative lifecycle projection; `cursor`/`limit` pagination (default 50, maximum 100), no server-side view filter |
| GET /api/panels/:id/state | latest checkpoint, or immutable terminal checkpoint |

Every state/observation frame names panelId, definitionRevision, epoch, sequence,
observationVersion, lastObservedAt, staleAt, and leaseExpiresAt. Patches also name
baseSequence. Observation deadlines are null until an observation has been accepted. Control
frames are `panel.changed`, carrying metadataVersion, and `panel.preferences.changed`,
carrying preferenceVersion. They trigger authoritative reads, never speculative success.

Add a boss-scoped discovery subscription for creation, retirement-relevant metadata,
and preference changes. Existing per-panel subscriptions alone cannot discover a
new card. Reconnect/foreground reconciles the paginated list; append newly discovered
IDs in server creation order and retain existing wall slots. Never reset ordering to
"most recently updated". A missed discovery event must not strand a card forever.

## 7. Persistence and crash recovery

D1 owns lifecycle, definitions, terminal snapshots, result receipts, preferences,
control receipts, and an outbox. The existing recipient-scoped PanelRoom owns leases,
latest task snapshots, observations, and a durable per-panel pending-operation record.
Do not assume an atomic transaction across these stores.

For a terminal transition:

1. Authorize, check idempotency, then enter that panel's command queue. Validate
   versions, state cursor, finalTask, and required request handling.
2. In a DO storage transaction, persist a pending operation and freeze its exact
   final checkpoint. Fence producer writes before any cross-store await.
3. In one conditional D1 batch, claim the expected metadata version; insert the
   final checkpoint, terminal record, operation receipt, request withdrawals, and
   outbox event. Predicates recheck authorization and request state at commit time.
4. Mark the operation committed in DO storage, release the lease, and broadcast
   the new metadata version. Only a durable D1 commit permits a terminal receipt.
5. A lost response is resolved by the same operation key. A DO restart reloads its
   pending operation before accepting any writes for that panel.

If D1's outcome is unknown, keep the write fence and report pending. Recovery checks
the authoritative receipt before retrying. A definitively rejected command records
its rejection and releases the pending fence, but never revives the old epoch; a
running producer must claim a fresh one. Pause and definition replacement use the
same prepare/commit/reconcile pattern; resume cannot grant a lease before D1 commits.

A D1 batch is transactional, but a zero-row compare-and-set is not itself a SQL
failure. Guard every dependent insert with the winning operation identity, or enforce
a constraint that aborts the batch. An unconditional final snapshot/outbox insert
after a failed CAS is invalid. These are implementation requirements based on the
[D1 batch contract](https://developers.cloudflare.com/d1/worker-api/d1-database/#batch).

Use local DO transactions for the pending record/checkpoint/fence. Do not stretch
a local transaction across a D1 request. The available local transaction APIs are
specified in [DO storage](https://developers.cloudflare.com/durable-objects/api/sqlite-storage-api/).

Recovery alarms are idempotent. Each recipient DO schedules its earliest pending
repair; it does not create a new alarm for every telemetry sample. Alarms can execute
more than once and retries are bounded, so retain durable pending work and add a
periodic repair scan after retry exhaustion. See the
[alarm guarantees](https://developers.cloudflare.com/durable-objects/api/alarms/).

Answer-versus-terminal races resolve in D1: an answer that commits first stays accepted;
a withdrawal that commits first rejects the answer. No answer is deleted or converted
into approval by a task transition. Device drafts remain isolated throughout recovery.

## 8. Implementation sequence and acceptance gates

Migration 0035 adds lifecycle, final snapshots, preference and operation receipts,
and the control outbox. The v2 relay issues expiring server epochs and serializes
commands per panel. Native clients use server deadlines and a monotonic clock.
The implementation status page records verification and deployment boundaries.

1. **Durable lifecycle:** typed v2 commands, metadata CAS, final checkpoints, command
   receipts, and crash recovery. Verify publish → updates → complete → reload.
2. **Producer ownership:** server epochs, lease expiry/takeover, strict frame validation,
   per-panel serialization, idempotent observations, and schema-valid state patches.
3. **Wall lifecycle:** discovery, reconciled ordering, result presentation, pin/archive,
   retirement deadlines, and native result receipts on macOS/iOS.
4. **Requests:** integrate atomic request withdrawal and submission races when durable
   structured interactions ship. Do not pretend current local form capture is durable.

Required E2E cases: finish races an update; two producers claim concurrently; an old
epoch sends a late finish; a duplicate finish loses its response; D1 fails before/after
commit; DO restarts while fenced; a heartbeat continues while source observations stop;
a viewer reconnects to an old snapshot; a paused task resumes under a new epoch; a pin
wins against retirement; a new panel is discovered without restarting the app; a timed
result leaves an unread Results entry; staleAt elapses without any incoming frame;
a dismissed system Live Activity leaves the underlying task running; completed, failed and cancelled panels reject further patches.

## Deployment

Roll forward after deployment. Rolling back strands panels published by the new Worker because
the old Worker rejects their lifecycle with `invalid_lifecycle`. Publication specs that still send
`ttlSeconds` receive HTTP 422.
