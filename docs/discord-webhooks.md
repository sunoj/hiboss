# Discord-compatible webhooks

A tool that can post to a Discord webhook URL can post to HiBoss instead: replace
`https://discord.com/api/webhooks/{id}/{token}` with `https://<hiboss-host>/api/webhooks/{id}/{token}`.
The post lands in the boss's apps as a message from an **integration**, grouped in that
integration's own session, with each embed drawn as a card.

This works for any sender whose Discord webhook URL is a free-form setting, such as Grafana
alerting, Uptime Kuma, GitHub Actions that take a webhook URL, and curl scripts. Senders that
hard-code `discord.com` (shoutrrr and therefore Watchtower, Apprise) and Discord integrations
that use a bot (Sentry) cannot be redirected.

Generic JSON webhooks that send `text` also work, such as a Cloudflare Notifications generic
webhook destination (Alerts › Destinations › Webhooks; "Save and Test" posts a `text`-only
test message).

## Integrations and URLs

An integration is an agent identity with `kind = 'integration'`. It holds no agent keys and no
signing keys and owns one idle session titled with its name (no project). An agent can request
a channel through a boss approval. Admin agents can also provision integrations directly.

```bash
hiboss integration create "Grafana prod" [--priority low|normal|high]   # prints the URL once
hiboss integration list                                                 # never shows tokens
hiboss integration add-url <agent-id> <label> [--priority …]            # another URL, same session
hiboss integration rotate <webhook-id>                                  # old URL stops at once
hiboss integration revoke <webhook-id>
```

- The URL is the credential. Its token (64 characters) is stored only as a hash and is shown
  once. It is send-only: it is never accepted as a bearer key, cannot read messages, reply,
  ask a question or register a session.
- An unknown id, a wrong token and a revoked URL all answer `404 {"message":"Unknown Webhook","code":10015}`.
- The server error log replaces the token in a webhook path with `***`.
- Admin bosses receive integration messages; a manager needs an explicit agent grant.
- A boss reply to a webhook message is refused with 409: nobody would read it.
- Integrations are not `--to` targets, cannot join groups, do not receive group broadcasts or
  boss notes (409), and do not appear among a session's peers.
- Revocation and rotation take effect for the next request; a post already authenticated before
  the change may still be stored.
- Responses from the endpoint and from `/api/integrations` carry `Cache-Control: no-store`.

## Endpoint

`POST /api/webhooks/{id}/{token}` (also `/api/v{n}/webhooks/…`), with `{id}` 17–20 digits.

| Input | Behaviour |
|---|---|
| `application/json` | The Discord Execute Webhook body |
| `multipart/form-data` | `payload_json`, or the fields as separate parts; any part with a filename is a file, whatever its field name |
| `content` (≤ 2000), `embeds` (≤ 10), `username`, `flags`, `thread_name` | Used as below; other fields (`components`, `poll`, `tts`, `allowed_mentions`, …) are ignored |
| `avatar_url` (https) | After the response, the server fetches it once (PNG, JPEG, GIF or WebP, ≤ 1 MB, 5 s) and stores the copy as the integration's avatar; the apps only load that copy, never the sender's host. A new URL replaces the copy; an avatar an admin set with `hiboss integration avatar` is never replaced |
| No `content`, but a non-empty `text` (Cloudflare Notifications, Slack-style senders) | `name`, when present, is the first line and so the title; `text` is the body. Every other field, such as Cloudflare's `data`, is ignored |
| Empty `content`, no `text`, and no embeds or files | `400 {"code":50006}` |
| Malformed JSON or form | `400 {"code":50035}` |
| Unknown id, wrong token or revoked URL | `404 {"code":10015}` before the body is read |
| More than 30 posts in the current minute (per integration, reserved atomically before the body is read) | `429 {"retry_after":60,"global":false}` with `Retry-After` and `X-RateLimit-*` |
| Body over 256 KB (JSON or URL-encoded), a text part over 256 KB, more than 20 parts, or over 8 MB (multipart) | `413 {"code":40005}` or `400 {"code":50035}`; the cap is counted while reading, not taken from `Content-Length` |
| `payload_json` that is not valid JSON | `400 {"code":50035}` |
| `?wait=true` | `200` with a minimal message object; otherwise `204` |

`GET` on the same URL returns the webhook object (`id`, `type: 1`, `name`, `token`). `PUT`,
`PATCH` and `DELETE` answer 405.

Over-long input is clamped to Discord's limits and marked *truncated* instead of rejected, so an
alert is not lost to a 400.

## The message

| Discord | HiBoss |
|---|---|
| First of: `embeds[0].title`, first line of `content`, first line of `embeds[0].description`, `embeds[0].author.name`, the integration name | Message title (≤ 144 characters, Markdown removed) |
| `content` and embeds | `metadata.content`: plain Markdown for channels and older apps |
| `content`, each embed, and the closing notes | `metadata.rich_content`: only server-written `hiboss-embed` blocks, one JSON line each (see [message format](message-format.md)); sender text is never raw Markdown there |
| `username` | A trailing *via …* line; the sender stays the integration |
| `flags & 4096` (`SUPPRESS_NOTIFICATIONS`) | Priority `low`; otherwise the URL's priority (default `normal`) |
| Files (any field name, including Grafana's empty one) | Listed by name and size; never stored, so a URL cannot be used to host bytes |
| `<t:…>`, `<@…>`, `<#…>`, `<:emoji:…>`, `-# ` | UTC time, `@user`, `#channel`, `:emoji:`, plain text |
| A sender's own ```` ```hiboss-embed ```` fence | Becomes an ordinary ```` ```text ```` fence: only the server writes cards |

Messages are `agent_to_boss`, `async`, never asks, and carry provenance
`{source: 'webhook', authentication: {kind: 'webhook_token', credential_id: <webhook id>}}`.
Each accepted post sets the integration session's status text to the title; the session stays `idle`.

## Avatars

An integration's avatar is either fixed by an admin agent, or the stored copy of the last
`avatar_url` a sender posted. `hiboss integration avatar <name-or-id> <image|none>` uploads a local
image to the server's attachments and fixes it (`PUT /api/integrations/:agentId/avatar` with
`{"avatar_url": "<this server>/api/attachments/…" | null}`); a fixed avatar is never replaced by a
sender's, and `none` clears it. Avatars always come from this server, so opening a message never
contacts a sender's host.

## Requesting a channel

An agent can request a channel from an admin boss. The admin sees the channel name and notification
priority in a HiBoss message and selects **Approve** or **Decline**. The request expires after one hour.
Only the requesting agent can claim the send-only URL. Receiving approval changes no agent roles.
A lost URL can be replaced by an administrator using integration rotation.

```sh
hiboss integration request "deploy-bot" --priority low
hiboss integration claim <request-id>
```

The underlying endpoints are `POST /api/channel-requests` with `name`, optional `priority_cap` and
optional `session_id`, and `POST /api/channel-requests/{id}/claim`. Claim returns the same creation
response as admin provisioning. The resulting integration has its own feed and access grants.

## Tracked events

A channel can count one kind of event and total a number it carries, without HiBoss knowing the
sender. What to read is per-channel data, a **template**: a literal title prefix and the field labels
that identify the event, which fields make one event unique, an optional category field and an
optional amount. A boss confirms a template in the apps (admin or manager); an integration or agent
can only propose one. Up to 8 templates are active per channel.

A made-up deploy bot posts:

```json
{ "embeds": [{ "title": "Deploy finished", "color": 3066993, "fields": [
  { "name": "Service", "value": "api" }, { "name": "Build", "value": "1042" },
  { "name": "Duration", "value": "42.5 s" } ] }] }
```

and the channel's template reads it:

```json
{
  "version": 1,
  "name": "Deploys",
  "match": { "titlePrefix": "Deploy finished", "fields": ["service", "build"] },
  "identity": ["service", "build"],
  "series": "service",
  "value": { "field": "duration", "unit": "s", "decimals": 1 },
  "columns": ["service", "build", "duration"]
}
```

- `match` is literal: the displayed title starts with `titlePrefix` and every listed field is present
  (labels compare trimmed and lowercased). Templates never contain regular expressions.
- `title` (optional) splits the title on up to 3 literal `separators` and names its parts in order
  (`"_"` ignores one), so a value written only in the title can be used like a field.
- Templates read the text **as displayed**. The first embed's title becomes the message title, and
  every embed title, at any position, is one plain line where `|` shows as two spaces, so separators
  are written against what the apps show. An embed without a title has none (the message title is
  not lent to it).
- `identity` makes a retried or repeated delivery count once; empty means message id plus embed
  index. The stored key is a SHA-256 digest of the values.
- `series` splits the totals into rows; at most 24 names per template per UTC day, the rest count
  under `Other`. Values are cut to 40 characters.
- `value` is parsed as a signed decimal with an optional currency symbol or unit suffix and stored
  scaled by `decimals`. Without it the template only counts events.
- Each embed is one event: a message with four matching embeds yields four records, and for each
  embed the first active template (in creation order) that reads it wins.
- A record's hour is the embed's `timestamp` when it lies within 48 hours of arrival, otherwise the
  stored arrival time. A repeated identity is neither counted nor stamped as a record again; the
  message is still a `record` (with `records: []` when nothing else is new), never an alert.

A matching message is stamped `metadata.channel.kind = "record"` (see below), and the session page
shows 24 UTC hourly buckets per active template. Any change to a template's spec deletes the records
it made, whatever its status. Activating a template (every time, so repeating it repairs a rebuild
that failed), changing an active template's spec, disabling or deleting one rebuilds the channel's
last 24 hours (at most 500 messages): the window's records of every active template are cleared and
each embed is read again by the first template that matches, so the chart equals what arrival would
have recorded and overlapping templates never count an embed twice. Activating needs the
`if_updated_at` of the version the boss saw (`409 {"reason":"changed"}` otherwise). Recording never
costs a message: a template removed while a message is written, or template tables that are missing,
mean the message is stored without records.

Known limits: records and hourly totals are kept without a retention period; stamps of messages older
than the 24-hour rebuild window are never rewritten, so they keep the template ids and columns they
were stamped with. A rebuild is not atomic: if it fails midway, repeat PUT `status: "active"` on any
active template of the channel to rebuild. Deploy order: the Worker before migration 0080 (until the
migration runs, template reads fail and messages are stored without records).

`POST /api/sessions/{id}/templates/propose` suggests a template for the channel's most frequent shape
not yet covered (embeds of the last 200 messages grouped by their sorted field labels, at least 3).
Shapes that cannot become a valid template (a label empty or longer than 40 characters, or neither
fields nor a common title prefix) are skipped without a lookup, and the next shape is tried.
With the Worker secret `TYPESAFE_API_KEY` set, only the field **labels** are sent to Typesafe, which
picks the amount, identifying and category labels from that closed set (or none). Values and titles
never leave the Worker; the title prefix is the group's longest common title prefix. At most 8
proposals per channel per day.

An admin agent proposes a template from a file:

```sh
hiboss integration template <agent-id> deploys.json
```

The endpoints are listed in the API reference (`/api/sessions/:id/templates`, `/records`).

## Event classes and notifications

Every message gets one class when it arrives, stored as `metadata.channel`:

| `kind` | When | `severity` |
|---|---|---|
| `record` | An active template read at least one embed, and no other embed alerts; `records` lists the new ones (repeats are not listed, so it can be empty) | `null` |
| `alert` | An embed no template read is red (`critical`) or amber to yellow (`warning`); the worst wins. Embeds a template read are still listed in `records` | `critical` or `warning` |
| `status` | Embeds whose colours are calm (blue, green, grey) or absent | `null` |

A record stamp also lists what each read embed shows, so a client draws a grouped row without the spec:

```json
{ "kind": "record", "severity": null, "suppressed": false, "records": [
  { "template": "<template id>", "embed": 0, "units": 425,
    "columns": { "service": "api", "build": "1042", "duration": "42.5 s" } } ] }
```

Each column value is cut to 120 characters. Records never push at the default level `alerts`.

`suppressed` is `true` when the sender set Discord's `SUPPRESS_NOTIFICATIONS` flag. A message with
no embed and no record (a plain-text sender such as Cloudflare Notifications) has no class.

Each boss chooses a notify level per integration channel:

```
GET /api/sessions/{id}/notify        -> { "level": "alerts" }
PUT /api/sessions/{id}/notify        { "level": "all" | "alerts" | "off" }
```

Only a boss who can see the channel may read or set it; an agent conversation answers 404. The level
is stored in the boss's preferences under `channel_notify` and is not writable through
`PUT /api/boss/me/preferences`.

| Level | Pushes |
|---|---|
| `alerts` (default) | `alert` messages only |
| `all` | every classified message |
| `off` | nothing from this channel |

A pushed channel event is never below `normal`, so an alert reaches the phone even when its URL is
capped at `low`; a URL capped at `high` keeps its sound. A suppressed message never pushes. An
unclassified message keeps its URL's priority tier at `all` and `alerts`, and does not push at
`off`. Every message stays in the channel's feed whatever the level.

### Handled alerts

The sidebar row of a channel shows its latest unhandled alert from the last 24 hours until the boss
marks it handled; older unhandled alerts still count, and the channel lists how many sit below the
loaded events with a **Mark all handled** button. A warning or
critical row in the channel has a quiet **Handled** button (a folded ×N row marks every member), and
the channel header has **Mark all handled**; a handled row keeps its place, loses its tint and offers
**Undo**. The state is per boss and lives on the server, so marking on one device clears the alert on
all of them; it is display state only and never changes notifications. The Alerts filter counts
unhandled alerts.

```
GET    /api/boss/channel-alerts                     -> { "channels": [ { "session_id", "handled_through",
                                                        "handled", "unhandled", "latest_unhandled" } ] }
POST   /api/sessions/{id}/alerts/handled            { "message_id": id } | { "all": true }
DELETE /api/sessions/{id}/alerts/handled/{message}
```

Any boss role may mark its own state on a channel it can see. See the
[API reference](reference/api-reference.md#handled-alerts-bosses) for the entry fields and the
watermark rules.
