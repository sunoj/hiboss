// Unit coverage for status reply classification and the human-readable status text.
// Only explicit metadata.auto_default == true marks an automatic default; it never has an action.
use super::*;
use serde_json::json;

fn message(value: Value) -> Message {
    serde_json::from_value(value).expect("valid message fixture")
}

#[test]
fn explicit_auto_default_drops_the_stored_action() {
    let reply = ReplyReport::from_reply(&message(json!({
        "id": "r1", "body": "Approve", "metadata": {"auto_default": true, "action": "deploy"},
    })), true);
    assert_eq!(reply.outcome, ReplyOutcome::AutoDefault);
    assert_eq!(reply.action, None);
    assert!(reply
        .text()
        .contains("not a boss reply or execution authorization"));
}

#[test]
fn a_dismissal_is_not_a_reply_and_carries_no_action() {
    let reply = ReplyReport::from_reply(&message(json!({
        "id": "r1", "body": "Dismissed", "metadata": {"dismissed": "none_fit", "action": "deploy"},
    })), true);
    assert_eq!(reply.outcome, ReplyOutcome::Dismissed);
    assert_eq!(reply.action, None);
    assert!(reply.text().contains("[dismissed]") && reply.text().contains("No option was chosen"));
}

#[test]
fn non_boolean_auto_default_is_not_a_discriminator() {
    let reply = ReplyReport::from_reply(&message(json!({
        "id": "r1", "body": "Approve", "metadata": {"auto_default": "true", "action": "deploy"},
    })), true);
    assert_eq!(reply.outcome, ReplyOutcome::Reply);
    assert_eq!(reply.action.as_deref(), Some("deploy"));
    assert_eq!(
        reply.text(),
        "Reply r1 [reply]: Approve\n  Source: agent\n  Action: deploy\n"
    );
}

#[test]
fn boss_replies_carry_the_verifier_assurance_label() {
    let attributed = |source: &str, status: &str, extra: Value| {
        let mut meta = json!({"source": source,
            "provenance": {"version": 1, "source": source, "signature": {"status": status}}});
        let extra = extra.as_object().cloned().unwrap_or_default();
        meta.as_object_mut().expect("object").extend(extra);
        let mut reply = json!({"id": "r1", "direction": "boss_to_agent", "body": "Approve"});
        reply["metadata"] = meta;
        message(reply)
    };
    let api = ReplyReport::from_reply(&attributed("api", "not_configured", json!({})), true);
    assert_eq!(api.assurance, "api/not_configured");
    assert_eq!(
        api.text(),
        "Reply r1 [reply]: Approve\n  Source: api/not_configured\n"
    );
    let auto_meta = json!({"auto_default": true});
    let auto = ReplyReport::from_reply(&attributed("system", "not_applicable", auto_meta), true);
    assert_eq!(auto.assurance, "system/not_applicable");
    assert!(auto
        .text()
        .contains("\n  Source: system/not_applicable\n  Automatic timeout"));
}

#[test]
fn reply_without_body_or_string_action_reports_nulls() {
    let reply = ReplyReport::from_reply(&message(json!({"id": "r1", "metadata": {"action": 7}})), true);
    assert_eq!((reply.body, reply.action), (None, None));
}

#[test]
fn expired_options_without_reply_claim_no_decision() {
    let report = StatusReport::from_message(&message(json!({
        "id": "m1", "direction": "agent_to_boss", "status": "expired",
        "metadata": {"options_expired": true, "default_option": "Approve"}, "replies": [],
    })));
    let text = report.text();
    assert!(text.starts_with("Message: m1\nDirection: agent_to_boss\nStatus: expired"));
    assert!(text.contains("Options: expired\nReplies: none recorded\n"));
    assert!(!text.contains("auto_default") && !text.contains("Approve"));
}

#[test]
fn missing_fields_render_as_unknown_and_serialize_as_null() {
    let report = StatusReport::from_message(&message(json!({"id": "m1"})));
    assert!(report
        .text()
        .contains("Direction: unknown\nStatus: unknown"));
    let value = serde_json::to_value(&report).expect("serializable report");
    assert_eq!(
        value,
        json!({"message_id": "m1", "direction": null, "status": null, "replies": [], "push": []})
    );
}

#[test]
fn device_name_is_added_to_json_and_text_without_changing_assurance() {
    let reply = ReplyReport::from_reply(&message(json!({
        "id": "r1", "direction": "boss_to_agent", "body": "Ship", "metadata": {"source": "api",
            "provenance": {"version": 1, "source": "api", "signature": {"status": "not_configured"}},
            "answered_by": {"client_id": "phone", "kind": "ios", "label": "Ming's iPhone"}}
    })), true);
    assert!(reply.text().contains("Source: Ming's iPhone"));
    let json = serde_json::to_value(&reply).expect("JSON reply");
    assert_eq!(json["device_label"], "Ming's iPhone");
    assert_eq!(reply.assurance, "api/not_configured");
}

#[test]
fn status_marks_rows_that_cannot_answer_the_ask() {
    let report = StatusReport::from_message(&message(json!({
        "id": "ask-1", "agent_id": "agent-a", "direction": "agent_to_boss", "replies": [
            {"id": "own-1", "agent_id": "agent-a", "direction": "agent_to_boss", "body": "Yes"},
            {"id": "fwd-1", "agent_id": "agent-a", "direction": "agent_to_boss", "type": "forwarded",
                "body": "[Forwarded from api] Deploy?"},
            {"id": "boss-1", "agent_id": "agent-a", "direction": "boss_to_agent", "body": "No"},
        ],
    })));
    let outcomes = serde_json::to_value(&report).expect("JSON")["replies"]
        .as_array()
        .expect("replies")
        .iter()
        .map(|reply| reply["outcome"].as_str().unwrap_or_default().to_owned())
        .collect::<Vec<_>>();
    // CONTROL: the boss row stays a reply.
    assert_eq!(outcomes[2], "reply");
    assert_eq!(outcomes[..2], ["not_an_answer", "not_an_answer"]);
    assert!(report.text().contains("Reply own-1 [not an answer]: Yes"));
}

#[test]
fn push_outcomes_are_reported_per_device_and_absence_is_stated() {
    let sent = StatusReport::from_message(&message(json!({
        "id": "m1", "direction": "agent_to_boss", "status": "sent", "replies": [],
        "push": [
            {"device": "110249d7", "environment": "production", "transport": "direct", "ok": true, "reason": null, "pruned": false, "at": "2026-11-29 12:44:05"},
            {"environment": "sandbox", "transport": "relay", "ok": false, "reason": "BadDeviceToken", "pruned": true, "at": "2026-11-29 12:44:05"}
        ],
    })));
    let text = sent.text();
    assert!(text.contains("Push (device 110249d7, production, direct) at 2026-11-29 12:44:05: accepted\n"));
    assert!(text.contains("Push (sandbox, relay) at 2026-11-29 12:44:05: failed: BadDeviceToken, device removed\n"));
    let json = serde_json::to_value(&sent).expect("serializes");
    assert_eq!(json["push"][0]["device"], "110249d7");
    assert_eq!(json["push"][1]["device"], Value::Null);

    let older = StatusReport::from_message(&message(json!({"id": "m0", "direction": "agent_to_boss"})));
    assert!(older.text().ends_with("Push: none recorded\n"));
    assert_eq!(serde_json::to_value(&older).expect("serializes")["push"], json!([]));

    let peer = StatusReport::from_message(&message(json!({"id": "m2", "direction": "agent_to_agent"})));
    assert!(!peer.text().contains("Push"), "a peer message never alerts a boss device");
}
