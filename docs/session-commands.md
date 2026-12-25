# Session commands

An agent offers slash commands in its own session, such as `/return` or `/ai translate this`. The
boss picks one in the session's composer. The agent gets it as a message whose sender, session,
name and arguments are covered by the boss device's signature.

The agent defines what a command does. HiBoss has no built-in commands and gives none a meaning.

## Command list

```json
{ "commands": [
  { "name": "return", "description": "Return the current result" },
  { "name": "ai", "description": "Ask the model", "input": { "hint": "translate …", "required": true } }
] }
```

- At most 20 commands. `name` matches `^[a-z][a-z0-9_-]{0,31}$` and is unique in the list.
- `description` is one line of 1–100 characters. `input` is optional; `hint` has 1–60 characters
  and `required` defaults to false.
- Setting a list replaces the previous one. An empty list offers nothing.
- A list belongs to one session and is deleted with it. A completed session offers nothing.

| Method | Path | Authentication | Result |
| --- | --- | --- | --- |
| POST | `/api/sessions` | Agent | Optional `commands`; absent keeps the stored list, `[]` clears it, an invalid list is 400 and registers nothing |
| PUT, GET | `/api/sessions/:id/commands` | Owning agent (404 otherwise) | `{ "commands": [...] }` |
| GET | `/api/boss/sessions/:id/commands` | Boss with access, including viewer | `{ "commands": [...] }` |
| POST | `/api/boss/sessions/:id/commands` | Boss with access and a signing key, excluding viewer | `{ "name", "args", "signed_message" }` → the stored message (201); a retry of the same signed id → the same message (200) |

IDs match exact sessions, never prefixes. `args` is trimmed text of at most 4000 characters, empty
when there are none. Refusals of the POST:

| Status | Body | Meaning |
| --- | --- | --- |
| 400 | reason | Bad input, or a required argument is missing |
| 401 | reason | The signature is missing, invalid, older than five minutes, or covers something else |
| 403 | reason | A viewer, or a client without a signing key |
| 409 | `unknown_command` | The session does not offer the name; read the list again |
| 409 | `session_ended` | The session is completed |
| 409 | reason | A webhook integration's session, or a signed id already used for another command |

## Signature

A command has no unsigned form. It uses the [boss message JWS](message-signing.md) with this action,
and `body` is `/name args`, or `/name` without arguments:

```json
{ "kind": "command", "session_id": "<session>", "name": "ai", "args": "translate this" }
```

The server stores an ordinary boss-to-agent message: `body` is the signed text,
`target_session_id` the session, and `metadata.command` is `{ "name", "args" }`, written by the
server. The CLI and the MCP server verify the signature again and refuse a row whose session, text
or metadata differs from it. A message is a command only when it verifies. The same text typed as a
note or a reply is ordinary text. [The shared fixture](fixtures/signed-session-command.json) holds
one payload and its row; the server, CLI, MCP and HibossKit tests all use it.

A client that does not know the `command` action rejects the message, so only an agent whose CLI
supports commands should register them. The CLI does this by itself: older versions cannot
register a list.

## Running once

The signed id, not the row id, identifies a command. The server stores each one once. The CLI also
records every id it takes in `boss-keys/commands-taken/` beside its config, before it acts. A
repeated delivery is reported as the same command, not a new one, and a bot does not run it again. A
command older than 7 days is never run; records are kept for 9 days. If the record cannot be written, the command is not run.

The record belongs to one machine. A command that was taken when the agent stopped is not run
again; the boss sends it again.

## Offering commands from a session

`hiboss command set <file|-> | list | clear` changes the current session's list. The file holds the
array, or an object with `commands`.

A project can keep a list in `.hiboss/commands.json`. The CLI registers it with every new session
of that project; it must be a regular file of at most 64 KiB. A resumed or compacted session keeps
the list it has. Agents dispatched by another agent register none. If the server refuses the file, the session is registered without commands and
the reason is printed. The file only describes commands; it cannot name a program to run.

The agent reads a command in its hook output or in `hiboss inbox`: the name, the arguments, and
that the signature was verified. It answers with `hiboss reply <id> "..."`. In hook output every
further line of an ordinary message starts with `|`, so its text cannot pass for a verified command.

Setting a list restarts the session's running daemon, so a daemon from before a CLI upgrade does not
refuse the commands.

## Command bots

`hiboss bot` can run a program for each command:

```bash
hiboss boss keys --pin
hiboss bot --name translator --command 'ai=./translate.sh' --commands-file commands.json
```

- The bot registers its own session, `<project>/<name>`, and reuses it when it restarts. The id is
  kept per project, agent profile and bot name.
- Each time its stream opens, at the start and after every reconnection, the bot also reads its
  session's messages that are not marked read and runs the signed commands among them, oldest first.
  That covers a command the server had streamed to a bot that stopped before it ran it.
- The arguments are the program's standard input. They are never part of the shell line. Its
  output is the reply; a program that fails or prints nothing is answered with a short error.
- `--commands-file` describes the commands and must name exactly those given with `--command`.
  Without it each command gets a plain description.
- `--handler` is optional next to `--command` and answers ordinary messages.
- The bot refuses to start before a boss key is pinned, because an unpinned key comes from the
  server.
- Stopping the bot with Ctrl-C completes its session, which removes the commands from the menu.
  A bot that stops another way still offers them, and gets waiting commands when it restarts.

Give a bot its own agent profile. A session stream also carries messages addressed to the whole
agent, so a bot that shares a profile with a coding agent sees those too.

## In the iOS app

The composer reads the list when the session opens, when the text is `/`, and after a refusal.
Sending the same text again after a failure repeats the same signed id. Once the field changes, the
same text is a new command. A command the server refused stays in the field and cannot be sent as a
note until it is edited. Text that looks like a command the session does not offer is sent as a note,
and the composer says so first.

## In the Mac app

The session's reply field takes commands too, with the same loading, retry and refusal rules
(`SessionCommandMenu` in HibossKit holds them for both apps).

- Typing `/` lists the matching commands above the field. The arrow keys move, Return or Tab picks,
  Esc closes the list. An input method that is composing text keeps those keys.
- The `/` button beside the field opens the same commands, and turns text already typed into the
  arguments.
- ⌘Return sends. The button reads "Send command" for a command and "Send reply" otherwise. A
  half-typed name, a missing required argument and refused text cannot be sent.
- The field works in a session that has no message to reply to when the session offers commands.
- A command draft belongs to the session. It is kept apart from reply drafts, because the message
  rows edit those and would send the text as a reply.
- `/name` typed in another reply field, such as a message row, Today or the Island, is an ordinary
  reply, also when the session's field shows that draft.
- An empty list is read again when the app becomes active, because without a message to reply to
  the field is disabled and `/` cannot be typed.
