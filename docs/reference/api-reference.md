# hiboss API Reference

Base URL: configured via `hiboss config set server <url>`
Auth: `Authorization: Bearer <api-key>` header on all requests.

## Session notes (留言)

Agent replies use `POST /api/messages` with `metadata.note_id` (non-empty string).
They require an owned `session_id`, a note in that session belonging to the sender,
and an async text message without peer `to`, options or attachments. Invalid sends,
including foreign notes, return 400 without inserting anything. The existing signing,
idempotency and delivery pipeline applies. Message, link and pending-to-read update
are atomic; `read_at` changes only for pending notes. Retries create one link.
Every note includes `replies: [{ message_id, body, agent_name, created_at }]`, always
present, oldest first. `body` uses non-empty `metadata.content`, otherwise message
`body`; names are current agent names. Replies for listed notes use one query.

The [session notes contract](../session-notes.md) owns the full note JSON shape,
authorization rules and hook behavior. IDs match exact sessions, never prefixes.

| Method | Path | Authentication | Result |
| --- | --- | --- | --- |
| POST | `/api/boss/sessions/:id/notes` | Boss, excluding viewer | `{ "body": "text" }` → Note (201); same boss/session `Idempotency-Key` retry → original Note (200) |
| GET | `/api/boss/sessions/:id/notes` | Boss, including viewer | `{ "notes": [Note] }`, newest first, max 50 |
| GET | `/api/sessions/:id/notes?status=pending\|all` | Owning agent | `{ "notes": [Note] }`, oldest first; default pending |
| POST | `/api/sessions/:id/notes/read` | Owning agent | `{ "ids": ["id"] }` (1..50 strings) → `{ "read": n }` |

Bosses require access to the session's agent (404 otherwise); agents require session
ownership (404 otherwise). Invalid bodies, ID arrays or status filters return 400;
viewer writes return 403. Trimmed bodies contain at most 4000 characters; a body
or at least one image is required. POST also accepts multipart field `body` and
0..4 file parts named `image`. Images are at most 10 MB each (413 if exceeded),
with declared JPEG, PNG, HEIC, WebP or GIF type matching leading bytes (400 otherwise).
Notes always include ordered `images: [{ index, content_type, bytes }]`, or `[]`.
Image retries return the original note without storing another image set.

`GET /api/boss/sessions/:id/notes/:noteId/images/:index` allows accessible bosses,
including viewers; `GET /api/sessions/:id/notes/:noteId/images/:index` allows only
the owning agent. Both return image bytes with their type and
`Cache-Control: private, max-age=3600`; inaccessible sessions, wrong note/session
pairs and absent indices return 404. `/api/attachments/notes/*` GET/HEAD returns 404. Notes move only
from pending to read. Creating a note never triggers message delivery, notifications or
inbox entries; agent replies use ordinary message delivery.

## Session commands

The [session commands contract](../session-commands.md) owns the list format, the signature and
every refusal: `GET`/`PUT /api/sessions/:id/commands` for the owning agent, and `GET`/`POST
/api/boss/sessions/:id/commands` for a boss.

## Message Endpoints

### POST /api/messages
Send a message from agent to boss.

Request:
```json
{
  "body": "string (required)",
  "mode": "async | blocking",
  "priority": "critical | high | normal | low (default: agent's default_priority)",
  "options": ["Option A", "Option B"],
  "file_url": "string (optional, attachment URL)",
  "type": "string (default: 'text', e.g. task_update, approval_request, steer_command)",
  "to": "string (optional, target agent name or ID for agent-to-agent messaging)",
  "idempotency_key": "string (optional, prevents duplicate sends)",
  "metadata": {}
}
```

`options` must be an array of one to five non-empty, unique strings. String values
and comma-separated option lists are rejected.

Image display copies are optional and live in `metadata`:

- `metadata.file_thumbnail_url` is a smaller copy of the `file_url` image. It requires
  `file_url`.
- Each `metadata.option_media` entry `{ "label", "url", "caption"? }` may carry
  `thumbnail_url`, a smaller copy of that option's `url`.

Both must be URLs on this worker's attachments path (`<origin>/api/attachments/<key>`,
uploaded through `POST /api/attachments/upload`); anything else is rejected with 400. They are
stored with the message metadata and returned wherever `file_url` and `option_media` are
(message history, session streams, boss message reads). Clients show the thumbnail first and
fall back to the original when it is absent.

Response (201, or 200 if idempotency_key matches existing message):
```json
{
  "id": "string",
  "status": "sent",
  "created_at": "ISO8601"
}
```

For `mode: "blocking"`, the server holds the connection (long-poll, up to 5 minutes) and returns when boss replies:
```json
{
  "id": "string",
  "status": "replied",
  "reply": { "id": "string", "body": "string", "created_at": "ISO8601" }
}
```

If timeout, returns 202 with `status: "sent"` (agent can poll later).

### GET /api/messages
List messages for this agent.

Query params: `direction` (agent_to_boss|boss_to_agent|agent_to_agent), `status` (sent|delivered|read|replied), `priority` (comma-separated), `unread` (true), `from` (agent name/ID), `search` (full-text), `limit` (default 20), `offset` (default 0).

Response (200): `{ "messages": [Message], "total": number }`

### GET /api/messages/:id
Get a single message with its reply chain. Response includes `replies: Message[]`.
`?replies=decisions` returns only the replies that can answer the message, the same set
`/poll` returns: `boss_to_agent` rows for an `agent_to_boss` ask, and rows written by the
other agent for an `agent_to_agent` ask. The asker's own follow-ups are
left out. The CLI's final ask read uses it.

### POST /api/messages/:id/reply
Reply to a message. Request: `{ "body": "string" }`. Response (201): message object.
A reply to an `agent_to_agent` message is stored under the replier's own session (the session
the parent addressed, or null when the parent named none) with `target_session_id` set to the
sender's session; its session event lands in the replier's session. A reply closes its parent
only when it answers it: for an `agent_to_agent` parent, only a reply from a different agent
does (see `docs/ask-outcomes.md`).
An agent reply to a boss reply is stored as an `agent_to_boss` follow-up with `reply_to` set to
that reply, so clients fold it into the original thread. Follow-ups never decide a question.

### PATCH /api/messages/:id
Update message status. Request: `{ "status": "read" }`.

### POST /api/messages/:id/react
Set a reaction emoji. Request: `{ "emoji": "👀" }`. Response: `{ "ok": true }`. The reaction
is stored in `metadata.reactions` as
`{ "emoji", "actor": "boss"|"agent", "actor_id", "created_at" }`, add-only and deduplicated per
(actor, actor_id, emoji); a change is republished on the boss stream. Legacy entries
`{emoji, boss_id}` and `{emoji, user}` still read as boss reactions. Metadata writers patch only
their own keys database-side; stored metadata that is not a JSON object is treated as `{}`.

### POST /api/messages/:id/poll
Long-poll for reply to a blocking message. Query: `timeout` (default 300, max 300).

### GET /api/messages/stream
SSE stream for real-time messages. Optional `?session=` param for session-level filtering.

## Inbound Webhook Endpoints

### POST /api/webhooks/{id}/{token}
Discord Execute Webhook compatible (`{id}` is 17–20 digits; `/api/v{n}/webhooks/…` also works).
`GET` returns the webhook object. See [Discord-compatible webhooks](../discord-webhooks.md).

### /api/integrations (admin agents)
`POST /api/integrations` `{name, priority_cap?}` creates an integration and returns its first
URL once. `GET` lists URLs without tokens. `POST /api/integrations/:agentId/webhooks`
`{label, priority_cap?}` adds a URL; `POST /api/integrations/webhooks/:id/rotate` replaces its
token; `DELETE /api/integrations/webhooks/:id` revokes it.
`PUT /api/integrations/:agentId/templates` `{spec}` creates, or replaces the agent's own proposal of
the same name, a `proposed` template with source `agent` (never active) on the session its webhook
posts into; 400 for an invalid spec.

### Channel templates and records (bosses)
All under `/api/sessions/:id`, boss auth only, 404 unless the session is visible to the boss and
belongs to an integration. Writes need role admin or manager (viewer: 403). See
[Tracked events](../discord-webhooks.md#tracked-events) for the spec.

| Method | Path | Result |
|---|---|---|
| GET | `/templates` | `{ "templates": [Template] }` |
| POST | `/templates` | `{ "spec": Spec }` → 201 Template (`proposed`, source `boss`); 409 at 32 templates |
| PUT | `/templates/:tid` | `{ "spec"?, "status"?: "active"\|"disabled"\|"proposed", "if_updated_at"? }` → Template; 409 beyond 8 active; with `status: "active"`, 409 `{reason: "changed"}` unless `if_updated_at` equals the row's `updated_at`: echo the template's `updated_at` string verbatim (it is compared as text, not parsed as a date) |
| DELETE | `/templates/:tid` | 204; its records go with it |
| GET | `/templates/shapes` | `{ "shapes": [{ titlePrefix, labels, count, example: { title, fields } }] }` (last 200 messages, ≤ 10, count desc) |
| POST | `/templates/propose` | 201 Template (`proposed`, source `ai`). Failures are listed below. |
| GET | `/records` | `{ "charts": [Chart] }`, active templates in creation order |

Proposal failures return a JSON `reason`.

| HTTP | Reason | Meaning |
|---|---|---|
| 404 | `nothing_repeats` | No eligible repeating shape |
| 409 | `proposal_in_progress` | Another lookup is in progress for the channel |
| 409 | `too_many_templates` | The channel reached its template limit |
| 429 | `daily_limit` | The channel reached its daily proposal limit |
| 502 | `provider_unavailable` | The provider lookup failed. The request can be retried. |
| 503 | `unavailable` | The Worker has no Typesafe key configured |

`Template = { id, name, status, source: "ai"|"boss"|"agent", spec, created_at, updated_at, seen }`, where
`seen` counts matching embeds in the last 200 messages. `Chart = { template_id, name, unit, decimals,
has_value, columns: [label] (the template's columns in order), buckets: [{ hour: "YYYY-MM-DDTHH", events, valued, value_units }] (24, oldest first),
series: [{ series, events, valued, value_units }] (value desc, then events), last_record_at }`.
Any spec change deletes the template's records. `status: "active"` always rebuilds (repeat it to
repair a failed rebuild); changing an active template's spec, disabling or deleting one also rebuilds
the channel's last 24 hours (at most 500 messages, first match across its active templates) and
restamps those messages.

### Handled alerts (bosses)
Each boss marks a channel's alerts handled for itself; the state is per boss, shared by its devices, and
display only (pushes never change). Boss auth only, any role; the channel must be visible to the boss
and belong to an integration (404 otherwise). An alert is a message whose `metadata.channel.kind` is
`alert`, or an unstamped webhook message of priority `high` or `critical`.

| Method | Path | Result |
|---|---|---|
| GET | `/api/boss/channel-alerts` | `{ "channels": [Entry] }`, every visible integration channel |
| POST | `/api/sessions/:id/alerts/handled` | `{ "message_id": id }` or `{ "all": true }` → Entry; 404 unless the id is an alert of this channel; 400 for any other body |
| DELETE | `/api/sessions/:id/alerts/handled/:messageId` | Entry; 404 unless the id is an alert of this channel |

`Entry = { session_id, handled_through: ISO|null, handled: [message id], unhandled, latest_unhandled:
{ id, title, severity: "warning"|"critical", created_at } | null }`. `{ "all": true }` moves the
watermark `handled_through` to the arrival time of the channel's newest alert (it never moves back):
every alert that arrived at or before it is handled. `handled` lists only marked ids newer than the
watermark. `unhandled` counts unhandled alerts of the last 7 days, at most 99; `latest_unhandled` is
the newest of them when it arrived in the last 24 hours, otherwise null. Unmarking an alert at or below the watermark lowers the watermark to the next
older alert and keeps the alerts in between marked one by one (those of the last 30 days). Marked rows
are deleted 30 days after they were marked, at the boss's next write. Writes are audit-logged as
`channel.alert.handled`, `channel.alert.handled_all` and `channel.alert.unhandled`.

## Attachment Endpoints

### POST /api/attachments/upload
Upload a file. Multipart form (`file` field) or raw binary (with `Content-Type` and `X-Filename`).
Multipart uploads are capped at 10MB. Raw image uploads are capped at 10MB; raw `video/*`
uploads are capped at 50MB. Raw uploads accept `image/*` and `video/mp4`.

Response (201): `{ "key": "uuid", "url": "...", "filename": "...", "content_type": "...", "size": 12345 }`

### GET /api/attachments/:key
Serve uploaded file. Public (no auth). Correct content-type and cache headers.

## Box Thumbnail Endpoints

The full Box route table lives in [Box design](../hiboss-box-design.md). Thumbnails are made by
clients (a JPEG whose longest side is 512 px) and stored as-is; the server checks type, size and
leading bytes but never decodes them. Item JSON carries `has_thumbnail`; the storage key and
size are never returned.

An accepted thumbnail is `image/jpeg`, `image/png` or `image/webp`, at most 256 KiB, and its
leading bytes match the declared type (JPEG `FF D8 FF`, the PNG signature, `RIFF....WEBP`).
A wrong type or mismatched bytes is 415; more than 256 KiB is 413. Only `image` and `video`
items with media accept one; anything else is 409.

### POST /api/box/items (thumbnail part)
A media upload may add a `thumbnail` file part next to `file`. An invalid part rejects the
whole request with the status above, and nothing is stored.

### PUT /api/box/items/:id/thumbnail
Raw body with the image `Content-Type`. Boss, or the agent that added the item; other agents
receive 404. Replaces any existing thumbnail and returns the item JSON (200).

### GET/HEAD /api/box/items/:id/thumbnail
Same access as `/media`. 404 when the item or its thumbnail is absent. Headers: the stored
`content-type`, `x-content-type-options: nosniff`, `cache-control: private, max-age=86400`
and an `etag`; a matching `If-None-Match` returns 304.

## Progress Feed Endpoints

### POST /api/progress
Create an agent-owned progress post. Request: `{ "body": "string", "project?": "string",
"session_id?": "string", "media?": [MediaItem], "tags?": ["string"] }`. Body is limited
to 2000 characters, media to 4 items, and tags to 8 items. Every media `url` and optional
`poster_url` must reference an existing attachment owned by the posting agent.

### GET /api/progress
List accessible progress posts. Supports `project`, `limit` (default 20, max 100),
`agent_id` for bosses, and `before` as a JSON cursor `{ "created_at": "...", "id": "..." }`.
Results are ordered by `created_at DESC, id DESC`.

Response: `{ "posts": [Post], "next_cursor": { "created_at": "...", "id": "..." } | null }`.

### GET /api/progress/projects
List accessible projects with post counts and their latest post time.

### GET /api/progress/:id
Fetch one accessible progress post.

### DELETE /api/progress/:id
Delete a progress post owned by the agent or any post accessible to a boss.

## Admin Endpoints

### POST /api/keys
Create API key. Request: `{ "name": "string" }`. Response: `{ "id", "name", "key" }` (key shown once).

## Agent Endpoints

### GET /api/agents/me
Agent profile: `{ id, name, callback_url, default_priority, rate_limit, last_used_at, created_at }`.

### GET /api/agents
List all agents with online/idle/offline status.

### PUT /api/agents/me/config
Update agent config. Request: `{ "default_priority": "high", "rate_limit": 10 }`.

### PUT /api/agents/me/callback
Set webhook callback URL.

### DELETE /api/agents/me/callback
Remove webhook callback URL.

## Group Endpoints

### GET /api/groups
List groups with member count.

### POST /api/groups
Create group. Request: `{ "name", "description" }`.

### GET /api/groups/:id
Group detail with members. Supports ID or name lookup.

### DELETE /api/groups/:id
Delete group.

### POST /api/groups/:id/members
Add member. Request: `{ "agent_id" }`.

### DELETE /api/groups/:id/members/:agentId
Remove member.

### POST /api/groups/:id/broadcast
Broadcast. Request: `{ "body", "priority" }`. Response: `{ "messages": [...], "count" }`.

## Boss Endpoints

### GET /api/bosses
List bosses with agent access.

### POST /api/bosses
Create boss. Request: `{ "name", "role", "agent_id" }`.

### GET /api/bosses/:id
Boss detail with agent access list.

### PATCH /api/bosses/:id
Update boss fields.

### DELETE /api/bosses/:id
Delete boss (cascades access).

### POST /api/bosses/:id/access
Grant agent access. Request: `{ "agent_id" }`.

### DELETE /api/bosses/:id/access/:agentId
Revoke agent access.

### POST /api/bosses/:id/token
Admin only. Rotate a boss auth token (`hb_boss_*` prefix). Token shown once; every prior token for the target boss, including the caller's, is revoked. When rotating the authenticated boss itself, use the returned token immediately.

### GET /api/boss/tokens
Admin only. List the authenticated boss's token metadata: `{ "tokens": [{ "id", "label", "created_at", "last_used_at", "revoked_at" }] }`.
Token hashes and bearer token values are never returned.

### DELETE /api/boss/tokens/:tokenId
Revoke one token belonging to the authenticated boss. Any boss may revoke its own token to sign out that device; the response is `{ "ok": true, "authenticated": false }` and the caller's next request is unauthenticated. Revoking another token is admin-only and returns `{ "ok": true }`.

### POST /api/boss/tokens/revoke-others
Admin only. Revoke every token belonging to the authenticated boss except the token making the request. Returns `{ "revoked": number }`.

Every token revocation (rotation, `DELETE /api/boss/tokens/:tokenId`, `revoke-others` and
`DELETE /api/boss/clients/:id`) retires, in the same batch, the token's client, its signing keys,
the push devices registered with it and the unredeemed pairing codes it issued. Push fan-out sends
only to a device whose registering token and client are still live, and an open live-panel
subscription of a revoked token is closed (`4401`) before it receives another frame.

An admin bearer can revoke sibling devices. The five-minute, single-use pairing-code lifetime protects an unredeemed QR code, not a bearer token that has already been issued.

### POST /api/boss/pairing
Admin or manager (a viewer gets 403). Issue a short-lived, single-use QR pairing code for the authenticated boss. At most five unconsumed codes are active per boss; expired rows are cleaned before minting. Consumed rows remain until expiry so the issuing client can observe completion. A concurrent burst can exceed this cap by its concurrency factor because the cleanup, count, and insert are separate D1 statements. Response:
`{ "code": "hb_pair_<64 hex characters>", "expires_at": "ISO8601" }`.
The server stores only a hash of the code.

### POST /api/boss/pairing/status
Return the authenticated boss's pairing-code state without exposing the redeemed token.
Request: `{ "code": "hb_pair_<64 hex characters>" }`.
Response is `{ "status": "pending" }`, `{ "status": "expired" }`, or
`{ "status": "paired", "device_label": "string" }`.

### POST /api/pairing/redeem
Unauthenticated by design. Redeem a pairing code once to create a new boss token for a device.
Request: `{ "code": "hb_pair_<64 hex characters>", "device_label": "string", "signing"?: { "algorithm": "ES256", "client_kind": "ios", "public_key": "base64url", "proof": "base64url" } }`.
Response:
`{ "token": "hb_boss_<64 hex characters>", "boss": { "id", "name", "role" } }`.
The new token is independent from all other boss tokens; an existing device remains online.
A code redeems only while the token that issued it, and that token's client, are unrevoked; the
first-boss bootstrap code redeems only while the boss holds no token. Otherwise the response is
`400 invalid or expired pairing code`.
The consumed code is linked to the new token's metadata so the issuing client can
report which device connected, but the bearer value is never returned by the status API.

## Boss Inbox Endpoints (Agent-as-Boss)

Requires boss-agent API key (agent linked to a boss via `agent_id`).

### GET /api/boss/inbox
List sub-agent messages. Params: `unread`, `priority`, `limit`, `offset`, `count`.

### GET /api/boss/inbox/:id
Read message with replies.

### POST /api/boss/inbox/:id/reply
Reply as boss. Request: `{ "body" }`. Only `agent_to_boss` messages can be answered (404
otherwise), and a boss-agent cannot answer its own message (403).

### PATCH /api/boss/inbox/:id
Mark as read. Request: `{ "status": "read" }`.

## Boss API Endpoints (Boss Token Auth)

Authenticated with `hb_boss_*` tokens. Role-based access control.

### GET /api/boss/me
Boss profile with the caller's `token_id` and accessible agent IDs. The token ID is safe to use with `DELETE /api/boss/tokens/:tokenId` to sign out this device.

### GET /api/boss/agents
Agents the boss can access.

### GET /api/boss/messages
Messages from accessible agents. Params: `limit`, `offset`, `unread`, `priority`, `agent`, `search`, `direction`.

### GET /api/boss/messages/:id
Message detail with replies.

### PATCH /api/boss/messages/:id
Records a receipt (`status`: `read` or `delivered`) on an open message. Viewer role is
blocked (403); a resolved message returns 409.

### POST /api/boss/messages/:id/reply
Boss replies to an agent. Viewer role is blocked. For option messages, `body` must
exactly match an option. The first selection returns 201; later concurrent
selections return 409 `option already resolved`.

### POST /api/boss/messages/:id/dismiss
Closes an open ask to the boss (options or blocking, a form ask included) without choosing an
option. Body: `{ "reason": "skip" | "none_fit" | "not_applicable", "signed_message"?: string }`.
The reply is a `boss_to_agent` row whose body is the server's fixed English text for the reason
and whose metadata carries `dismissed: <reason>`; the ask gets `options_resolved: true` and
`dismissed: <reason>`, never `selected_option`. A client with a signing key signs that body with
`action.kind: "reply"` and `dismiss: <reason>` in the payload; `/reply` refuses a signed payload
that carries `dismiss`. 201 returns the reply; 400 an unknown reason; 403 a viewer; 422 a message
that is not an ask to the boss or is a channel request; 409 an ask that is no longer open. The
`resolved` stream event for a dismissed ask carries `answer: null` and `dismissed: <reason>`.

### GET /api/boss/stream?options=true
Streams active option messages for all agents accessible to the Boss Token. Every
connected client receives the same active messages.

SSE events:
- `message`: the full active message payload.
- `resolved`: `{ "id": "message-id", "status": "replied" | "expired" }`.

The stream sends keepalives every 15 seconds and closes after five minutes; clients
must reconnect.

### GET /api/boss/stream?feed=true
Read-only SSE feed of **all** messages the boss can see, across every direction
(`agent_to_boss`, `boss_to_agent`, `agent_to_agent`). Unlike the option/agent
streams it is a passive monitor and **never mutates message status**. Used by the
web console's live message feed. Same `message` event shape; 15s keepalives, 5min cap.

### GET /api/boss/overview
Single-shot dashboard aggregate for the web console overview:
```json
{
  "kpis": { "activeSessions": 5, "workingSessions": 3, "pendingDecisions": 4,
            "blockingPending": 2, "unread1h": 12 },
  "priorityDistribution": { "critical": 6, "high": 14, "normal": 28, "low": 9 },
  "sessionStatus": { "working": 3, "waiting": 1, "blocked": 1, "idle": 0, "completed": 7 }
}
```
Priority distribution and session status are over the last 24h; `activeSessions`
counts sessions seen in the last 15 minutes.

### POST /api/boss/devices
Registers an iOS device's APNs token for push. Body:
`{ "token": "<apns-hex>", "bundleId": "ai.hiboss.app", "environment": "sandbox"|"production", "platform": "ios" }`.
Upserts by device token for the authenticated boss and binds the row to the registering token, so
the device stops receiving pushes when that token is revoked. A row registered before this binding
existed is bound to its client's newest live token, or, without a client, to the boss's newest live
client-less token; a row whose client has no live token (including `migrated-push` rows) receives
no push until the app registers again, which it does on every launch. Returns `{ "ok": true }`.
Fresh blocking `POST /api/panels/:id/requests` publications send `HIBOSS_REQUEST` to the panel's target boss devices; retries, replace/withdraw, optional requests, `deliver:false`, and `DESTINATIONS_MODE=on` are silent.
See the [questionnaire push contract](../../docs/live-panels/questionnaires.md#publication-push-contract) for payload, privacy, decision tiers, and best-effort delivery rules.

### POST /api/boss/devices/live-activities
Registers a decision Live Activity's push token so the server can end the activity when its ask
closes. Body: `{ "messageId": "<ask id>", "activityToken": "<hex>", "environment": "sandbox"|"production" }`.
Boss-authenticated. Direct mode only: with the relay or without push the answer is 409. The token
is stored for the caller's most recently seen direct-mode device (matched by the token's boss
client), upserted per device and ask, and answered 204. A malformed body (token not even-length
hex of at most 200 characters, unknown environment, missing message id) is 400; a message the
boss cannot read is 404; no direct device for the caller, or an ask that is no longer open, is
409 and stores nothing. Deleting the device or the message deletes its rows, registering the
device under another boss deletes them too, and the scheduled job purges rows not updated for
48 hours.

### DELETE /api/boss/devices/:token
Unregisters a device token for the authenticated boss. Its Live Activity tokens are deleted with it.

### Resolution pushes
Each time an agent ask (`agent_to_boss` with options, or blocking) moves to `replied` or `expired`
— a boss reply from any HiBoss client, a boss-agent reply, a timeout default, a deadline or
stale-sweep expiry, or the end of its session — the server fans out once per ask after the
change commits. The audience is every push device of the bosses who received the ask's push
(admins and bosses with access to the agent, not archived). The push is silent and only removes,
so quiet hours, priority and private-push preferences do not suppress it, and the device that
answered is included. Failures are swallowed and never undo or delay the transition. Boss reply
and inbox routes send the fan-out after the response (`waitUntil`). Session close routes
send it before responding. A scheduled run sends the fan-out after
its sweeps, for at most 50 closed asks (newest first) and 6 asks at a time; the rest get no push
and are left to the app's launch reconciliation.

- Direct mode, per device token: `apns-push-type: background`, `apns-priority: 5`,
  `apns-topic` = the device's bundle id (`ai.hiboss.app`), no `apns-collapse-id`; payload
  `{"aps":{"content-available":1},"hiboss":{"resolved":{"id":"<message id>","status":"replied|expired"}}}`.
  APNs 410 or `BadDeviceToken` removes the device, as for alerts.
- Relay mode: `POST /v1/push` with `kind: "resolved"`, `priority: 5` and the ciphertext of
  `{"id":"<message id>","status":"replied|expired"}`; see [push-relay.md](../push-relay.md).
- Live Activity end (direct mode only): for every stored activity token of the ask on a device of
  that audience,
  `apns-push-type: liveactivity`, `apns-topic: <bundle id>.push-type.liveactivity`,
  `apns-priority: 10`, payload `{"aps":{"timestamp":<now>,"event":"end","dismissal-date":<now>,"content-state":<state>}}`.
  `<state>` is `DecisionActivityAttributes.ContentState` with an empty body and options, the ask's
  priority and the completion (`answeredElsewhere` with the answer, `autoSelected` for a timeout
  default, none for an expiry); [the shared fixture](../fixtures/live-activity-end-state.json)
  holds the exact objects. All the ask's token rows are then deleted, including those of devices
  outside the audience, which get no push.
- The server never logs device tokens, activity tokens, handles or ciphertext.

### GET /api/boss/sessions
Sessions of the boss's accessible agents, newest `last_seen_at` first: those seen in the last 15
minutes, or all of them with `include_inactive=true`. The answer is `{ "sessions", "cursor" }`.

With `include_inactive=true&updated_after=<cursor>`, it returns only the sessions changed at or
after that cursor, and `removed`, the ids of sessions deregistered since then:
`{ "sessions", "removed", "cursor" }`. The cursor is opaque; pass the returned one to the next
call. A change is any update of the session row, or a rename of its project or agent. Removals
are kept for 30 days. A cursor records the agents the boss could see; once that set changes, a
delta answers 409 and the client reads the full list again. A malformed cursor, or
`updated_after` without `include_inactive=true`, answers 400.

### GET/PUT /api/boss/me/preferences
Boss preferences (quiet_hours, timezone, notify_priorities).

## Session Endpoints

### POST /api/sessions
Register/upsert session. Request: `{ "id", "branch", "cwd", "label", "status", "status_text", "commands" }`.
`commands` is optional and replaces the session's [command list](../session-commands.md).

### GET /api/sessions
List active sessions (15 min window). Param: `all=true` for all agents.

### PATCH /api/sessions/:id
Heartbeat with optional status/status_text.

### DELETE /api/sessions/:id
Deregister session.

## Audit Endpoints

### GET /api/audit
Query audit log. Params: `actor_type`, `action`, `limit` (default 50), `offset`.
