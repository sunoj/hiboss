// Computes checklist progress for the todo-state helper and validated publications.
// Uses canonical row statuses and retains null for an empty checklist.
use serde_json::{json, Value};

pub(in crate::commands::panel) fn fraction(items: &[Value]) -> Value {
    if items.is_empty() {
        return Value::Null;
    }
    let done = items.iter().filter(|item| item["status"] == "Done").count();
    json!(done as f64 / items.len() as f64)
}

pub(in crate::commands::panel) fn sync(task: &mut Value) {
    if let Some(items) = task["items"].as_array() {
        task["fraction"] = fraction(items);
    }
}

pub(in crate::commands::panel) fn invalid_field(task: &Value) -> Option<String> {
    let Some(items) = task["items"].as_array() else { return Some("items".into()) };
    for (index, item) in items.iter().enumerate() {
        if !matches!(item["status"].as_str(), Some("Pending" | "In progress" | "Blocked" | "Done")) {
            return Some(format!("items/{index}/status"));
        }
    }
    let valid = match (fraction(items).as_f64(), task.get("fraction")) {
        (None, Some(Value::Null)) => true,
        (Some(expected), Some(actual)) => actual.as_f64().is_some_and(|n| {
            (0.0..=1.0).contains(&n) && (n - expected).abs() <= f64::EPSILON
        }),
        _ => false,
    };
    (!valid).then(|| "fraction".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sync_repairs_stale_counts_and_clears_empty_checklists() {
        let mut task = json!({"items": [{"status":"Done"}, {"status":"Blocked"}], "fraction": 1});
        assert_eq!(invalid_field(&task).as_deref(), Some("fraction"));
        sync(&mut task);
        assert_eq!(task["fraction"], 0.5);
        assert_eq!(invalid_field(&task), None);
        task["items"] = json!([]);
        sync(&mut task);
        assert_eq!(task["fraction"], Value::Null);
        assert_eq!(invalid_field(&task), None);
    }
}
