// Comparison of a reply's stored answers and dismissal with the values its boss signed.
// Exports check and same_answers; numbers compare by value so 1.0 (client) equals 1 (server copy).
// Dependencies: serde_json.

use serde_json::Value;
use std::collections::HashMap;

/// The stored `answers` and `dismissed` must be exactly the signed ones, so a server can
/// neither add, strip nor change a form answer or a dismissal.
pub(crate) fn check(
    metadata: Option<&HashMap<String, Value>>,
    answers: Option<&Value>,
    dismiss: Option<&str>,
) -> Result<(), &'static str> {
    if !same_answers(metadata.and_then(|meta| meta.get("answers")), answers) {
        return Err("signed answers mismatch");
    }
    let stored = metadata.and_then(|meta| meta.get("dismissed"));
    if stored.map(|value| value.as_str()) != dismiss.map(Some) {
        return Err("signed dismissal mismatch");
    }
    Ok(())
}

/// Equal JSON, comparing numbers by value: the client may encode `1.0` where the server's
/// stored copy reads `1`.
pub(crate) fn same_answers(stored: Option<&Value>, signed: Option<&Value>) -> bool {
    match (stored, signed) {
        (None, None) => true,
        (Some(stored), Some(signed)) => same_json(stored, signed),
        _ => false,
    }
}

fn same_json(left: &Value, right: &Value) -> bool {
    match (left, right) {
        (Value::Number(a), Value::Number(b)) => a.as_f64() == b.as_f64(),
        (Value::Array(a), Value::Array(b)) => a.len() == b.len() && a.iter().zip(b).all(|(x, y)| same_json(x, y)),
        (Value::Object(a), Value::Object(b)) => a.len() == b.len()
            && a.iter().all(|(key, value)| b.get(key).is_some_and(|other| same_json(value, other))),
        _ => left == right,
    }
}

