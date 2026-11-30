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
hiboss integration request "PCSX Filler" --priority low
hiboss integration claim <request-id>
```

The underlying endpoints are `POST /api/channel-requests` with `name`, optional `priority_cap` and
optional `session_id`, and `POST /api/channel-requests/{id}/claim`. Claim returns the same creation
response as admin provisioning. The resulting integration has its own feed and access grants.

## Fill charts

The session page shows 24 UTC hourly buckets above the messages for incoming order fills.
The cumulative line sums the reported net of priced fills. Counts include unpriced fills.
Provider totals use USD to four decimal places. Each chain, transaction and order tuple contributes
once per session, including when a sender retries or posts several embeds in a single message.
The timestamp comes from the embed or, if absent, from receipt. Aggregation begins with ingestion on
a chart-enabled server. Old messages remain available in their sessions.

The built-in reader recognizes the PCSX successful-fill heading, tx, order, provider and net fields.
It requires a USD net matching the signed value repeated in the heading. Missing prices remain gaps
in price coverage. A Worker secret named `TYPESAFE_API_KEY` enables mapping alternative field labels
on this layout. Only the field names are submitted. A Choice result must identify a numeric source
field whose USD value independently matches the heading. New fills with the same mapping reuse it.
Unexpected titles, ambiguous identities and truncated inputs remain accessible as messages.

`GET /api/sessions/{id}/fill-chart` also returns `last_fill_at`: the UTC hour of the channel's latest
fill ever (`YYYY-MM-DDTHH:00:00Z`), or `null` for a channel that has never had one. The apps use it to
say how long a quiet channel has been quiet, and to leave the chart out for senders that never fill.

## Event classes and notifications

Every message gets one class when it arrives, stored as `metadata.channel`:

| `kind` | When | `severity` |
|---|---|---|
| `fill` | The fill reader took at least one fill from the message | `null` |
| `alert` | An embed colour is red (`critical`) or amber to yellow (`warning`); the worst embed wins | `critical` or `warning` |
| `status` | Embeds whose colours are calm (blue, green, grey) or absent | `null` |

`suppressed` is `true` when the sender set Discord's `SUPPRESS_NOTIFICATIONS` flag. A message with
no embed and no fill (a plain-text sender such as Cloudflare Notifications) has no class.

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
