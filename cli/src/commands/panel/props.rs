// Purpose: Validate a catalog component's props for the publication's catalog version.
// Exports: component_types, validate_props.
// Dependencies: serde_json, the parent validator's helpers, and the catalog v3 rules.

use super::{catalog_v3, decode_pointer, error, is_binding, object, schema_at_pointer, schema_type_list, validate_binding, ValidationError};
use serde_json::{Map, Value};

pub(super) fn validate_props(
    component: &str, value: &Value, path: &str, paths: &[String], state_schema: &Value, version: u8,
) -> Result<(), ValidationError> {
    let props = object(value, path, "Component props")?;
    let (required, allowed) = prop_contract(component);
    let extra = catalog_v3::extra_props(component);
    if version < 3 {
        if let Some(key) = extra.iter().find(|key| props.contains_key(**key)) {
            return Err(error("invalid_spec", &format!("{path}/{key}"), &format!("\"{key}\" needs catalogVersion 3")));
        }
    }
    for key in required {
        if !props.contains_key(*key) {
            return Err(error("invalid_spec", &format!("{path}/{key}"), "required property is missing"));
        }
    }
    for (key, prop) in props {
        if !allowed.contains(&key.as_str()) && !extra.contains(&key.as_str()) {
            return Err(error("invalid_spec", &format!("{path}/{key}"), "unknown component prop"));
        }
        if is_binding(prop) {
            validate_binding(prop, &format!("{path}/{key}"), paths)?;
        }
    }
    validate_prop_values(component, props, path, state_schema)?;
    if component == "Table" { catalog_v3::validate_columns(props.get("columns"), path, version)?; }
    if version >= 3 { catalog_v3::validate_values(component, props, path, state_schema)?; }
    Ok(())
}

fn validate_prop_values(component: &str, props: &Map<String, Value>, path: &str, state_schema: &Value) -> Result<(), ValidationError> {
    let string_keys = ["label", "unit", "missingText", "placeholder", "description", "message", "variant", "tone", "status"];
    for key in string_keys {
        if props.get(key).is_some_and(|value| !value.is_string()) {
            return Err(error("invalid_spec", &format!("{path}/{key}"), "must be a string"));
        }
    }
    if component == "Stack" && !matches!(props.get("direction").and_then(Value::as_str), Some("vertical" | "horizontal")) {
        return Err(error("invalid_spec", &format!("{path}/direction"), "must be vertical or horizontal"));
    }
    if component == "Text" && !props.get("text").is_some_and(|value| value.is_string() || is_binding(value)) {
        return Err(error("invalid_spec", &format!("{path}/text"), "must be a string or supported binding"));
    }
    if component == "Grid" && !props.get("columns").is_some_and(|value| value.as_u64().is_some_and(|n| n > 0)) {
        return Err(error("invalid_spec", &format!("{path}/columns"), "must be a positive integer"));
    }
    if ["LineChart", "BarChart"].contains(&component) {
        validate_chart_values(props.get("values"), &format!("{path}/values"), state_schema)?;
    }
    if ["Select", "MultiSelect"].contains(&component) && !valid_options(props.get("options")) {
        return Err(error("invalid_spec", &format!("{path}/options"), "must contain non-empty id and label strings"));
    }
    Ok(())
}

fn validate_chart_values(value: Option<&Value>, path: &str, state_schema: &Value) -> Result<(), ValidationError> {
    if value.is_some_and(valid_chart_literal) { return Ok(()); }
    let binding = value.and_then(Value::as_object).ok_or_else(|| error("invalid_spec", path, "must be finite numbers, nulls, or a $state binding"))?;
    if binding.len() != 1 || !binding.contains_key("$state") { return Err(error("invalid_spec", path, "must use a $state binding")); }
    let pointer = binding.get("$state").and_then(Value::as_str).ok_or_else(|| error("invalid_spec", &format!("{path}/$state"), "must be a JSON Pointer"))?;
    let decoded = decode_pointer(pointer).map_err(|message| error("invalid_spec", &format!("{path}/$state"), message))?;
    let schema = schema_at_pointer(state_schema, &decoded);
    if !valid_chart_schema(schema) { return Err(error("invalid_spec", &format!("{path}/$state"), "must point to an array of numbers or nulls")); }
    Ok(())
}

fn valid_chart_schema(value: Option<&Value>) -> bool {
    let Some(schema) = value.and_then(Value::as_object) else { return false; };
    let Some(types) = schema.get("type").and_then(schema_type_list) else { return false; };
    if types != ["array"] { return false; }
    let Some(items) = schema.get("items").and_then(Value::as_object) else { return false; };
    let Some(item_types) = items.get("type").and_then(schema_type_list) else { return false; };
    item_types == ["number"] || (item_types.len() == 2 && item_types.contains(&"number") && item_types.contains(&"null"))
}
pub(super) fn component_types() -> Vec<&'static str> { vec!["Stack", "Grid", "Section", "Text", "Metric", "Progress", "Status", "Table", "LineChart", "BarChart", "TextInput", "TextArea", "NumberInput", "Select", "MultiSelect", "Toggle", "Slider", "Button", "Distribution"] }
fn prop_contract(component: &str) -> (&'static [&'static str], &'static [&'static str]) { match component { "Stack" => (&["direction"], &["direction", "gap"]), "Grid" => (&["columns"], &["columns", "gap"]), "Section" => (&["label"], &["label", "description", "collapsible"]), "Text" => (&["text"], &["text", "tone"]), "Metric" => (&["label", "value"], &["label", "value", "unit", "missingText"]), "Progress" => (&["label", "value"], &["label", "value", "min", "max"]), "Status" => (&["label", "status"], &["label", "status", "message"]), "Table" => (&["label", "columns"], &["label", "columns", "rows", "rowsBinding"]), "LineChart" | "BarChart" => (&["values"], &["label", "values", "unit"]), "TextInput" | "TextArea" => (&["label", "value"], &["label", "value", "placeholder", "minLength", "maxLength", "rows"]), "NumberInput" => (&["label", "value"], &["label", "value", "min", "max", "step"]), "Select" => (&["label", "value", "options"], &["label", "value", "options", "placeholder"]), "MultiSelect" => (&["label", "value", "options"], &["label", "value", "options"]), "Toggle" => (&["label", "value"], &["label", "value", "description"]), "Slider" => (&["label", "value", "min", "max"], &["label", "value", "min", "max", "step"]), "Button" => (&["label"], &["label", "variant", "disabled"]), "Distribution" => (&["label", "segments", "values"], &["label", "segments", "values", "headline", "of"]), _ => (&[], &[]), } }
fn valid_chart_literal(value: &Value) -> bool { value.as_array().is_some_and(|items| items.iter().all(|item| item.is_null() || item.as_f64().is_some_and(f64::is_finite))) }
fn valid_options(value: Option<&Value>) -> bool { value.and_then(Value::as_array).is_some_and(|items| !items.is_empty() && items.iter().all(|item| item.get("id").and_then(Value::as_str).is_some_and(|value| !value.is_empty()) && item.get("label").and_then(Value::as_str).is_some_and(|value| !value.is_empty()))) }
