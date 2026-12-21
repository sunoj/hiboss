// Verifies a new display card can draw live business data from its reachable elements.
// The server applies the same rule when accepting a publication or a new definition.

use super::{decode_pointer, error, has_live_state_binding, schema_at_pointer, schema_type_list, ValidationError};
use serde_json::{Map, Value};

fn schema_for<'a>(pointer: Option<&Value>, schema: &'a Value) -> Option<&'a Value> {
    let path = decode_pointer(pointer?.as_str()?).ok()?;
    schema_at_pointer(schema, &path)
}

fn numeric(node: Option<&Value>) -> bool {
    let Some(types) = node.and_then(|n| schema_type_list(&n["type"])) else { return false };
    types.iter().any(|t| matches!(*t, "integer" | "number"))
        && types.iter().all(|t| matches!(*t, "integer" | "number" | "null"))
}

fn textual(node: &Value) -> bool {
    schema_type_list(&node["type"]).is_some_and(|types| types.contains(&"string"))
}

fn status_column(column: &Value, props: &Value, schema: &Value) -> bool {
    let Some(id) = column["id"].as_str() else { return false };
    let names = ["status", "state", "result", "状态", "结果"];
    let named = [Some(id), column["label"].as_str()].into_iter().flatten()
        .any(|name| names.contains(&name.to_lowercase().as_str()));
    if !named && column["kind"] != "status" { return false; }
    if let Some(rows) = props["rows"].as_array() {
        return rows.iter().any(|row| schema_for(row[id].get("$state"), schema).is_some_and(textual));
    }
    schema_for(props["rowsBinding"].get("$state"), schema)
        .is_some_and(|node| textual(&node["items"]["properties"][id]))
}

fn visual(element: &Value, schema: &Value) -> bool {
    let props = &element["props"];
    let value = schema_for(props["value"].get("$state"), schema);
    match element["type"].as_str() {
        // Element validation already checked the required binding and its row schema.
        Some("Steps" | "Timeline") => true,
        Some("Metric") => numeric(value),
        Some("Progress") => numeric(value)
            && props["max"].as_f64().unwrap_or(1.0) > props["min"].as_f64().unwrap_or(0.0),
        Some("Table") => props["columns"].as_array()
            .is_some_and(|columns| columns.iter().any(|column| status_column(column, props, schema))),
        Some("BarChart" | "LineChart") => props["values"].get("$state").is_some(),
        Some("Distribution") => schema_for(props["values"].get("$state"), schema).is_some_and(|node| node["type"] == "object"),
        _ => false,
    }
}

pub(super) fn validate(
    elements: &Map<String, Value>, reachable: &[String], schema: &Value, series: Option<&Value>,
) -> Result<(), ValidationError> {
    let summary = schema_for(series, schema);
    if summary.is_some_and(|node| node["type"] == "array" && numeric(node.get("items"))) { return Ok(()); }
    let mut live = false;
    for id in reachable {
        let element = &elements[id];
        if visual(element, schema) { return Ok(()); }
        live |= has_live_state_binding(&element["props"]);
    }
    let message = if live {
        "Display cards require a state-backed series, progress, numeric metric or status table"
    } else {
        "no live state is bound; a card with only static content is a message — use hiboss send"
    };
    Err(error("invalid_spec", "/spec/elements", message))
}
