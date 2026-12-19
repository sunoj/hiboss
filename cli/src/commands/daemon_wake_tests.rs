// Unit tests for the session wake: which messages wake a session, the notice's fixed fields,
// and the two-line auth/user frame written to a stand-in for Claude Code's messaging socket.
use super::*;
use serde_json::json;
use std::io::Read;
use std::os::unix::net::UnixListener;

const SESSION: &str = "sess-1";

fn reply(target: &str) -> Value {
    json!({"id": "msg-reply-1", "direction": "boss_to_agent", "target_session_id": target,
        "reply_to": "msg-ask-1", "body": "SECRET-BODY", "metadata": {}})
}

#[test]
fn only_a_boss_message_for_exactly_this_session_wakes_it() {
    assert!(notice_for(&reply(SESSION), Some(SESSION)).is_some());
    assert!(notice_for(&reply("other"), Some(SESSION)).is_none(), "another session's reply");
    assert!(notice_for(&json!({"id": "m", "direction": "boss_to_agent", "target_session_id": null}),
        Some(SESSION)).is_none(), "an untargeted boss message");
    let mut peer = reply(SESSION);
    peer["direction"] = json!("agent_to_agent");
    assert!(notice_for(&peer, Some(SESSION)).is_none(), "a peer message");
    assert!(notice_for(&reply(SESSION), None).is_none(), "no session id");
    assert!(notice_for(&reply(""), Some("")).is_none(), "an empty session id");
}

#[test]
fn notice_carries_ids_and_commands_never_the_body() {
    let text = notice_for(&reply(SESSION), Some(SESSION)).unwrap();
    assert!(text.contains("msg-ask-1") && text.contains("msg-reply-1"), "{text}");
    assert!(text.contains("hiboss status msg-ask-1"), "{text}");
    assert!(!text.contains("SECRET-BODY"), "{text}");
}

#[test]
fn an_auto_default_is_not_presented_as_a_boss_decision() {
    let mut message = reply(SESSION);
    message["metadata"] = json!({"auto_default": true});
    let text = notice_for(&message, Some(SESSION)).unwrap();
    assert!(text.contains("not a boss decision"), "{text}");
    assert!(!text.contains("The boss replied"), "{text}");
}

#[test]
fn a_dismissal_says_no_option_was_chosen() {
    let mut message = reply(SESSION);
    message["metadata"] = json!({"dismissed": "skip"});
    let text = notice_for(&message, Some(SESSION)).unwrap();
    assert!(text.contains("dismissed your ask") && text.contains("none of its options"), "{text}");
    assert!(!text.contains("The boss replied"), "{text}");
}

#[test]
fn an_unusual_id_is_never_interpolated() {
    let mut message = reply(SESSION);
    message["id"] = json!("x`; rm -rf ~`");
    assert!(notice_for(&message, Some(SESSION)).is_none());
    message["id"] = json!("msg-reply-1");
    message["reply_to"] = json!("bad id");
    let text = notice_for(&message, Some(SESSION)).unwrap();
    assert!(!text.contains("bad id") && text.contains("hiboss inbox"), "{text}");
}

/// A child process another test spawns can inherit the listener (macOS marks it close-on-exec
/// only after creating it) and keep it open until that child exits.
async fn gone_soon(inbox: &Inbox) -> bool {
    for _ in 0..40 {
        if inbox.probe().await == Probe::Gone {
            return true;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    false
}

#[tokio::test]
async fn push_writes_auth_then_one_user_turn_and_probe_tells_gone() {
    // A short path: Unix socket paths are limited to about 104 bytes.
    let socket = PathBuf::from(format!("/tmp/hiboss-wake-{}.sock", std::process::id()));
    let _ = std::fs::remove_file(&socket);
    let listener = UnixListener::bind(&socket).unwrap();
    let reader = std::thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        let mut text = String::new();
        stream.read_to_string(&mut text).unwrap();
        text
    });
    let inbox = Inbox::new(socket.clone(), "tok");
    inbox.push("hello".into()).await.unwrap();
    let text = reader.join().unwrap();
    let lines: Vec<Value> = text.lines().map(|line| serde_json::from_str(line).unwrap()).collect();
    assert_eq!(lines.len(), 2, "{text}");
    assert_eq!(lines[0], json!({"type": "auth", "token": "tok"}));
    assert_eq!(lines[1]["type"], "user");
    assert_eq!(lines[1]["message"], json!({"role": "user", "content": "hello"}));
    // The listener is closed and the file left behind, as after a Claude Code crash.
    assert!(gone_soon(&inbox).await, "a closed listener still accepts");
    std::fs::remove_file(&socket).unwrap();
    assert_eq!(inbox.probe().await, Probe::Gone);
    assert!(inbox.push("again".into()).await.is_err_and(|err| is_gone(&err)));
}

fn attributed(source: &str, status: &str) -> Value {
    json!({"id": "msg-1", "direction": "boss_to_agent", "body": "Approve", "metadata": {
        "source": source, "provenance": {"version": 1, "source": source,
            "actor": {"kind": "boss", "id": "boss-1"}, "signature": {"status": status}}}})
}

#[test]
fn only_a_message_that_passes_provenance_verification_is_spooled() {
    let accepted = attributed("api", "not_configured").to_string();
    assert_eq!(spool_line(&accepted).as_deref(), Some(accepted.as_str()));
    let unproven = reply(SESSION).to_string();
    assert!(spool_line(&unproven).is_none(), "a boss message without provenance reaches the hook");
    let forged_native = attributed("ios", "not_configured").to_string();
    assert!(spool_line(&forged_native).is_none(), "an unsigned row claiming a native source");
    assert!(spool_line("not json").is_none());
}
