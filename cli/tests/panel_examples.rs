// Purpose: Exercise offline example discovery, export, and validation via the CLI.
// Dependencies: compiled hiboss binary, serde_json, and isolated temporary files.

use std::process::Command;

#[test]
fn exports_all_examples_for_validation_and_reports_unknown_names() {
    let binary = env!("CARGO_BIN_EXE_hiboss");
    let listing = Command::new(binary).args(["panel", "example"]).output().expect("list examples");
    assert!(listing.status.success(), "{:?}", listing);
    let listing = String::from_utf8(listing.stdout).expect("UTF-8 listing");
    assert_eq!(listing.lines().count(), 8);
    assert!(listing.lines().any(|line| line.starts_with("agent-task:")));
    assert!(listing.lines().next().is_some_and(|line| line.starts_with("task-progress:")));
    assert!(listing.lines().any(|line| line.starts_with("todo:")));
    for line in listing.lines() {
        let name = line.split(':').next().expect("example name");
        let output = Command::new(binary).args(["panel", "example", name]).output().expect("export");
        assert!(output.status.success());
        assert!(output.stderr.is_empty());
        let mut value: serde_json::Value = serde_json::from_slice(&output.stdout).expect("only JSON");
        for (key, identity) in [("taskKey", "example-check"), ("sessionId", "session_test"), ("targetBossId", "boss_test")] {
            value[key] = serde_json::json!(identity);
        }
        let path = std::env::temp_dir().join(format!("hiboss-example-{}-{name}.json", std::process::id()));
        std::fs::write(&path, value.to_string()).expect("write publication");
        let validated = Command::new(binary).args(["panel", "validate"]).arg(&path).output().expect("validate");
        std::fs::remove_file(path).expect("remove publication");
        assert!(validated.status.success(), "{name}: {:?}", validated);
        assert_eq!(validated.stdout, b"valid\n");
    }
    let unknown = Command::new(binary).args(["panel", "example", "unknown"]).output().expect("unknown name");
    assert!(!unknown.status.success());
    assert!(unknown.stdout.is_empty());
    assert!(String::from_utf8_lossy(&unknown.stderr).contains("hiboss panel example"));
    let help = Command::new(binary).args(["panel", "--help"]).output().expect("help");
    assert!(String::from_utf8_lossy(&help.stdout).contains("example"));
}

#[test]
fn denominator_warning_is_stderr_only_and_validation_still_passes() {
    let binary = env!("CARGO_BIN_EXE_hiboss");
    let output = Command::new(binary).args(["panel", "example", "download-progress"]).output().expect("export");
    let mut value: serde_json::Value = serde_json::from_slice(&output.stdout).expect("example JSON");
    value["taskKey"] = serde_json::json!("lint-check");
    value["sessionId"] = serde_json::json!("session_test");
    let path = std::env::temp_dir().join(format!("hiboss-denominator-{}.json", std::process::id()));
    for label in ["Downloaded GB / 787", "Downloaded GB"] {
        value["spec"]["elements"]["downloaded"]["props"]["label"] = serde_json::json!(label);
        std::fs::write(&path, value.to_string()).expect("write publication");
        let result = Command::new(binary).args(["panel", "validate"]).arg(&path).output().expect("validate");
        assert!(result.status.success());
        assert_eq!(result.stdout, b"valid\n");
        let expected = if label.contains('/') {
            format!("warning: Metric \"{label}\" carries a denominator; a real denominator is a Progress element\n")
        } else { String::new() };
        assert_eq!(String::from_utf8_lossy(&result.stderr), expected);
    }
    std::fs::remove_file(path).expect("remove publication");
}

#[test]
fn todo_snapshots_preserve_order_and_count_only_completed_items() {
    use serde_json::{Value, json};

    let path = std::env::temp_dir().join(format!("hiboss-todo-{}.json", std::process::id()));
    let snapshot = |items: &Value| {
        std::fs::write(&path, items.to_string()).expect("write items");
        Command::new(env!("CARGO_BIN_EXE_hiboss"))
            .args(["panel", "todo-state"])
            .arg(&path)
            .output()
            .expect("build snapshot")
    };
    let items = json!([
        {"title": "Same title", "status": "Blocked", "note": "Awaiting approval"},
        {"title": "Same title", "status": "Done"},
        {"title": "Verify", "status": "In progress"},
        {"title": "Report", "status": "Pending"}
    ]);
    // An empty checklist has no denominator, so it carries no fraction.
    for (rows, fraction) in [
        (items, json!(0.25)),
        (json!([]), Value::Null),
        (json!([{"title": "Report", "status": "Done"}]), json!(1.0)),
    ] {
        let result = snapshot(&rows);
        assert!(result.status.success(), "{}", String::from_utf8_lossy(&result.stderr));
        let state: Value = serde_json::from_slice(&result.stdout).expect("task snapshot");
        assert_eq!(state, json!({"items": rows, "fraction": fraction}));
    }
    for (rows, path) in [
        (json!([{"title": "Task", "status": "Other"}]), "/items/0/status"),
        (json!([{"title": "", "status": "Done"}]), "/items/0/title"),
        (json!([{"title": "t".repeat(161), "status": "Done"}]), "/items/0/title"),
        (json!([{"title": "Task", "status": "Done", "note": "n".repeat(401)}]), "/items/0/note"),
        (json!({"items": []}), "/items"),
    ] {
        let result = snapshot(&rows);
        assert!(!result.status.success());
        assert!(result.stdout.is_empty());
        let stderr = String::from_utf8_lossy(&result.stderr);
        assert!(stderr.contains(path) && !stderr.contains("initial state"), "{stderr}");
    }
    // A task can fit the relay frame but exceed the smaller stored checkpoint limit.
    let medium = json!({"title": "Review", "status": "Pending", "note": "n".repeat(255)});
    let result = snapshot(&Value::Array(vec![medium; 180]));
    assert!(!result.status.success());
    assert!(String::from_utf8_lossy(&result.stderr).contains("49152"));
    // The largest list the schema admits must still fit one relay frame, or be refused here.
    let full: Vec<Value> = (0..200).map(|_| json!({"title": "t".repeat(160), "status": "Done", "note": "n".repeat(400)})).collect();
    let result = snapshot(&Value::Array(full));
    assert!(!result.status.success());
    assert!(String::from_utf8_lossy(&result.stderr).contains("too large for one panel update"));
    std::fs::remove_file(path).expect("remove items");
}
