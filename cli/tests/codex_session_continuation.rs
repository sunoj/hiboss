// One Codex thread keeps its session across manual registration, compaction and resume.
// Drives the built CLI with manual commands and Codex hook input against a synthetic server.
// Dependencies: session_identity_support, serde_json, std::process.

mod session_identity_support;
use serde_json::json;
use session_identity_support::{
    Fixture,
    http::{Http, Response},
    read, write_private,
};
use std::io::Write;
use std::process::{Command, Stdio};

fn start(fixture: &Fixture, thread: &str, source: &str) {
    let mut child = Command::new(env!("CARGO_BIN_EXE_hiboss"))
        .args(["hook", "--codex-input", "session-start"])
        .env_clear()
        .env("HOME", &fixture.root)
        .env("PATH", "/usr/bin:/bin")
        .env("HIBOSS_CONFIG", fixture.config())
        .env("NO_PROXY", "127.0.0.1")
        .current_dir(&fixture.root)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("hook");
    let input = json!({"session_id": thread, "cwd": fixture.repo,
        "hook_event_name": "SessionStart", "source": source});
    child
        .stdin
        .take()
        .expect("input")
        .write_all(input.to_string().as_bytes())
        .expect("write");
    let output = child.wait_with_output().expect("result");
    assert!(
        output.status.success(),
        "{source}: {}",
        String::from_utf8_lossy(&output.stderr)
    );
}

#[test]
fn compaction_and_resume_keep_the_session_while_fork_and_clear_start_a_new_one() {
    let http =
        Http::start(|_| Response::json(200, json!({"ok":true, "sessions":[], "messages":[], "total":0})));
    let fixture = Fixture::new("house", &http.url);
    for source in ["startup", "compact", "resume", "fork", "clear"] {
        start(&fixture, "codex-thread", source);
    }
    let ids: Vec<String> = http
        .requests()
        .iter()
        .filter(|r| r.method == "POST" && r.path == "/api/sessions")
        .map(|r| r.body["id"].as_str().expect("id").to_owned())
        .collect();
    assert_eq!(ids.len(), 5, "{ids:?}");
    assert_eq!(ids[1], ids[0], "compaction keeps the session");
    assert_eq!(ids[2], ids[0], "resume keeps the session");
    assert_ne!(ids[3], ids[0], "a fork is a new conversation");
    assert_ne!(ids[4], ids[3], "clear starts over");
}

fn delivery_server() -> Http {
    Http::start(|request| match (request.method.as_str(), request.path.as_str()) {
        ("POST", "/api/sessions") => Response::json(201, json!({"nickname":"pine-2"})),
        ("POST", "/api/messages") => Response::json(
            201,
            json!({"id":"msg", "status":"sent", "created_at":"2026-12-15T00:00:00Z"}),
        ),
        _ => Response::json(200, json!({"sessions":[], "messages":[], "total":0})),
    })
}

#[test]
fn repeated_manual_starts_keep_both_sends_in_the_same_codex_session() {
    let http = delivery_server();
    let fixture = Fixture::new("house", &http.url);
    let dir = fixture.state_dir("codex", "same-thread");
    let env = [("CODEX_THREAD_ID", "same-thread")];
    for title in ["First", "Second"] {
        let hook = fixture.run(&fixture.repo, &["hook", "session-start"], &env);
        assert_eq!(hook.code, 0, "{}", hook.stderr);
        let send = fixture.run(&fixture.repo, &["send", title], &env);
        assert_eq!(send.code, 0, "{}", send.stderr);
        if title == "First" {
            write_private(&dir.join("daemon.pending"), "unread");
            fixture.git(&fixture.repo, &["switch", "-q", "-c", "feature"]);
        }
    }
    let requests = http.requests();
    let posts = |path: &str| {
        requests
            .iter()
            .filter(|r| r.method == "POST" && r.path == path)
            .collect::<Vec<_>>()
    };
    let sessions = posts("/api/sessions");
    let messages = posts("/api/messages");
    assert_eq!(sessions.len(), 2);
    assert_eq!(messages.len(), 2);
    let id = sessions[0].body["id"].as_str().expect("registered session");
    assert!(!id.is_empty());
    assert_eq!(messages[0].body["session_id"], id);
    assert_eq!(messages[1].body["session_id"], id);
    assert_eq!(sessions[1].body["id"], id);
    assert_eq!(sessions[1].body["nickname"], "pine-2");
    assert_eq!(sessions[1].body["branch"], "feature");
    assert_eq!(read(&dir.join("session")), id);
    assert_eq!(read(&dir.join("daemon.pending")), "unread");
}

#[test]
fn a_manual_start_keeps_the_session_registered_by_the_first_send_with_only_a_session_id() {
    let http = delivery_server();
    let fixture = Fixture::new("house", &http.url);
    let env = [("CODEX_SESSION_ID", "fallback")];
    let file = fixture.state_dir("codex", "fallback").join("session");
    let send = fixture.run(&fixture.repo, &["send", "First"], &env);
    assert_eq!(send.code, 0, "{}", send.stderr);
    let original = read(&file);
    assert!(!original.is_empty());
    let hook = fixture.run(&fixture.repo, &["hook", "session-start"], &env);
    assert_eq!(hook.code, 0, "{}", hook.stderr);
    assert_eq!(read(&file), original);
}

#[test]
fn a_temporary_registration_failure_does_not_replace_the_codex_session() {
    let http = Http::start(|request| match (request.method.as_str(), request.path.as_str()) {
        ("POST", "/api/sessions") => Response::json(503, json!("unavailable")),
        _ => Response::json(200, json!({"sessions":[], "messages":[], "total":0})),
    });
    let fixture = Fixture::new("house", &http.url);
    let file = fixture.prepare("codex", "existing").join("session");
    write_private(&file, "original");
    let env = [("CODEX_THREAD_ID", "existing")];
    let hook = fixture.run(&fixture.repo, &["hook", "session-start"], &env);
    assert_eq!(hook.code, 0, "{}", hook.stderr);
    assert!(
        hook.stderr.contains("session registration failed"),
        "{}",
        hook.stderr
    );
    assert_eq!(read(&file), "original");
    let requests = http.requests();
    let attempts = requests
        .iter()
        .filter(|r| r.method == "POST" && r.path == "/api/sessions");
    assert_eq!(
        attempts.map(|r| &r.body["id"]).collect::<Vec<_>>(),
        [&json!("original")]
    );
}

#[test]
fn an_ownership_conflict_replaces_the_foreign_id_and_discards_its_spool() {
    let http = Http::start(|request| match (request.method.as_str(), request.path.as_str()) {
        ("POST", "/api/sessions") if request.body["id"] == "foreign" => {
            Response::json(409, json!("session belongs to another agent"))
        }
        _ => Response::json(200, json!({"sessions":[], "messages":[], "total":0})),
    });
    let fixture = Fixture::new("house", &http.url);
    let dir = fixture.prepare("codex", "existing");
    write_private(&dir.join("session"), "foreign");
    write_private(&dir.join("daemon.pending"), "old delivery");
    let env = [("CODEX_THREAD_ID", "existing")];
    let hook = fixture.run(&fixture.repo, &["hook", "session-start"], &env);
    assert_eq!(hook.code, 0, "{}", hook.stderr);
    assert!(!hook.stderr.contains("registration failed"), "{}", hook.stderr);
    let fresh = read(&dir.join("session"));
    assert!(!fresh.is_empty() && fresh != "foreign");
    assert!(!dir.join("daemon.pending").exists());
    let requests = http.requests();
    let attempts = requests
        .iter()
        .filter(|r| r.method == "POST" && r.path == "/api/sessions");
    let ids: Vec<_> = attempts.map(|r| r.body["id"].as_str().expect("id")).collect();
    assert_eq!(ids, ["foreign", fresh.as_str()]);
}

#[test]
fn a_manual_start_without_a_codex_runtime_still_creates_a_new_session() {
    let http = Http::start(|_| Response::json(200, json!({"sessions":[], "messages":[], "total":0})));
    let fixture = Fixture::new("house", &http.url);
    let env = [("CLAUDECODE", "1"), ("CLAUDE_CODE_SESSION_ID", "existing")];
    let file = fixture.prepare("claude", "existing").join("session");
    write_private(&file, "previous");
    let hook = fixture.run(&fixture.repo, &["hook", "session-start"], &env);
    assert_eq!(hook.code, 0, "{}", hook.stderr);
    let fresh = read(&file);
    assert!(!fresh.is_empty() && fresh != "previous");
}
