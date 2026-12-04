// Purpose: Unit tests for panel command parsing, publication keys and document preparation.
// Exports: none.
// Dependencies: the parent panel command module.

use super::*;

#[test]
fn observations_require_exactly_one_valid_visibility_choice() {
    #[derive(clap::Parser)]
    struct Panel {
        #[command(subcommand)]
        command: PanelCommand,
    }
    use clap::Parser;
    for command in ["update", "stream"] {
        let parse = |flags: &[&str]| {
            Panel::try_parse_from(["panel", command, "id"].into_iter().chain(flags.iter().copied()))
        };
        for valid in [&["--keep-deadline"][..], &["--renew-for", "1"], &["--renew-for", "86400"]] {
            assert!(parse(valid).is_ok());
        }
        for invalid in [&[][..], &["--renew-for", "0"], &["--renew-for", "86401"],
            &["--renew-for", "10", "--keep-deadline"]] {
            assert!(parse(invalid).is_err());
        }
    }
}

#[test]
fn stable_key_is_repeatable_for_same_document() { let value = json!({"title":"panel"}); assert_eq!(stable_key(&value, None), stable_key(&value, None)); }

#[test]
fn publish_output_contains_only_resume_ids() { let response = PanelPublishResponse { panel_id: "panel_1".into(), definition_revision: 3, extra: Default::default() }; assert_eq!(publish_output(&response), json!({"panelId":"panel_1","definitionRevision":3})); }

#[test]
fn field_uses_first_available_alias() { assert_eq!(field(&json!({"id":"panel_1"}), &["panelId", "id"]), "panel_1"); }

#[test]
fn sessionless_document_uses_session_before_validation() {
    let path = write_document("session", &sessionless_document());
    let validated = validate_file_with_session_id(&path, Some("session_1"), None).expect("session autofill");
    assert_eq!(validated.get("sessionId").and_then(Value::as_str), Some("session_1"));
    let validate_error = validate_file_with_session_id(&path, None, None).expect_err("validate should require a session");
    let publish_error = validate_file_with_session_id(&path, None, None).expect_err("publish should require a session");
    assert_eq!(validate_error.to_string(), publish_error.to_string());
    assert!(validate_error.to_string().contains("hiboss hook session-start"));
    std::fs::remove_file(path).expect("remove document");
}

#[test]
fn supersedes_flag_overrides_the_document_predecessor() {
    let mut document = sessionless_document();
    document["supersedesPanelId"] = json!("panel_from_file");
    let path = write_document("supersedes", &document);
    let kept = validate_file_with_session_id(&path, Some("session_1"), None).expect("file predecessor");
    assert_eq!(kept["supersedesPanelId"], json!("panel_from_file"));
    let replaced = validate_file_with_session_id(&path, Some("session_1"), Some("panel_previous")).expect("flag predecessor");
    assert_eq!(replaced["supersedesPanelId"], json!("panel_previous"));
    std::fs::remove_file(path).expect("remove document");
}

fn write_document(name: &str, document: &Value) -> PathBuf {
    let path = std::env::temp_dir().join(format!("hiboss-panel-{name}-test-{}.json", std::process::id()));
    std::fs::write(&path, serde_json::to_vec(document).expect("document JSON")).expect("write document");
    path
}

fn sessionless_document() -> Value {
    json!({
        "protocolVersion": 2,
        "targetBossId": "boss_1",
        "taskKey": "task_1",
        "title": "Panel",
        "catalogId": "hiboss.panel",
        "catalogVersion": 1,
        "spec": {"root": "main", "elements": {"main": {"type": "Metric", "props": {"label": "Done", "value": {"$state": "/task/done"}}, "children": []}}},
        "stateSchema": {"type": "object", "properties": {"task": {"type": "object", "properties": {"done": {"type": "integer"}}, "required": ["done"], "additionalProperties": false}}, "required": ["task"], "additionalProperties": false},
        "initialState": {"task": {"done": 0}}
    })
}
