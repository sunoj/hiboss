// Purpose: Catalog v3 display rules: Distribution, the new display props, typed table columns
// and spec.tile, matching panel-runtime's display-v3.ts pointer for pointer.
// Exports: introduced_in, extra_props, validate_columns, validate_values, validate_tile.
// Dependencies: serde_json and the parent validator's pointer and schema helpers.

use super::{decode_pointer, error, schema_at_pointer, schema_type_list, ValidationError};
use serde_json::{Map, Value};

const TONES: [&str; 5] = ["positive", "active", "warning", "danger", "muted"];
const TILE_TYPES: [&str; 7] = [
    "Metric", "Distribution", "Progress", "Status", "LineChart", "BarChart", "Steps",
];
const COLUMN_KINDS: [&str; 4] = ["key", "text", "number", "status"];
const V3_COLUMN_KEYS: [&str; 3] = ["kind", "tones", "detail"];
const MAX_WINDOW: u64 = 120;
const MAX_TILE: usize = 3;

type Check = Result<(), ValidationError>;

/// The first catalog version that has the component.
pub(super) fn introduced_in(component: &str) -> u8 {
    if component == "Distribution" { 3 } else if crate::commands::input_v2::TYPES.contains(&component) { 2 } else { 1 }
}

/// Props version 3 adds to an existing component, in contract order.
pub(super) fn extra_props(component: &str) -> &'static [&'static str] {
    match component {
        "Metric" => &["trend", "note", "tone"],
        "LineChart" => &["window", "min", "max", "markLast"],
        "BarChart" => &["categories", "orientation", "scale", "threshold"],
        _ => &[],
    }
}

fn fail(path: &str, message: &str) -> Check { Err(error("invalid_spec", path, message)) }
fn non_empty(value: &Value) -> bool { value.as_str().is_some_and(|text| !text.is_empty()) }
fn finite(value: &Value) -> bool { value.as_f64().is_some_and(f64::is_finite) }
fn tone(value: &Value) -> bool { value.as_str().is_some_and(|text| TONES.contains(&text)) }
fn state_binding(value: &Value) -> bool {
    value.as_object().is_some_and(|object| object.len() == 1 && object.get("$state").is_some_and(|pointer| pointer.as_str().is_some_and(|text| text.starts_with('/'))))
}

/// Table columns: id and label for every version, plus kind, tones and detail from version 3.
pub(super) fn validate_columns(columns: Option<&Value>, path: &str, version: u8) -> Check {
    let path = format!("{path}/columns");
    let Some(columns) = columns.and_then(Value::as_array).filter(|items| !items.is_empty()) else {
        return fail(&path, "must be a non-empty array of columns");
    };
    for (index, column) in columns.iter().enumerate() {
        let at = format!("{path}/{index}");
        let Some(column) = column.as_object() else { return fail(&at, "column must be an object") };
        for key in ["id", "label"] {
            if !column.get(key).is_some_and(non_empty) { return fail(&format!("{at}/{key}"), "must be a non-empty string"); }
        }
        if let Some(key) = column.keys().find(|key| !["id", "label"].contains(&key.as_str()) && !V3_COLUMN_KEYS.contains(&key.as_str())) {
            return fail(&format!("{at}/{key}"), "unknown column property");
        }
        if version < 3 {
            if let Some(key) = V3_COLUMN_KEYS.iter().find(|key| column.contains_key(**key)) {
                return fail(&format!("{at}/{key}"), &format!("\"{key}\" needs catalogVersion 3"));
            }
            continue;
        }
        validate_column(column, &at)?;
    }
    Ok(())
}

fn validate_column(column: &Map<String, Value>, at: &str) -> Check {
    let kind = column.get("kind");
    if kind.is_some_and(|kind| !kind.as_str().is_some_and(|text| COLUMN_KINDS.contains(&text))) {
        return fail(&format!("{at}/kind"), "must be key, text, number or status");
    }
    if let Some(tones) = column.get("tones") {
        let valid = tones.as_object().is_some_and(|map| map.iter().all(|(word, value)| !word.is_empty() && tone(value)));
        if !valid { return fail(&format!("{at}/tones"), "must map words to tones"); }
        if kind.and_then(Value::as_str) != Some("status") { return fail(&format!("{at}/tones"), "tones need kind \"status\""); }
    }
    if column.get("detail").is_some_and(|detail| !non_empty(detail)) { return fail(&format!("{at}/detail"), "must be a non-empty string"); }
    Ok(())
}

/// Value rules for version 3 props; only called for a version 3 publication.
pub(super) fn validate_values(component: &str, props: &Map<String, Value>, path: &str, schema: &Value) -> Check {
    let at = |key: &str| format!("{path}/{key}");
    match component {
        "Distribution" => validate_distribution(props, path)?,
        "Metric" => {
            if props.get("trend").is_some_and(|trend| !state_binding(trend)) { return fail(&at("trend"), "must be a $state binding"); }
            if props.get("note").is_some_and(|note| !note.is_string() && !state_binding(note)) { return fail(&at("note"), "must be a string or $state binding"); }
            if props.get("tone").is_some_and(|value| !tone(value)) { return fail(&at("tone"), "must be a tone"); }
        }
        "LineChart" => validate_line(props, path)?,
        "BarChart" => validate_bars(props, path)?,
        _ => {}
    }
    bound_types(component, props, path, schema)
}

fn validate_line(props: &Map<String, Value>, path: &str) -> Check {
    if props.get("window").is_some_and(|window| !window.as_u64().is_some_and(|n| (1..=MAX_WINDOW).contains(&n))) {
        return fail(&format!("{path}/window"), "must be an integer from 1 to 120");
    }
    for key in ["min", "max"] {
        if props.get(key).is_some_and(|value| !finite(value)) { return fail(&format!("{path}/{key}"), "must be a finite number"); }
    }
    if props.get("markLast").is_some_and(|value| !value.is_boolean()) { return fail(&format!("{path}/markLast"), "must be a boolean"); }
    let (min, max) = (props.get("min").and_then(Value::as_f64), props.get("max").and_then(Value::as_f64));
    if min.zip(max).is_some_and(|(min, max)| min >= max) { return fail(&format!("{path}/max"), "min must be below max"); }
    Ok(())
}

fn validate_bars(props: &Map<String, Value>, path: &str) -> Check {
    if props.get("categories").is_some_and(|value| !state_binding(value)) { return fail(&format!("{path}/categories"), "must be a $state binding"); }
    for (key, allowed) in [("orientation", ["vertical", "horizontal"]), ("scale", ["linear", "log"])] {
        if props.get(key).is_some_and(|value| !value.as_str().is_some_and(|text| allowed.contains(&text))) {
            return fail(&format!("{path}/{key}"), &format!("must be {} or {}", allowed[0], allowed[1]));
        }
    }
    let Some(threshold) = props.get("threshold") else { return Ok(()) };
    let valid = threshold.as_object().is_some_and(|object| {
        let bounds = ["below", "above"].iter().filter(|key| object.contains_key(**key)).count();
        object.len() == 2 && bounds == 1 && object.get("tone").is_some_and(tone)
            && ["below", "above"].iter().all(|key| object.get(*key).is_none_or(finite))
    });
    if valid { Ok(()) } else { fail(&format!("{path}/threshold"), "must be {below or above, tone}") }
}

fn validate_distribution(props: &Map<String, Value>, path: &str) -> Check {
    let segments_path = format!("{path}/segments");
    let Some(segments) = props.get("segments").and_then(Value::as_array).filter(|items| (2..=8).contains(&items.len())) else {
        return fail(&segments_path, "must list 2 to 8 segments");
    };
    let mut ids: Vec<&str> = Vec::new();
    for (index, segment) in segments.iter().enumerate() {
        let at = format!("{segments_path}/{index}");
        let Some(segment) = segment.as_object() else { return fail(&at, "segment must be an object") };
        for key in ["id", "label"] {
            if !segment.get(key).is_some_and(non_empty) { return fail(&format!("{at}/{key}"), "must be a non-empty string"); }
        }
        if !segment.get("tone").is_some_and(tone) { return fail(&format!("{at}/tone"), "must be a tone"); }
        if let Some(key) = segment.keys().find(|key| !["id", "label", "tone"].contains(&key.as_str())) {
            return fail(&format!("{at}/{key}"), "unknown segment property");
        }
        let id = segment["id"].as_str().unwrap_or_default();
        if ids.contains(&id) { return fail(&format!("{at}/id"), &format!("Duplicate segment id \"{id}\"")); }
        ids.push(id);
    }
    if !props.get("values").is_some_and(state_binding) { return fail(&format!("{path}/values"), "must be a $state binding"); }
    if let Some(headline) = props.get("headline") {
        let Some(items) = headline.as_array().filter(|items| !items.is_empty()) else { return fail(&format!("{path}/headline"), "must list segment ids") };
        if let Some(index) = items.iter().position(|item| !item.as_str().is_some_and(|id| ids.contains(&id))) {
            return fail(&format!("{path}/headline/{index}"), "Unknown segment id");
        }
    }
    if props.get("of").is_some_and(|of| !non_empty(of)) { return fail(&format!("{path}/of"), "must be a non-empty string"); }
    Ok(())
}

fn bound<'a>(binding: Option<&Value>, schema: &'a Value) -> Option<&'a Value> {
    let path = decode_pointer(binding?.get("$state")?.as_str()?).ok()?;
    schema_at_pointer(schema, &path)
}

fn types(node: Option<&Value>) -> Vec<&str> { node.and_then(|node| schema_type_list(&node["type"])).unwrap_or_default() }

fn series(node: Option<&Value>) -> bool {
    let items = types(node.and_then(|node| node.get("items")));
    node.is_some_and(|node| node["type"] == "array") && items.contains(&"number") && items.iter().all(|t| matches!(*t, "number" | "null"))
}

fn count(node: Option<&Value>) -> bool {
    let list = types(node);
    list.iter().any(|t| matches!(*t, "number" | "integer")) && list.iter().all(|t| matches!(*t, "number" | "integer"))
}

fn bound_types(component: &str, props: &Map<String, Value>, path: &str, schema: &Value) -> Check {
    match component {
        "Distribution" => {
            let node = bound(props.get("values"), schema).filter(|node| node["type"] == "object");
            let Some(properties) = node.and_then(|node| node.get("properties")).and_then(Value::as_object) else {
                return fail(&format!("{path}/values/$state"), "Distribution values must point to an object");
            };
            let segments = props["segments"].as_array().map(Vec::as_slice).unwrap_or_default();
            if let Some(segment) = segments.iter().find(|segment| !count(segment["id"].as_str().and_then(|id| properties.get(id)))) {
                return fail(&format!("{path}/values/$state"), &format!("Segment {} must be a numeric property of the bound object", segment["id"]));
            }
        }
        "Metric" if props.contains_key("trend") && !series(bound(props.get("trend"), schema)) => {
            return fail(&format!("{path}/trend/$state"), "Trend must point to an array of numbers or nulls");
        }
        "BarChart" if props.contains_key("categories") => {
            let node = bound(props.get("categories"), schema);
            if !(node.is_some_and(|node| node["type"] == "array") && node.is_some_and(|node| node["items"]["type"] == "string")) {
                return fail(&format!("{path}/categories/$state"), "Categories must point to an array of strings");
            }
        }
        _ => {}
    }
    Ok(())
}

/// spec.tile: 1–3 distinct glanceable element ids, the first being the tile's hero.
pub(super) fn validate_tile(tile: Option<&Value>, elements: &Map<String, Value>, version: u8) -> Check {
    let Some(tile) = tile else { return Ok(()) };
    if version < 3 { return fail("/spec/tile", "\"tile\" needs catalogVersion 3"); }
    let Some(ids) = tile.as_array().filter(|ids| (1..=MAX_TILE).contains(&ids.len())) else {
        return fail("/spec/tile", "tile must list 1 to 3 element IDs");
    };
    for (index, id) in ids.iter().enumerate() {
        let at = format!("/spec/tile/{index}");
        let Some(element) = id.as_str().and_then(|id| elements.get(id)) else { return fail(&at, "tile entry must name an element") };
        if ids[..index].contains(id) { return fail(&at, "tile entries must be distinct"); }
        let component = element["type"].as_str().unwrap_or_default();
        if !TILE_TYPES.contains(&component) { return fail(&at, &format!("a {component} cannot be a tile entry")); }
    }
    Ok(())
}
