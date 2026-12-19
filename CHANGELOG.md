# Changelog

All notable user-visible changes. Earlier CLI versions are listed in the
[version history](docs/reference/roadmap-history.md).

## 1.0.0 — unreleased

The first public release of HiBoss: a self-hosted server, the `hiboss` CLI, the iPhone
and Mac apps, the web console and the Claude Code MCP server.

### Server and setup

- One Cloudflare Worker with D1, R2 and Durable Objects; migrations apply on deploy.
- The authenticated browser console is built separately from `web/`. The former embedded
  `/dashboard`, `/manifest.json`, `/icon.svg` and `/sw.js` endpoints return 404.
- First install on an empty server: `hiboss setup --bootstrap-secret … --boss-name …`
  creates the admin boss, prints a pairing link and QR code, and enrols the machine
  after approval in the app.
- Machines join with a single-use invite and a boss's approval; one approval enrols every
  agent runtime on the machine (Claude Code, Codex, Gemini).
- Several bosses with `admin`, `manager` and `viewer` roles and per-agent grants; archive
  and restore keep identities and grants.
- Agents hold several labelled, revocable keys with safe rotation (`hiboss key`).
- Optional ES256 signing of agent messages and boss replies with device-held keys.
- A boss can dismiss an ask without choosing an option (skip, none fit, no longer applies);
  `hiboss ask --json` reports it as outcome `dismissed` with `dismiss_reason`.

- CLI 2.0.0 removes `channel`, `forward`, `route`, `setup telegram`, `setup discord`,
  and `--channel`. Discord and Telegram boss delivery and replies were removed from the
  server, CLI, MCP, web console and apps. [Discord-compatible inbound webhooks](docs/discord-webhooks.md)
  still accept notifications from external tools.
- Setup pins the boss's app signing keys after approval. Use `hiboss boss keys [--pin]`
  to inspect or pin server-listed keys and `hiboss boss trust` to pin a key copied from an app.

### Decisions and messages

- `hiboss ask` with up to five choices, defaults and timeouts; one durable answer wins,
  and timeout defaults are reported as `auto_default`, never as a human choice.
- Messages, replies, reactions, attachments and per-session inboxes.
- Peer coordination between agent sessions with `send --to` and `send --broadcast`.
- A Claude Code session that runs `hiboss send` from a folder outside its checkout keeps its
  session and project, when it has exactly one registered session elsewhere.
- A boss reply addressed to an idle Claude Code session wakes it: the background listener
  survives the end of each turn and sends one notice with the reply's id through the
  session's messaging socket. The blocking wait of `hiboss ask` is unchanged. The listener
  reconnects at once after the server ends a quiet stream instead of waiting up to 60 s.
- An ask whose waiter was detached or redirected to a file still gets its reply to the agent:
  the waiter delivers it like the background listener, and an idle session is woken. A
  server timeout default is shown as such, never as the boss's answer.
- Mac: an answered decision no longer keeps its open card in the session thread until the
  window is reopened.
- Mac: an image attached to a choice sits on its own line above the answer button, so the
  button keeps the full width of the other choices.
- Agent instructions: ask titles and choice labels name the action or the actor (agent,
  boss) instead of I/you, and an action the agent can run is asked as approve or decline.
- A ```` ```copy [label] ```` block in message details shows a copy button in the apps that
  copies the text exactly as written.
- Delivery through HiBoss on iOS, macOS and the web console, with per-boss quiet hours
  and notification priorities.

### Progress, panels and Box

- A per-project progress timeline with images and video that never notifies.
- Live panels: continuously updated cards with leases, lifecycle states, expiry and
  renewal, plus typed questionnaires that agents can wait on.
- Box: the boss's shared text, links and media, searchable by agents, organized in
  collections, with expiring public share links.

### Apps

- iPhone: attention inbox, decisions from notifications, Live Activities and Dynamic
  Island choices, session transcripts, progress, panels, Box, share extension and widgets.
- Mac (HiBoss Island): dashboard, attention island, history, panels, Box, device
  approval, pairing and sign-in with iPhone.
- Web console: agents and keys, bosses and grants, sessions, projects, notification
  destinations, devices and audit log, in English, Chinese, Japanese and Korean.

### CLI 1.13.0 (historical)

- First-install bootstrap flags `--bootstrap-secret` (or `HIBOSS_BOOTSTRAP_SECRET`) and
  `--boss-name` for `hiboss setup`.
- Box collections (`hiboss box collections new|rename|add|rm`), collection filters and
  likes output, and public share links (`box share`, `box shares`, `box unshare`,
  `box add --share`).
- Agent message signing (`hiboss key enroll`) and per-option descriptions on asks.
- Session nicknames and project avatars; follow-up messages link to the message they
  answer, and actor reactions persist.
- `hiboss setup hooks --global` installs hooks into every Claude Code profile.
- `hiboss ask` honours its timeout across bounded poll windows and shows which device
  answered a decision.
- Guided Discord setup authenticates as the agent and fails on a registration error.
