// Verifies catalog v2 publication support and version gating.
// Dependencies: the parent validation tests and serde_json.
use super::*;

#[test]
fn supported_catalogs_accept_v1_components_and_reject_unsupported_versions() {
    let mut value = publication();
    for version in [2, 3, 4] {
        value["catalogVersion"] = Value::from(version);
        assert_eq!(validate_publication(&value), Ok(()));
    }
    value["catalogVersion"] = Value::from(5);
    let issue = validate_publication(&value).expect_err("unsupported version");
    assert_eq!(issue.code, "unsupported_catalog");
    assert_eq!(issue.path, "/catalogVersion");
}

#[test]
fn ranking_and_review_components_require_catalog_v2() {
    use serde_json::json;

    let entries = json!([{"id": "a", "label": "A"}, {"id": "b", "label": "B"}]);
    for (component, mut props) in [
        ("RankedChoice", json!({"options": entries, "topK": 1})),
        ("ItemReview", json!({"items": entries, "verdicts": entries, "layout": "grid"})),
    ] {
        let mut value = publication();
        props["label"] = json!("Question");
        props["value"] = json!({"$bindState": "/task/done"});
        value["spec"]["elements"]["input"] = json!({"type": component, "props": props, "children": []});
        value["spec"]["elements"]["main"]["children"] = json!(["input"]);
        let issue = validate_publication(&value).expect_err("v2 input on v1");
        assert_eq!(issue.path, "/spec/elements/input/type");
        assert_eq!(issue.message, format!("\"{component}\" needs catalogVersion 2"));
        value["catalogVersion"] = json!(2);
        assert_eq!(validate_publication(&value), Ok(()));
    }
}

#[test]
fn declared_checklist_validates_counts_at_publication() {
    use serde_json::json;
    let doc = crate::commands::panel::examples::render(Some("todo")).expect("todo example");
    let mut value: Value = serde_json::from_str(&doc).expect("example JSON");
    value["sessionId"] = json!("session_test");
    value["taskKey"] = json!("checklist");
    value["initialState"]["task"]["fraction"] = json!(0);
    let issue = validate_publication(&value).expect_err("contradictory fraction");
    assert_eq!(issue.path, "/initialState/task/fraction");
    value["summary"].as_object_mut().unwrap().remove("completion");
    assert_eq!(validate_publication(&value), Ok(()));
}
