# hiboss CLI Reference

## Setup
```bash
hiboss setup --server https://hiboss-server.<user>.workers.dev --invite <invite>  # approve the printed code
hiboss setup --profile claude --profile codex --label laptop  # one grouped approval
hiboss setup --no-hooks             # enroll without hooks or global instruction edits
hiboss setup --check                # GET /api/agents/me for each configured profile
hiboss device invite                # mint an Add a machine invite using the active profile
hiboss setup hooks                  # configure Claude Code hooks (project)
hiboss setup hooks --global         # configure every discovered Claude Code profile
hiboss setup hooks --config-dir ~/.claude-m  # target one profile
hiboss setup agents                 # refresh global Codex and Claude guidance
hiboss setup hooks --global --remove # remove hiboss hooks from all discovered profiles
hiboss whoami --json                # offline resolved identity, masked key
```

Setup pins the boss’s app signing keys after approval. See [boss key pinning](../boss-key-pinning.md).

Global Claude hook setup covers `$CLAUDE_CONFIG_DIR`, `~/.claude`, and each
`~/.claude-*` directory containing `projects/`. It reports one
result per directory; `--config-dir <path>` limits setup or removal to that profile.
Backup settings files and directories without profile markers are left alone.
`setup hooks` (Claude or `--runtime codex`) adds the HiBoss guidance block to `CLAUDE.md` or
`AGENTS.md` only when the file has none. An existing, well-formed block keeps its text; for Codex,
a missing `HIBOSS_PROFILE=codex` line is added to it. Damaged markers are reported as an error.
`hiboss setup agents` and first-time setup refresh the block in full.
`hiboss doctor` lists hook coverage and repair commands; a missing current profile
fails the hook check only inside Claude Code. Other doctor health checks still apply.
Inside Claude Code, `send`, `ask`, and `progress post` warn once per process when no
session is registered, then continue sending. The warning names the profile and its
repair command because messages will appear as direct messages.

## Session notes (留言)

```bash
hiboss note read          # print pending notes for the current session, then mark read
hiboss note read --json   # same acknowledgement, JSON { "notes": [...] }
hiboss note list          # pending notes, no acknowledgement
hiboss note list --all    # include read notes
hiboss note list --json   # JSON output without acknowledgement
hiboss note reply <note-id> "Checked the output."
hiboss note reply <note-id> "Detailed response" --content-file response.md
```

Replies use the current session and the same signed send client as `hiboss send`,
printing the server message ID. Text is a title (max 144 Unicode characters);
`--content-file` supplies full UTF-8 Markdown details. Read/list show each reply and
end each note with `Reply: hiboss note reply <note-id> "<text>"`; JSON includes `replies`.
Notes show boss name, time, full body and local image paths. Both commands download
images into `<cache>/hiboss/notes/<note_id>/<index>.<ext>` (0700 directories, 0600
files), reusing complete files. JSON adds `images[].path`. Download failures print
per-image errors; read acknowledges a note only if all its images downloaded.
Hook announcements include both note and image counts. Empty text output says no pending notes;
JSON returns an empty array. When the hook prints `BOSS NOTE (留言)`, run
`hiboss note read`. PostToolUse reads private local state only; the detached
background check polls at a 15-second TTL. Unread notes repeat at most every five
minutes, while new IDs may announce sooner. See [session notes](../session-notes.md).

## Send (async)
```bash
hiboss send "Deployment complete."
hiboss send --priority high "Build failed, need help."
hiboss send --file-url "https://example.com/screenshot.png" "See attached"
hiboss send --type task_update "Build v2.1 deployed"
hiboss send --file ./screenshot.png "See attached"
hiboss send --to worker-1 "Implement OAuth2 login"                    # agent-to-agent
hiboss send --to worker-1 --task "Implement OAuth2" --files src/auth/ # with context
hiboss send --to smart-router "..."        # project name: resolves to its one live session
hiboss send --to smart-router/main "..."   # exact label: wins outright even if several share it
hiboss send --to otter-2 "..."            # exact nickname within the sender's project
hiboss send --to aefb4ffd "..."            # session id prefix
hiboss send --to smart-router --wait-ack "..."  # block until it leaves 'sent', then report
hiboss send --content "sim reverted @block 21M" "Retry at 2x gas?"    # --content = notification subtitle
hiboss send --summary "build status" "Full private-safe body here"    # --summary shown in private-mode pushes
```

`hiboss ss` shows `label · nickname`. The CLI picks and saves a stable lowercase
island or nature word; the server suffixes collisions with `-2`, `-3`, … among
non-completed sessions seen within 24 hours in the same project. Existing sessions
gain a nickname on the next CLI registration or heartbeat. `--to` tries an exact
label first, then an exact nickname in the registered sender's project, then the
agent name/id and session label/id prefix rules. The `sent -> <target>` receipt
names the resolved nickname, falling back to the label when unset.

## Ask (blocking, waits for reply)
```bash
hiboss ask "Option A or B for the migration?"
hiboss ask --timeout 60 "Quick question: proceed with deploy?"
hiboss ask --option "A" --option "B" --option "C" "Pick one:\n1. A\n2. B\n3. C"
hiboss ask --json --option "Ship" --option "Wait" --default "Wait" "Deploy now?"
hiboss ask --action "Approve=aid merge t-123" --action "Reject=echo rejected" "Deploy?"
hiboss ask --to reviewer "Review feat/oauth branch"
hiboss ask --content "payments · retry policy" --option "Approve" --option "Reject" "Retry?"  # subtitle context
hiboss ask --option "Shorter copy" --option-image "Shorter copy=./after.png" --option "Keep current" --option-image "Keep current=./before.png" "Choose A or B"
```

`--content <TEXT>` adds a context line rendered as the boss notification subtitle
(under the project/title). `--summary <TEXT>` is a short non-sensitive summary shown
in private-mode pushes (where the body is withheld from Apple's servers).

`--option` and `--action` are singular repeatable flags. The removed plural flags
must not be used, and choices must not be joined with commas.

A title and its choice labels name the action ("Upload", "Not now") or the actor
("agent", "boss"), never first or second person: the boss clicks the label, so "I" and
"you" would name different parties in the title and in the choices. When the agent can
run the action itself, the choices are approve or decline; a choice for the boss to run
a command is offered only when the agent cannot run it.

`--default <LABEL>` marks one option/action label as the default. It is flagged in
the boss UI, and if the ask times out with no reply the server auto-selects it and
returns it with `auto_default: true`. This is not a human reply or execution
authorization. A shorter local polling timeout can instead return an unconfirmed
local fallback; it does not prove that the server has selected that answer.

`--json` emits one result object on stdout: `message_id`, `reply_id`, `outcome`,
`body`, and `action`. Outcomes are `reply`, `auto_default`, `dismissed`, `local_default`, or
`timeout`. Automatic and local defaults and dismissals always have a null action. `dismissed`
means the boss closed the ask without choosing any option; `dismiss_reason` is `skip`,
`none_fit` or `not_applicable`. A `reply`
indicates an actual returned message, not proof of human approval; inspect its
provenance and the applicable authorization context. Plain-text defaults include
an explicit outcome marker. Action commands are displayed, never executed by
`ask`. Existing scripts that compare raw default-answer text must adopt the JSON
outcome contract. `hiboss status <id>` recovers an ask later and labels each reply `reply`,
`auto_default`, `dismissed` or `not_an_answer` by the same rule. See [ask outcomes](../../docs/ask-outcomes.md).

`--option-image LABEL=PATH_OR_URL` attaches an image to a choice so the boss can
compare two renderings ("A or B?"). It is repeatable (at most 5), splits at the
first `=`, and the label must match a `--option`/`--action` label — a mismatch fails
before any upload. A local path is uploaded; an `http(s)` URL is passed through
untouched. It combines with `--file` (message-level context image). Each upload
prints `attached: <label> -> <url>` to stderr.

A local image given to `send --file`, `ask --file` or `--option-image` also gets a display
copy: a JPEG whose longest side is at most 1280 px (never enlarged), quality 0.7 with one retry
at 0.5, at most 400 KiB. It is rendered with `sips`, or `ffmpeg` when `sips` is unavailable,
uploaded beside the original and sent as `metadata.file_thumbnail_url` or the option's
`thumbnail_url`. When neither tool works or the copy is too large, the message is sent with the
original only; `--verbose` says why. Non-image files and `http(s)` URLs get no thumbnail.

`--option-description LABEL=TEXT` adds a plain-text description to an offered
`--option` or `--action` label. Repeat it for each described option. The first `=`
separates the label and text; both are trimmed. Text must contain 1–200 characters,
and labels must be unique. Invalid descriptions fail before any upload. Descriptions
are stored in message metadata.

Catalog v2 form asks are blocking. Use `--rank` for 2–20 choices (optional
`--top K`), `--review` for 1–50 items with 2–4 `--verdict` values (optional
`--layout checklist|grid`), or `--form FILE.json` to supply the complete form
object. A trailing `!` on a verdict label requires a note. Form flags are
incompatible with `--option`, `--action`, `--option-image`,
`--option-description`, and `--default`.

```bash
hiboss ask "Rank fixes" --rank 'sync=Fix sync::Flaky on CI' --rank 'docs=Update docs' --top 1
hiboss ask "Review checks" --review 'sync=Sync verified' --verdict 'yes=Confirmed' --verdict 'no=Cannot confirm!'
```

Form replies include `answers` alongside `body` in `--json` output. Plain output
prints the body followed by `answers:` and compact JSON. Use the structured
value as input. Execution authorization requires a separate decision.

## Inbox
```bash
hiboss inbox                              # unread messages (boss + agent)
hiboss inbox --all                        # all messages
hiboss inbox --limit 5                    # last 5
hiboss inbox --priority critical,high     # urgent only
hiboss inbox --priority critical --count  # count of urgent unread
hiboss inbox --from lead-agent            # from specific agent
hiboss inbox --search "keyword"           # full-text search
```

## Read / Reply / React
```bash
hiboss read <msg-id>
hiboss read <id> --reactions
hiboss reply <msg-id> "Done, deployed to staging."
hiboss reply <msg-id> --status accepted "Starting now"
hiboss reply <msg-id> --status completed "Done. PR ready."
hiboss reply <msg-id> --status blocked "Need DB schema decision"
hiboss react <msg-id> "👀"
hiboss status <msg-id>
```

`status` also lists each boss device the server tried to alert for the message: `accepted` by
the push provider, or `failed: <reason>` (with `device removed` when the token was retired).
"Push: none recorded" covers a message that alerted no device, and messages sent before push
outcomes were stored. `--json` carries the same list as `push`. Outcomes are kept 30 days.

## Box Share Links
```bash
hiboss box share <item-id> [--ttl 12h|7d|<seconds>] [--json]  # URL on stdout, expiry on stderr; 1h..30d, default 7d
hiboss box add <content> --share [--ttl 2d]   # adds, then prints `share: <url>` last; share failure exits non-zero, item kept
hiboss box shares <item-id> [--json]           # id, created, expires, views, active (no tokens)
hiboss box unshare <share-id>                  # revoke; anyone with the link can view until expiry or revocation
```

## Agent Config
```bash
hiboss agent config                          # view config
hiboss agent config --default-priority high
hiboss agent config --rate-limit 10          # msg/min
hiboss agent config --rate-limit 0           # disable
hiboss agent config --role orchestrator
```

## Agent Groups
```bash
hiboss group list
hiboss group create dev-team --description "Development agents"
hiboss group show dev-team
hiboss group add-member <group-id> <agent-id>
hiboss group remove-member <group-id> <agent-id>
hiboss group broadcast <group-id> "Stop all work" --priority high
hiboss group delete <group-id>
```

## Webhook Integrations
Admin agents only. A URL accepts Discord Execute Webhook posts; see
[Discord-compatible webhooks](../discord-webhooks.md).
```bash
hiboss integration create "Grafana prod" --priority normal   # prints the URL once, on stdout
hiboss integration list
hiboss integration add-url <agent-id> staging
hiboss integration rotate <webhook-id>
hiboss integration revoke <webhook-id>
hiboss integration avatar <name-or-agent-id> <image|none>  # fixed integration avatar (a local image is uploaded first); none clears it
hiboss integration template <agent-id> <spec.json>  # propose a channel template (the boss confirms it in the apps)
```

## Boss Management
```bash
hiboss boss list
hiboss boss show <boss-id>
hiboss boss keys [--pin]
hiboss boss trust <key-text>
hiboss boss grant <boss-id> <agent-id>
hiboss boss revoke <boss-id> <agent-id>
hiboss boss remove <boss-id>
```

## Agent-as-Boss
```bash
hiboss boss update <boss-id> --agent-id <agent-id>
hiboss boss inbox
hiboss boss inbox --priority critical,high
hiboss boss inbox --count
hiboss boss reply <msg-id> "Your reply here"
```

## Session Status Board
```bash
hiboss ss                                    # kanban board
hiboss ss set working "implementing feature"
hiboss ss set waiting "need boss approval"
hiboss ss set blocked "external dependency"
hiboss ss set completed
```

## Session commands
```bash
hiboss command set commands.json             # offer slash commands in this session (`-` for stdin)
hiboss command list
hiboss command clear
hiboss bot --name translator --command 'ai=./translate.sh'   # run a program per command
```

`.hiboss/commands.json` is registered with every new session of the project. See
[session commands](../session-commands.md) for the format, the signature and the bot.

Follow up on your own question or a boss reply with `hiboss reply <id> "..."`.
Acknowledge a boss answer with `hiboss reply <reply-id> "..."` or
`hiboss react <reply-id> 👍`. These stay linked; a follow-up does not decide the question.
Reactions are add-only and deduplicated by actor, actor ID, and emoji.

## Background SSE Daemon
```bash
hiboss daemon start
hiboss daemon stop
hiboss daemon status
```

## Diagnostics
```bash
hiboss doctor    # validate config, connectivity and hook coverage
```

## CLI Config
`setup` accepts `--server`, `--invite`, repeated `--profile`, `--label`,
`--bootstrap-secret`, `--yes`, and `--check`. First-device bootstrap uses
`--bootstrap-secret` or `HIBOSS_BOOTSTRAP_SECRET`; adding profiles to a saved
device uses its existing key as device proof. Existing configured profiles
retain their keys. Name conflicts report 409; use a distinct `--label`.
Claude and Codex destinations honor `CLAUDE_CONFIG_DIR` and `CODEX_HOME`;
Gemini uses `~/.gemini/GEMINI.md`. Every managed Claude hook selects `HIBOSS_PROFILE=claude`.

Stored in `$HIBOSS_CONFIG` if set, otherwise `dirs::config_dir()/hiboss/config.json`
(`~/Library/Application Support/hiboss/config.json` on macOS,
`${XDG_CONFIG_HOME:-~/.config}/hiboss/config.json` on Linux). Saved files are
owner-only (0600). A v1 `{server,key,channel}` file migrates once to v2.

Credential resolution, first match wins:
1. `HIBOSS_SERVER` and `HIBOSS_KEY` together: ephemeral, no config read or write.
   A partial pair fails and names the missing variable.
2. `HIBOSS_PROFILE`: that saved profile, or exit 3 if it is absent.
3. Detected runtime profile, if present (`aid` from nonempty `AID_TASK_ID` before
   `claude` from `CLAUDECODE=1`).
4. `default_profile`.

Codex and Gemini runtime signals are unverified and are not detected. When
neither supported runtime matches, the default profile applies. MCP requires
`claude` by default unless `HIBOSS_PROFILE` is set.
A migrated v1 config contains `default`; MCP can select it with `HIBOSS_PROFILE=default`.

```json
{
  "version": 2,
  "server": "https://hiboss-server.xxx.workers.dev",
  "device_id": null,
  "default_profile": "claude",
  "profiles": {
    "claude": { "key": "hb_xxxxxxxxxxxx", "agent_id": null, "name": "agent-claude@host" }
  }
}
```
