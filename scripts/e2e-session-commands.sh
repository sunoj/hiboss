#!/bin/sh
# End-to-end session commands: the real CLI against a local Worker and D1, and a boss's signing key.
# Run from the repository root of a disposable checkout on a build box after `npm ci`; it resets
# server/.wrangler/state, builds the CLI and uses only localhost.
# Proves registration, the boss's list, a bot that runs a signed command once and answers under it,
# delivery to an agent's inbox, the refusals, and that a stopped bot offers nothing.
set -eu

ROOT=$(pwd)
WORK=$(mktemp -d)
PORT=${E2E_PORT:-$((20000 + $$ % 20000))}
DEV=""
BOT=""
cleanup() {
  if [ -n "$BOT" ]; then kill -INT "$BOT" 2>/dev/null || true; fi
  if [ -n "$DEV" ]; then kill -TERM "-$DEV" 2>/dev/null || kill "$DEV" 2>/dev/null || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
fail() {
  echo "FAIL: $*" >&2
  for log in dev bot; do
    if [ -f "$WORK/$log.log" ]; then echo "--- $log log:" >&2; tail -60 "$WORK/$log.log" >&2; fi
  done
  exit 1
}

(cd cli && cargo build --quiet)
TARGET=$(cd cli && cargo metadata --format-version 1 --no-deps | sed -n 's/.*"target_directory":"\([^"]*\)".*/\1/p')
HIBOSS="$TARGET/debug/hiboss"
[ -x "$HIBOSS" ] || fail "hiboss binary not found at $HIBOSS"
BOSS="node $ROOT/scripts/e2e-session-commands-boss.mjs"
export E2E_URL="http://127.0.0.1:$PORT" E2E_KEY_FILE="$WORK/boss-key.json"

cd server
[ -f wrangler.toml ] || cp wrangler.toml.example wrangler.toml
export CI=1 WRANGLER_SEND_METRICS=false
rm -rf .wrangler/state
mkdir -p ../web/build # the Worker's assets directory; this test loads no page
npx wrangler d1 migrations apply hiboss-db --local 2>&1 | tail -2
KEY="hb_e2e_commands_$$"
HASH=$(printf %s "$KEY" | sha256sum | cut -d' ' -f1)
npx wrangler d1 execute hiboss-db --local --command "
  INSERT INTO api_keys (id, name, key_hash) VALUES ('e2e-agent', 'e2e-agent', '$HASH');
  INSERT INTO agent_keys (id, agent_id, key_hash, label) VALUES ('e2e-cred', 'e2e-agent', '$HASH', 'e2e');
  $($BOSS seed)" >/dev/null || fail "seed"

if curl -s "$E2E_URL/" >/dev/null 2>&1; then fail "port $PORT is already serving; refusing to test a stale worker"; fi
setsid npx wrangler dev --local --port "$PORT" >"$WORK/dev.log" 2>&1 &
DEV=$!
tries=0
until kill -0 "$DEV" 2>/dev/null && grep -q "Ready on http://localhost:$PORT" "$WORK/dev.log" \
  && curl -sf "$E2E_URL/" >/dev/null 2>&1; do
  kill -0 "$DEV" 2>/dev/null || fail "worker launcher exited"
  tries=$((tries + 1)); [ "$tries" -lt 90 ] || fail "worker did not start"; sleep 1
done

export HOME="$WORK/home" HIBOSS_CONFIG="$WORK/config.json"
PROJECT="$WORK/project"
mkdir -p "$HOME" "$PROJECT/.hiboss"
printf '{"server":"%s","key":"%s"}' "$E2E_URL" "$KEY" >"$HIBOSS_CONFIG"
$BOSS key-text | xargs "$HIBOSS" boss trust >/dev/null || fail "pin the boss key"

# An agent session: the project's list, a command in its hook output, told once.
cd "$PROJECT"
printf '[{"name":"return","description":"Return the result"}]' >.hiboss/commands.json
export CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=e2e-session
"$HIBOSS" hook session-start </dev/null >/dev/null || fail "session start"
SESSION=$("$HIBOSS" command set .hiboss/commands.json | sed -n 's/^Session \([^ ]*\) offers: \/return$/\1/p')
[ -n "$SESSION" ] || fail "hiboss command set"
[ "$($BOSS list "$SESSION")" = return ] || fail "the boss's list"
$BOSS send "$SESSION" return "" 201 >/dev/null || fail "send /return"
FIRST=$("$HIBOSS" inbox)
echo "$FIRST" | grep -q 'COMMAND /return from the boss (signature verified)' || fail "inbox: $FIRST"
"$HIBOSS" inbox | grep -q 'COMMAND /return' && fail "the command was told twice"
$BOSS send "$SESSION" missing "" 409 >/dev/null || fail "an unknown command"
"$HIBOSS" command clear >/dev/null
$BOSS send "$SESSION" return "" 409 >/dev/null || fail "a cleared command"
unset CLAUDECODE CLAUDE_CODE_SESSION_ID

# A bot: its own session, arguments on stdin, one answer under the command.
"$HIBOSS" bot --name upper --command 'upper=[ ! -e slow ] || sleep 20; tr a-z A-Z' >"$WORK/bot.log" 2>&1 &
BOT=$!
tries=0
until BOT_SESSION=$(sed -n 's/^Session \([^ ]*\) (.*/\1/p' "$WORK/bot.log") && [ -n "$BOT_SESSION" ]; do
  kill -0 "$BOT" 2>/dev/null || fail "bot exited"
  tries=$((tries + 1)); [ "$tries" -lt 30 ] || fail "bot did not register"; sleep 1
done
[ "$BOT_SESSION" != "$SESSION" ] || fail "the bot took the agent's session"
# shellcheck disable=SC2016
ARGS='hi; touch pwned $(touch pwned)'
MESSAGE=$($BOSS send "$BOT_SESSION" upper "$ARGS" 201) || fail "send /upper"
tries=0
until ANSWER=$($BOSS answer "$MESSAGE") && [ -n "$ANSWER" ]; do
  tries=$((tries + 1)); [ "$tries" -lt 30 ] || fail "no answer from the bot"; sleep 1
done
[ "$ANSWER" = 'HI; TOUCH PWNED $(TOUCH PWNED)' ] || fail "answer: $ANSWER"
[ ! -e pwned ] || fail "arguments reached the shell"

# Killed, the bot still offers its commands. When it is back it answers what was sent meanwhile, and
# what the server had already streamed while the bot was busy with an earlier command.
touch slow
$BOSS send "$BOT_SESSION" upper "interrupted" 201 >/dev/null || fail "send a slow command"
sleep 4
QUEUED=$($BOSS send "$BOT_SESSION" upper "queued" 201) || fail "send behind a slow command"
sleep 4
rm slow
kill -KILL "$BOT"; wait "$BOT" 2>/dev/null || true
MESSAGE=$($BOSS send "$BOT_SESSION" upper "while away" 201) || fail "send to a killed bot"
CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=other-session "$HIBOSS" bot --name upper --command 'upper=[ ! -e slow ] || sleep 20; tr a-z A-Z' >"$WORK/bot.log" 2>&1 &
BOT=$!
tries=0
until ANSWER=$($BOSS answer "$MESSAGE") && [ -n "$ANSWER" ]; do
  tries=$((tries + 1)); [ "$tries" -lt 30 ] || fail "a waiting command was not answered"; sleep 1
done
[ "$ANSWER" = 'WHILE AWAY' ] || fail "waiting answer: $ANSWER"
[ "$($BOSS answer "$QUEUED")" = 'QUEUED' ] || fail "a streamed command was lost with the bot"
grep -q "^Session $BOT_SESSION " "$WORK/bot.log" || fail "the bot did not keep its session"
kill -INT "$BOT"; wait "$BOT" || fail "bot exit"
BOT=""
[ -z "$($BOSS list "$BOT_SESSION")" ] || fail "a stopped bot still offers commands"
$BOSS send "$BOT_SESSION" upper "x" 409 >/dev/null || fail "a stopped bot accepted a command"
kill -0 "$DEV" 2>/dev/null || fail "worker launcher exited during the run"
echo "PASS: session commands e2e (register, list, inbox once, refusals, bot answer, stdin only, restart, stop)"
