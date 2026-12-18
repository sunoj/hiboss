// Drives the built CLI and its real daemon against a stand-in Codex app-server: an idle terminal
// Codex session is woken through turn/start, never while its turn runs and never with a body;
// a thread no TUI holds (Desktop) keeps the old behaviour. Dependencies: session_identity_support.
#![cfg(unix)]

mod codex_wake_support;
mod session_identity_support;
mod session_wake_support;
use codex_wake_support::FakeCodex;
use serde_json::{Value, json};
use session_identity_support::http::{Http, Response};
use session_identity_support::{Fixture, Run, is_hiboss, read, wait_until};
use session_wake_support::{Socket, daemon_pid};
use std::io::Write;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::Duration;

type Queue = Arc<Mutex<Vec<String>>>;
const THREAD: &str = "01a2899a-95c5-71d3-af31-65a3273db492";

fn server(queue: Queue) -> Http {
    Http::start(move |request| match (request.method.as_str(), request.path.as_str()) {
        ("GET", path) if path.starts_with("/api/messages/stream") => {
            let next = queue.lock().unwrap().pop();
            Response::json(200, Value::String(next.unwrap_or_else(|| ": keepalive\n\n".into())))
        }
        _ => Response::json(200, json!({"ok": true, "sessions": [], "messages": [], "total": 0})),
    })
}

fn sse(message: &Value) -> String {
    format!("event: message\ndata: {message}\n\n")
}

fn reply(id: &str, target: &str) -> Value {
    json!({"id": id, "direction": "boss_to_agent", "target_session_id": target,
        "reply_to": "msg-ask-0001", "agent_name": "boss", "body": "BODY-NOT-PUSHED",
        "metadata": {"source": "api", "provenance": {"version": 1, "source": "api",
            "actor": {"kind": "boss", "id": "boss-1"}, "signature": {"status": "not_configured"}}}})
}

fn codex(fixture: &Fixture, args: &[&str], fake: &FakeCodex) -> Run {
    let (path, socket) = (fake.path(), fake.socket.to_string_lossy().into_owned());
    let env = [("HIBOSS_PROFILE", "codex"), ("CODEX_THREAD_ID", THREAD),
        ("PATH", path.as_str()), ("HBW_CODEX_SOCK", socket.as_str())];
    let run = fixture.run(&fixture.repo, args, &env);
    assert_eq!(run.code, 0, "{args:?}: {}", run.stderr);
    run
}

fn drained(queue: &Queue) {
    assert!(wait_until(|| queue.lock().unwrap().is_empty()), "the stream was not read");
    std::thread::sleep(Duration::from_millis(1500));
}

#[test]
fn an_idle_terminal_codex_session_is_woken_through_the_app_server() {
    let queue: Queue = Arc::default();
    let http = server(queue.clone());
    let fixture = Fixture::new("repo", &http.url);
    let dir = fixture.prepare("codex", THREAD);
    let fake = FakeCodex::start(&fixture.root, "idle", "idle");
    codex(&fixture, &["hook", "session-start"], &fake);
    let daemon = daemon_pid(&dir);
    codex(&fixture, &["hook", "stop"], &fake);
    assert_eq!(daemon_pid(&dir), daemon, "Stop keeps the daemon of a hosted thread");
    let session = read(&dir.join("session"));
    queue.lock().unwrap().push(sse(&reply("msg-reply-001", &session)));
    drained(&queue);

    let turns = fake.turns();
    assert_eq!(turns.len(), 1, "{turns:?}");
    assert_eq!(turns[0]["threadId"], THREAD);
    let text = turns[0]["input"][0]["text"].as_str().unwrap();
    assert!(text.contains("msg-reply-001") && !text.contains("BODY-NOT-PUSHED"), "{text}");
    let hook = codex(&fixture, &["hook", "post-tool-use"], &fake);
    assert!(hook.stdout.contains("BODY-NOT-PUSHED"), "{}", hook.stdout);
}

#[test]
fn a_reply_spooled_while_the_turn_runs_wakes_codex_once_the_turn_ends() {
    let queue: Queue = Arc::default();
    let http = server(queue.clone());
    let fixture = Fixture::new("repo", &http.url);
    let dir = fixture.prepare("codex", THREAD);
    let fake = FakeCodex::start(&fixture.root, "busy", "active");
    codex(&fixture, &["hook", "session-start"], &fake);
    daemon_pid(&dir);
    let session = read(&dir.join("session"));
    queue.lock().unwrap().push(sse(&reply("msg-reply-busy", &session)));
    drained(&queue);
    // Codex runs Stop inside the turn, so the thread is still active: no turn may start yet.
    codex(&fixture, &["hook", "stop"], &fake);
    std::thread::sleep(Duration::from_secs(3));
    assert!(fake.turns().is_empty(), "a running turn was steered: {:?}", fake.turns());
    fake.set_status("idle");
    assert!(wait_until(|| fake.turns().len() == 1), "never woken after the turn ended");
    std::thread::sleep(Duration::from_secs(3));
    let turns = fake.turns();
    assert_eq!(turns.len(), 1, "woken twice: {turns:?}");
    assert!(turns[0]["input"][0]["text"].as_str().unwrap().contains("msg-reply-busy"));
}

#[test]
fn a_thread_no_tui_holds_keeps_spooling_and_stops_at_stop() {
    let queue: Queue = Arc::default();
    let http = server(queue.clone());
    let fixture = Fixture::new("repo", &http.url);
    let dir = fixture.prepare("codex", THREAD);
    let fake = FakeCodex::start(&fixture.root, "desktop", "notLoaded");
    codex(&fixture, &["hook", "session-start"], &fake);
    let daemon = daemon_pid(&dir);
    let session = read(&dir.join("session"));
    queue.lock().unwrap().push(sse(&reply("msg-reply-desk", &session)));
    drained(&queue);
    assert!(is_hiboss(daemon), "a Desktop session's daemon keeps spooling while it works");
    let hook = codex(&fixture, &["hook", "post-tool-use"], &fake);
    assert!(hook.stdout.contains("BODY-NOT-PUSHED"), "{}", hook.stdout);
    codex(&fixture, &["hook", "stop"], &fake);
    assert!(wait_until(|| !is_hiboss(daemon)), "Stop ends a daemon nothing could wake");
    assert!(fake.turns().is_empty());
}

#[test]
fn a_closed_tui_ends_the_daemon_at_the_next_wake() {
    let queue: Queue = Arc::default();
    let http = server(queue.clone());
    let fixture = Fixture::new("repo", &http.url);
    let dir = fixture.prepare("codex", THREAD);
    let fake = FakeCodex::start(&fixture.root, "closed", "idle");
    codex(&fixture, &["hook", "session-start"], &fake);
    let daemon = daemon_pid(&dir);
    codex(&fixture, &["hook", "stop"], &fake);
    fake.set_status("notLoaded");
    let session = read(&dir.join("session"));
    queue.lock().unwrap().push(sse(&reply("msg-reply-gone", &session)));
    assert!(wait_until(|| !is_hiboss(daemon)), "the daemon outlived its TUI");
    assert!(!dir.join("daemon.pid").exists());
    assert!(fake.turns().is_empty());
}

/// Runs the Codex hook adapter as Codex would, from a Codex started in a Claude Code shell.
fn adapter(fixture: &Fixture, event: &str, fake: &FakeCodex, claude: &Socket) -> String {
    let mut child = Command::new(env!("CARGO_BIN_EXE_hiboss"))
        .args(["hook", "--codex-input", event])
        .env_clear()
        .env("HOME", &fixture.root)
        .env("HIBOSS_CONFIG", fixture.config())
        .env("NO_PROXY", "127.0.0.1")
        .env("PATH", fake.path())
        .env("HBW_CODEX_SOCK", &fake.socket)
        .envs([("CLAUDECODE", "1"), ("CLAUDE_CODE_SESSION_ID", "claude-parent"),
            ("CLAUDE_CODE_MESSAGING_TOKEN", "tok")])
        .env("CLAUDE_CODE_MESSAGING_SOCKET", &claude.path)
        .current_dir(&fixture.repo)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("hook");
    let input = json!({"session_id": THREAD, "cwd": fixture.repo, "hook_event_name": event});
    child.stdin.take().unwrap().write_all(input.to_string().as_bytes()).unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    String::from_utf8_lossy(&output.stdout).into_owned()
}

#[test]
fn a_codex_started_from_a_claude_shell_wakes_codex_not_the_claude_session() {
    let queue: Queue = Arc::default();
    let http = server(queue.clone());
    let fixture = Fixture::new("repo", &http.url);
    let dir = fixture.prepare("codex", THREAD);
    let fake = FakeCodex::start(&fixture.root, "nested", "idle");
    let claude = Socket::bind("parent");
    adapter(&fixture, "session-start", &fake, &claude);
    daemon_pid(&dir);
    adapter(&fixture, "stop", &fake, &claude);
    assert_eq!(read(&dir.join("daemon.socket")), format!("codex-thread:{THREAD}"));
    let session = read(&dir.join("session"));
    queue.lock().unwrap().push(sse(&reply("msg-reply-nest", &session)));
    drained(&queue);
    assert_eq!(fake.turns().len(), 1, "{:?}", fake.turns());
    assert!(claude.pushes().is_empty(), "the Claude session was woken: {:?}", claude.pushes());
}

#[test]
fn a_hung_app_server_never_holds_the_stop_hook() {
    let http = server(Queue::default());
    let fixture = Fixture::new("repo", &http.url);
    let dir = fixture.prepare("codex", THREAD);
    let fake = FakeCodex::start(&fixture.root, "hung", "idle");
    codex(&fixture, &["hook", "session-start"], &fake);
    let daemon = daemon_pid(&dir);
    fake.hang();
    let started = std::time::Instant::now();
    codex(&fixture, &["hook", "stop"], &fake);
    let elapsed = started.elapsed();
    assert!(elapsed < Duration::from_secs(9), "Stop took {elapsed:?}");
    assert!(wait_until(|| !is_hiboss(daemon)), "a session that cannot be reached keeps no daemon");
}

#[test]
fn a_claude_session_started_from_a_codex_shell_never_wakes_the_codex_parent() {
    let http = server(Queue::default());
    let fixture = Fixture::new("repo", &http.url);
    let dir = fixture.prepare("claude", "child");
    let fake = FakeCodex::start(&fixture.root, "child", "idle");
    let (path, socket) = (fake.path(), fake.socket.to_string_lossy().into_owned());
    // An older Claude Code exports no messaging socket; the Codex thread id is inherited.
    let env = [("CLAUDECODE", "1"), ("CLAUDE_CODE_SESSION_ID", "child"), ("HIBOSS_PROFILE", "claude"),
        ("CODEX_THREAD_ID", THREAD), ("PATH", path.as_str()), ("HBW_CODEX_SOCK", socket.as_str())];
    for event in ["session-start", "stop"] {
        let run = fixture.run(&fixture.repo, &["hook", event], &env);
        assert_eq!(run.code, 0, "{}", run.stderr);
    }
    assert!(wait_until(|| !dir.join("daemon.pid").exists()), "Stop kept a daemon aimed at the parent");
    assert!(fake.turns().is_empty());
}
