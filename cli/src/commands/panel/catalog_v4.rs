// Catalog v4 display components, matching panel-runtime/src/display-v4.ts.
// Checks literal props before resolving state bindings and counting Tabs children.

use super::{
    decode_pointer, error, escape_pointer, non_empty_string, object, schema_at_pointer, schema_type_list,
    validate_binding, ValidationError,
};
use serde_json::Value;

pub(super) const TYPES: [&str; 5] = ["Steps", "Timeline", "Image", "Tabs", "Compare"];
type Check = Result<(), ValidationError>;

fn fail(path: &str, message: &str) -> Check {
    Err(error("invalid_spec", path, message))
}

fn strict(value: &Value, path: &str, keys: &[&str]) -> Check {
    let fields = object(value, path, "Object")?;
    if let Some(key) = fields.keys().find(|key| !keys.contains(&key.as_str())) {
        return fail(&format!("{path}/{key}"), "unknown property");
    }
    Ok(())
}

fn text(value: &Value, path: &str, key: &str) -> Check {
    non_empty_string(object(value, path, "Object")?, key, path).map(|_| ())
}

fn binding(value: &Value, path: &str) -> Check {
    object(value, path, "State binding")?;
    if !value["$state"].as_str().is_some_and(|s| s.starts_with('/')) {
        return fail(&format!("{path}/$state"), "must be a JSON Pointer");
    }
    strict(value, path, &["$state"])
}

fn text_or_binding(value: &Value, path: &str) -> Check {
    if value["$state"].is_string() && value.as_object().is_some_and(|o| o.len() == 1) {
        return binding(value, path);
    }
    if value.as_str().is_some_and(|s| !s.is_empty()) {
        return Ok(());
    }
    fail(path, "must be a non-empty string or $state binding")
}

pub(super) fn validate_props(component: &str, props: &Value, path: &str) -> Check {
    if component != "Image" {
        text(props, path, "label")?;
    }
    match component {
        "Steps" => {
            binding(&props["items"], &format!("{path}/items"))?;
            for key in ["startedAt", "endedAt"] {
                if let Some(value) = props.get(key) {
                    text_or_binding(value, &format!("{path}/{key}"))?;
                }
            }
            strict(props, path, &["label", "items", "startedAt", "endedAt"])
        }
        "Timeline" => {
            binding(&props["events"], &format!("{path}/events"))?;
            if let Some(limit) = props.get("limit") {
                let valid = limit.as_f64().is_some_and(|n| n.fract() == 0.0 && (1.0..=50.0).contains(&n));
                if !valid {
                    return fail(&format!("{path}/limit"), "must be an integer from 1 to 50");
                }
            }
            strict(props, path, &["label", "events", "limit"])
        }
        "Image" => {
            object(props, path, "Image props")?;
            text_or_binding(&props["box"], &format!("{path}/box"))?;
            text(props, path, "alt")?;
            if props.get("caption").is_some() {
                text(props, path, "caption")?;
            }
            if let Some(fit) = props.get("fit") {
                if !matches!(fit.as_str(), Some("contain" | "cover")) {
                    return fail(&format!("{path}/fit"), "must be contain or cover");
                }
            }
            strict(props, path, &["box", "alt", "caption", "fit"])
        }
        "Tabs" => {
            choices(&props["tabs"], &format!("{path}/tabs"), 6)?;
            strict(props, path, &["label", "tabs"])
        }
        "Compare" => compare(props, path),
        _ => unreachable!("only catalog v4 components"),
    }
}

fn choices(value: &Value, path: &str, max: usize) -> Check {
    let Some(items) = value.as_array().filter(|items| (2..=max).contains(&items.len())) else {
        return fail(path, &format!("expected 2 to {max} choices"));
    };
    for (index, item) in items.iter().enumerate() {
        let at = format!("{path}/{index}");
        text(item, &at, "id")?;
        text(item, &at, "label")?;
        strict(item, &at, &["id", "label"])?;
        if items[..index].iter().any(|other| other["id"] == item["id"]) {
            return fail(&format!("{at}/id"), "duplicate choice id");
        }
    }
    Ok(())
}

fn compare(props: &Value, path: &str) -> Check {
    choices(&props["options"], &format!("{path}/options"), 3)?;
    if let Some(rec) = props.get("recommend") {
        let at = format!("{path}/recommend");
        text(rec, &at, "id")?;
        text(rec, &at, "reason")?;
        strict(rec, &at, &["id", "reason"])?;
    }
    strict(props, path, &["label", "options", "rows", "recommend"])?;
    let at = format!("{path}/rows");
    if let Some(rows) = props["rows"].as_array() {
        if rows.is_empty() {
            return fail(&at, "expected at least one row");
        }
        for (index, row) in rows.iter().enumerate() {
            compare_row(row, &format!("{at}/{index}"))?;
        }
    } else {
        binding(&props["rows"], &at)?;
    }
    if let Some(rec) = props.get("recommend") {
        let options = props["options"].as_array().expect("validated options");
        if !options.iter().any(|option| option["id"] == rec["id"]) {
            return fail(&format!("{path}/recommend/id"), "unknown option id");
        }
    }
    Ok(())
}

fn compare_row(row: &Value, path: &str) -> Check {
    text(row, path, "label")?;
    let at = format!("{path}/values");
    for (id, value) in object(&row["values"], &at, "Comparison values")? {
        if id.is_empty() || !(value.is_number() || value.is_string() || value.is_null()) {
            return fail(&format!("{at}/{}", escape_pointer(id)), "invalid comparison cell");
        }
    }
    if let Some(better) = row.get("better") {
        if !matches!(better.as_str(), Some("higher" | "lower")) {
            return fail(&format!("{path}/better"), "must be higher or lower");
        }
    }
    if row.get("unit").is_some_and(|unit| !unit.is_string()) {
        return fail(&format!("{path}/unit"), "must be a string");
    }
    strict(row, path, &["label", "values", "better", "unit"])
}

fn has_type(node: &Value, wanted: &str) -> bool {
    schema_type_list(&node["type"]).is_some_and(|types| types.contains(&wanted))
}

fn rows(node: &Value, fields: &[(&str, &str)]) -> bool {
    let items = &node["items"];
    node["type"] == "array"
        && items["type"] == "object"
        && fields.iter().all(|(name, kind)| has_type(&items["properties"][*name], kind))
}

pub(super) fn validate_bindings(
    component: &str, props: &Value, children: &Value, path: &str, paths: &[String], schema: &Value,
) -> Check {
    let keys: &[&str] = match component {
        "Steps" => &["items", "startedAt", "endedAt"],
        "Timeline" => &["events"],
        "Image" => &["box"],
        "Compare" => &["rows"],
        "Tabs" => {
            if props["tabs"].as_array().map(Vec::len) != children.as_array().map(Vec::len) {
                return fail(&format!("{path}/children"), "Tabs needs one child per tab");
            }
            return Ok(());
        }
        _ => unreachable!("only catalog v4 components"),
    };
    for &key in keys {
        let Some(pointer) = props[key]["$state"].as_str() else { continue };
        let at = format!("{path}/props/{key}");
        validate_binding(&props[key], &at, paths)?;
        let decoded = decode_pointer(pointer).expect("validated pointer");
        let node = schema_at_pointer(schema, &decoded).unwrap_or(&Value::Null);
        let valid = match key {
            "items" => rows(node, &[("title", "string"), ("status", "string")]),
            "events" => rows(node, &[("at", "string"), ("label", "string")]),
            "rows" => rows(node, &[("label", "string"), ("values", "object")]),
            _ => has_type(node, "string"),
        };
        if !valid {
            return fail(&format!("{at}/$state"), &format!("invalid schema for {component}.{key}"));
        }
    }
    Ok(())
}
