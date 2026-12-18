# Message Delivery Architecture

## Delivery Layers

Messages reach the agent through four layers:

| Layer | Trigger | Scope | Latency |
|-------|---------|-------|---------|
| **SSE Daemon** | Background process, reads local file | All messages (boss + peer) | ~2s SSE + next tool call |
| **PostToolUse hook** | Every tool call | Local file drain (~4ms); spawns bg-check if TTL expired | ~4ms |
| **BgCheck** | Spawned by PostToolUse when TTL expired | Heartbeat + inbox count via HTTP (detached process) | Async |
| **MCP SSE push** | Real-time SSE background listener | All messages (terminal-visible) | Real-time* |
| **SessionStart hook** | New session start | All unread + starts daemon | Session gap |
| **Session wake** | Daemon gets a boss message addressed to an idle Claude Code or terminal Codex session | One fixed notice per idle period | ~2s |

*MCP `notifications/message` is displayed in terminal but NOT injected into agent context by Claude Code.

**With daemon** (default): SSE daemon writes messages to local file → PostToolUse drains file on every tool call → near-instant delivery into agent context. An idle Claude Code session is woken through its messaging socket, an idle terminal Codex session through the Codex app-server (see below).

**Without daemon** (fallback): PostToolUse spawns a detached `bg-check` process when TTL expires — 30s for peer messages, 5min for boss urgent. The bg-check runs HTTP calls asynchronously without blocking the hook. Results are written to a local urgent file, picked up on the next PostToolUse call.

## Waking an idle session

Claude Code exports `CLAUDE_CODE_MESSAGING_SOCKET` and `CLAUDE_CODE_MESSAGING_TOKEN` to a
session's hooks and commands. A line pair written to that socket (`{"type":"auth","token":…}`
then `{"type":"user","message":{"role":"user","content":…}}`) starts a turn in an idle session.
Mid-turn it is added to the running turn. Claude Code labels it as a message from another
session, not as user input. aid uses the same socket to report a settled task.

- **Stop keeps the daemon when the session can be woken.** Stop fires at every turn
  boundary, so it marks the session `idle` instead. A session that cannot be woken (Codex
  Desktop, an aid-dispatched agent, older Claude Code) still has its daemon stopped at Stop.
- **What wakes it.** Only a `boss_to_agent` message whose `target_session_id` is exactly this
  session: a reply to an ask carries the asking session, so an untargeted boss message or a
  peer message only goes to the spool. The first such message in an idle period consumes the
  `idle` marker; PostToolUse clears it, and the next Stop sets it again.
- **What the notice says.** Fixed fields only: the reply id, the ask id, and the command
  that reads it (`hiboss status <ask>`). The body still reaches the agent through the
  labelled PostToolUse spool. A server auto-default is named as such, never as a decision.
- **An ask's waiter spools its reply.** `hiboss ask` still returns the reply as its output,
  and also appends it to the session spool. The waiter marks the reply read within a second,
  before the stream's next poll, so without this a waiter that was detached (`&`) or
  redirected to a file would be the only one to see the answer. The hook shows each message
  id once even when both the daemon and the waiter spooled it.
- **Stop checks the spool.** A boss message spooled after the turn's last tool call was never
  shown, so Stop pushes its notice immediately. A Codex thread is still running its turn
  while the Stop hook runs, so that wake is refused as busy; the daemon's 2 s tick retries it
  once the thread is idle.
- **Socket lifecycle.** The daemon records the socket path (never the token) in
  `daemon.socket`. SessionStart replaces a daemon that holds another process's socket, as
  after a resume. The daemon exits when connecting to the socket returns `ENOENT` or
  `ECONNREFUSED`, because the Claude Code process is gone.
- **Codex.** Every plain `codex` TUI is hosted by the shared Codex app-server daemon. The
  hiboss daemon of a Codex session (`CODEX_THREAD_ID` set by the hook adapter) runs
  `codex app-server proxy`, which finds that daemon's socket, and speaks its JSON-RPC over
  WebSocket: `initialize`, `thread/read`, then `turn/start` with the notice, only when the
  status is `idle`. A `turn/start` on an active thread would steer it and cut its output off,
  so a thread read as busy is not sent one; the protocol has no conditional start, so a prompt
  the human submits between the read and the start (milliseconds) can still be steered. A thread the daemon does not hold (`notLoaded`) is a
  Desktop or exec session: Stop stops its daemon as before. A daemon that saw its thread held
  exits once it is no longer, as the TUI has closed. `daemon.socket` records
  `codex-thread:<id>`. A Claude Code session started from a Codex shell inherits the thread id
  but never targets it, and the Codex hook adapter strips inherited Claude Code variables. The app-server socket has no token, so the notice is the same fixed
  text as for Claude Code. The protocol is marked experimental in Codex.
- **Reconnects.** The server ends each stream after five minutes, and a new stream carries
  only messages created after it opens. A clean end therefore reconnects after 250 ms. Only
  a failed connect backs off from 5 s up to 60 s.
- **Cost.** An idle session now keeps its stream open, and the stream polls D1 every 2 s:
  about 43k polls a day for each open Claude Code or terminal Codex session, idle or not.
  A Codex Stop also runs one bounded (5 s) `thread/read` through the proxy, and a wake
  refused as busy is retried on the 2 s tick, each retry starting one proxy process.

## Key Design Decisions

- MCP `notifications/message` is filtered by Claude Code — displayed in terminal for human but NOT injected into agent context. Server→client push via MCP is not viable for agent notification.
- All boss→agent notification must go through hooks (stdout injection as `<system-reminder>`) or tool call responses.
- SessionStart plain stdout enters agent context. PostToolUse plain stdout only enters the
  transcript; model-visible text must be JSON in `hookSpecificOutput.additionalContext` with
  `hookSpecificOutput.hookEventName` set to `PostToolUse`. An idle PostToolUse emits nothing.
  The Codex adapter passes PostToolUse JSON through unchanged; MCP notifications do not enter context.
- hiboss core users are Claude Code main agents orchestrating via aid CLI.
- Sub-agents (codex, gemini, etc.) report to main agent via aid, not hiboss.

## Boss delivery

Bosses receive messages and reply in HiBoss for iOS, macOS or the web console.
Notification priorities and quiet hours govern push delivery. Each message push records one
`push_outcomes` row per boss device (environment, transport, accepted or the provider's reason,
whether the token was removed); `hiboss status` shows them, and rows older than 30 days are
swept by cron. A token APNs rejects as `BadDeviceToken`, `TopicDisallowed` or 410 is removed;
the live app registers its token again on launch.

## Reactions

Agents set reaction emojis via `hiboss react <id> <emoji>`. Boss reactions come through the boss API.
The macOS and iOS clients show reactions as emoji chips. Conventions:
- 👀 → message seen
- 🔨 → working on it
- ✅ → done/replied

## Boss Option Fan-Out

`GET /api/boss/stream?options=true` is intentionally different from a work queue.
Each connected macOS or API client receives the same active option messages. The
server tracks delivery independently inside each SSE connection and does not mark
an option as owned by a client.

When a client replies with an exact option value, an atomic status update chooses
the first winner. Other clients receive a `resolved` SSE event and withdraw their
local UI. Expiry produces the same withdrawal behavior with status `expired`.
