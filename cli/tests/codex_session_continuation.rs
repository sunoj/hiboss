// One Codex thread keeps one HiBoss session across compaction and resume; fork and clear start anew.
// Runs the built CLI's Codex SessionStart hook against a synthetic server, as Codex pipes it.
// Dependencies: session_identity_support, serde_json, std::process.

mod session_identity_support;
use serde_json::json;
use session_identity_support::{
    Fixture,
    http::{Http, Response},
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
    child.stdin.take().expect("input").write_all(input.to_string().as_bytes()).expect("write");
    let output = child.wait_with_output().expect("result");
    assert!(output.status.success(), "{source}: {}", String::from_utf8_lossy(&output.stderr));
}

#[test]
fn compaction_and_resume_keep_the_session_while_fork_and_clear_start_a_new_one() {
    let http = Http::start(|_| {
        Response::json(200, json!({"ok":true, "sessions":[], "messages":[], "total":0}))
    });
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
