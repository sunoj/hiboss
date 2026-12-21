// Purpose: Validate panel publication JSON without network access.
// Exports: validate_file, validate_publication, ValidationError.
// Dependencies: serde_json and the live panel catalog contract.

#[path = "schema.rs"]
mod schema;
#[path = "visualization.rs"]
mod visualization;
#[path = "props.rs"]
mod props;
#[path = "catalog_v3.rs"]
mod catalog_v3;
#[path = "catalog_v4.rs"]
mod catalog_v4;
pub(super) use schema::validate_value;
use schema::*;

use serde_json::{Map, Value};
use super::json::parse_unique_json;
use crate::commands::input_v2;
use std::error::Error;
use std::path::Path;

const CATALOG_ID: &str = "hiboss.panel";
const MAX_ELEMENTS: usize = 200;
const MAX_DEPTH: usize = 12;

#[derive(Debug, PartialEq, Eq, thiserror::Error)]
#[error("{code} at {}: {message}", if .path.is_empty() { "/" } else { .path })]
pub struct ValidationError {
    pub code: &'static str,
    pub path: String,
    pub message: String,
}

pub fn read_file(path: &Path) -> Result<Value, Box<dyn Error>> {
    let body = std::fs::read_to_string(path)?;
    parse_unique_json(&body).map_err(|error| format!("invalid_spec at /: invalid JSON: {error}").into())
}

pub fn validate_publication(value: &Value) -> Result<(), ValidationError> {
    let object = object(value, "", "Panel publication")?;
    let allowed = ["protocolVersion", "targetBossId", "taskKey", "sessionId", "title", "catalogId", "catalogVersion", "spec", "stateSchema", "initialState", "summary", "lifecycle", "supersedesPanelId"];
    if let Some(key) = object.keys().find(|key| !allowed.contains(&key.as_str())) {
        return Err(error("invalid_spec", &format!("/{}", escape_pointer(key)), "unknown publication property"));
    }
    require_u64(object, "protocolVersion", "", 2)?;
    if let Some(value) = object.get("lifecycle") { validate_lifecycle(value)?; }
    if object.contains_key("supersedesPanelId") { require_string(object, "supersedesPanelId", "")?; }
    require_string(object, "taskKey", "")?;
    require_string(object, "sessionId", "")?;
    require_string(object, "title", "")?;
    if object.get("catalogId") != Some(&Value::String(CATALOG_ID.to_owned())) {
        return Err(error("unsupported_catalog", "/catalogId", "catalogId must be \"hiboss.panel\""));
    }
    let version = match object.get("catalogVersion").and_then(Value::as_f64) {
        Some(1.0) => 1,
        Some(2.0) => 2,
        Some(3.0) => 3,
        Some(4.0) => 4,
        _ => return Err(error("unsupported_catalog", "/catalogVersion", "expected catalog version 1–4")),
    };
    let schema = object_value(object, "stateSchema", "")?;
    if let Some(summary) = object.get("summary") {
        validate_summary(summary, schema)?;
    }
    let check_spec = || {
        let spec = object_value(object, "spec", "")?;
        validate_spec(spec, schema, version, value.pointer("/summary/series"))
    };
    // A bad v4 binding can also invalidate the snapshot. Report the spec pointer first.
    if version == 4 {
        check_spec()?;
    }
    validate_snapshot(value, object, schema)?;
    if version < 4 {
        check_spec()?;
    }
    Ok(())
}

fn validate_snapshot(
    value: &Value, object: &Map<String, Value>, schema: &Value,
) -> Result<(), ValidationError> {
    validate_schema(schema, "/stateSchema")?;
    let initial = object_value(object, "initialState", "")?;
    if !initial.as_object().is_some_and(|state| state.len() == 1 && state.contains_key("task")) {
        return Err(error("invalid_spec", "/initialState", "must contain only the task namespace"));
    }
    validate_value(schema, initial, "/initialState")?;
    if let Some(rule) = value.pointer("/summary/completion") {
        if rule != "checklist" {
            return Err(error("invalid_spec", "/summary/completion", "unknown completion rule"));
        }
        if let Some(field) = super::examples::completion::invalid_field(&initial["task"]) {
            let path = format!("/initialState/task/{field}");
            return Err(error("invalid_spec", &path, "invalid checklist snapshot; use panel todo-state"));
        }
    }
    Ok(())
}

fn validate_spec(value: &Value, schema: &Value, version: u8, series: Option<&Value>) -> Result<(), ValidationError> {
    let spec = object(value, "/spec", "Panel spec")?;
    let root = non_empty_string(spec, "root", "/spec")?;
    let elements = object_value(spec, "elements", "/spec")?;
    let elements = object(elements, "/spec/elements", "Panel elements")?;
    if elements.len() > MAX_ELEMENTS {
        return Err(error("invalid_spec", "/spec/elements", "panel has too many elements"));
    }
    let paths = schema_paths(schema, "");
    let mut visiting = Vec::new();
    let mut done = Vec::new();
    for (id, element) in elements {
        validate_element(id, element, &paths, schema, version)?;
    }
    catalog_v3::validate_tile(spec.get("tile"), elements, version)?;
    visit_element(root, elements, &mut visiting, &mut done, 1)?;
    visualization::validate(elements, &done, schema, series)
}

fn has_live_state_binding(value: &Value) -> bool {
    match value {
        Value::Object(object) => (object.len() == 1 && object.get("$state").is_some_and(Value::is_string))
            || object.values().any(has_live_state_binding),
        Value::Array(items) => items.iter().any(has_live_state_binding),
        _ => false,
    }
}

fn validate_element(
    id: &str, value: &Value, paths: &[String], state_schema: &Value, version: u8,
) -> Result<(), ValidationError> {
    let path = format!("/spec/elements/{}", escape_pointer(id));
    let element = object(value, &path, "Element")?;
    for key in element.keys() {
        if !["type", "props", "children", "on"].contains(&key.as_str()) {
            return Err(error("invalid_spec", &format!("{path}/{key}"), "unknown element property"));
        }
    }
    let component = non_empty_string(element, "type", &path)?;
    let v2_input = input_v2::TYPES.contains(&component);
    let v4 = catalog_v4::TYPES.contains(&component);
    if !v4 && !v2_input && !props::component_types().contains(&component) {
        return Err(error("invalid_spec", &format!("{path}/type"), &format!("unknown component \"{component}\"")));
    }
    let since = if v4 { 4 } else { catalog_v3::introduced_in(component) };
    if version < since {
        return Err(error("invalid_spec", &format!("{path}/type"), &format!("\"{component}\" needs catalogVersion {since}")));
    }
    let props = object_value(element, "props", &path)?;
    if v4 {
        catalog_v4::validate_props(component, props, &format!("{path}/props"))?;
    } else if v2_input {
        let props_path = format!("{path}/props");
        input_v2::validate_props(component, props)
            .map_err(|message| error("invalid_spec", &props_path, &message))?;
        validate_binding(&props["value"], &format!("{props_path}/value"), paths)?;
    } else {
        props::validate_props(component, props, &format!("{path}/props"), paths, state_schema, version)?;
    }
    if let Some(warning) = metric_denominator_warning(component, props) { eprintln!("{warning}"); }
    let children = object_value(element, "children", &path)?;
    if !children.as_array().is_some_and(|items| items.iter().all(Value::is_string)) {
        return Err(error("invalid_spec", &format!("{path}/children"), "children must be string element IDs"));
    }
    if let Some(actions) = element.get("on") {
        validate_actions(actions, &format!("{path}/on"))?;
    }
    if v4 {
        catalog_v4::validate_bindings(component, props, children, &path, paths, state_schema)?;
    }
    Ok(())
}

fn metric_denominator_warning(component: &str, props: &Value) -> Option<String> {
    if component != "Metric" { return None; }
    let label = props.get("label")?.as_str()?;
    let carries_denominator = label.split('/').skip(1).any(|tail| tail.trim_start().starts_with(|c: char| c.is_ascii_digit()));
    carries_denominator.then(|| format!("warning: Metric \"{label}\" carries a denominator; a real denominator is a Progress element"))
}

fn validate_binding(value: &Value, path: &str, paths: &[String]) -> Result<(), ValidationError> {
    let object = value.as_object().ok_or_else(|| error("invalid_spec", path, "binding must be an object"))?;
    if object.len() != 1 || !object.keys().next().is_some_and(|key| ["$state", "$bindState", "$item", "$index", "$bindItem"].contains(&key.as_str())) {
        return Err(error("invalid_spec", path, "binding must use one supported expression"));
    }
    let (key, pointer) = object.iter().next().ok_or_else(|| error("invalid_spec", path, "binding is empty"))?;
    if key == "$index" {
        if !pointer.as_u64().is_some_and(|index| index <= u64::MAX) {
            return Err(error("invalid_spec", &format!("{path}/$index"), "must be a non-negative integer"));
        }
        return Ok(());
    }
    let pointer = pointer.as_str().ok_or_else(|| error("invalid_spec", &format!("{path}/{key}"), "must be a JSON Pointer"))?;
    let decoded = decode_pointer(pointer).map_err(|message| error("invalid_spec", &format!("{path}/{key}"), message))?;
    if !paths.iter().any(|declared| declared == pointer) {
        return Err(error("invalid_spec", &format!("{path}/{key}"), "binding path is not declared"));
    }
    if decoded.is_empty() { return Err(error("invalid_spec", &format!("{path}/{key}"), "binding path must not be empty")); }
    Ok(())
}

fn validate_actions(value: &Value, path: &str) -> Result<(), ValidationError> {
    let actions = object(value, path, "Element actions")?;
    for (event, value) in actions {
        let action = object(value, &format!("{path}/{event}"), "Action")?;
        if let Some(key) = action.keys().find(|key| !["action", "params"].contains(&key.as_str())) {
            return Err(error("invalid_spec", &format!("{path}/{event}/{key}"), "unknown action property"));
        }
        let action_name = non_empty_string(action, "action", &format!("{path}/{event}"))?;
        if !["submitRequest", "openPanel"].contains(&action_name) {
            return Err(error("invalid_spec", &format!("{path}/{event}/action"), &format!("unknown action \"{action_name}\"")));
        }
        if let Some(params) = action.get("params") {
            let params = params.as_object().ok_or_else(|| error("invalid_spec", &format!("{path}/{event}/params"), "action params must be an object"))?;
            if action_name == "submitRequest" && !params.is_empty() {
                return Err(error("invalid_spec", &format!("{path}/{event}/params"), "submitRequest does not accept params"));
            }
            if action_name == "openPanel" {
                if params.keys().any(|key| key != "panelId") { return Err(error("invalid_spec", &format!("{path}/{event}/params"), "openPanel only accepts panelId")); }
                if !params.get("panelId").is_some_and(Value::is_string) { return Err(error("invalid_spec", &format!("{path}/{event}/params/panelId"), "must be a string")); }
            }
        } else if action_name == "openPanel" {
            return Err(error("invalid_spec", &format!("{path}/{event}/params/panelId"), "openPanel requires panelId"));
        }
    }
    Ok(())
}

fn visit_element(id: &str, elements: &Map<String, Value>, visiting: &mut Vec<String>, done: &mut Vec<String>, depth: usize) -> Result<(), ValidationError> {
    let path = format!("/spec/elements/{}/children", escape_pointer(id));
    if depth > MAX_DEPTH { return Err(error("invalid_spec", &path, "tree depth exceeds 12")); }
    if visiting.iter().any(|current| current == id) { return Err(error("invalid_spec", &path, "panel tree contains a cycle")); }
    if done.iter().any(|current| current == id) { return Ok(()); }
    let element = elements.get(id).ok_or_else(|| error("invalid_spec", &path, &format!("unknown child element \"{id}\"")))?;
    visiting.push(id.to_owned());
    if let Some(children) = element.get("children").and_then(Value::as_array) {
        for (index, child) in children.iter().enumerate() {
            let child = child.as_str().unwrap_or_default();
            visit_element(child, elements, visiting, done, depth + 1).map_err(|mut issue| {
                if issue.path == path { issue.path = format!("{path}/{index}"); }
                issue
            })?;
        }
    }
    visiting.pop();
    done.push(id.to_owned());
    Ok(())
}

fn object<'a>(value: &'a Value, path: &str, name: &str) -> Result<&'a Map<String, Value>, ValidationError> { value.as_object().ok_or_else(|| error("invalid_spec", path, &format!("{name} must be an object"))) }
fn object_value<'a>(object: &'a Map<String, Value>, key: &str, path: &str) -> Result<&'a Value, ValidationError> { object.get(key).ok_or_else(|| error("invalid_spec", &format!("{path}/{key}"), "required property is missing")) }
fn require_string(object: &Map<String, Value>, key: &str, path: &str) -> Result<(), ValidationError> { let value = object_value(object, key, path)?; if !value.is_string() || value.as_str().is_some_and(str::is_empty) { return Err(error("invalid_spec", &format!("{path}/{key}"), "must be a non-empty string")); } Ok(()) }
fn non_empty_string<'a>(object: &'a Map<String, Value>, key: &str, path: &str) -> Result<&'a str, ValidationError> { let value = object_value(object, key, path)?; value.as_str().filter(|value| !value.is_empty()).ok_or_else(|| error("invalid_spec", &format!("{path}/{key}"), "must be a non-empty string")) }
fn require_u64(object: &Map<String, Value>, key: &str, path: &str, expected: u64) -> Result<(), ValidationError> { let value = object_value(object, key, path)?; if value.as_u64() != Some(expected) { return Err(error("invalid_spec", &format!("{path}/{key}"), &format!("must be {expected}"))); } Ok(()) }
fn error(code: &'static str, path: &str, message: &str) -> ValidationError { ValidationError { code, path: path.to_owned(), message: message.to_owned() } }
fn escape_pointer(value: &str) -> String { value.replace('~', "~0").replace('/', "~1") }
fn decode_pointer(value: &str) -> Result<Vec<String>, &'static str> { if !value.starts_with('/') { return Err("binding must be a JSON Pointer"); } let mut result = Vec::new(); for segment in value[1..].split('/') { let mut decoded = String::new(); let mut chars = segment.chars(); while let Some(character) = chars.next() { if character != '~' { decoded.push(character); continue; } match chars.next() { Some('0') => decoded.push('~'), Some('1') => decoded.push('/'), _ => return Err("binding contains an invalid JSON Pointer escape") } } if ["__proto__", "prototype", "constructor"].contains(&decoded.as_str()) { return Err("binding contains a dangerous JSON Pointer segment"); } result.push(decoded); } Ok(result) }
fn is_binding(value: &Value) -> bool { value.as_object().is_some_and(|object| object.keys().any(|key| key.starts_with('$'))) }

#[cfg(test)]
#[path = "validation_tests.rs"]
mod tests;
