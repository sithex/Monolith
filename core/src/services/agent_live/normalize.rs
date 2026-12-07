//! Convert selected Habby sources into the view's fields and apply collection
//! bounds. QML completes date parsing and UTF-16 display truncation.

use super::select::{js_space, keys_in_js_order};
use serde_json::{json, Map, Value};

fn text(value: &Value) -> Option<&str> {
    value.as_str()
}

fn number(value: &Value) -> Option<f64> {
    value.as_f64()
}

fn date(value: &Value) -> &Value {
    if value.is_number() || value.is_string() {
        value
    } else {
        &Value::Null
    }
}

fn array(value: &Value) -> impl DoubleEndedIterator<Item = &Value> {
    value.as_array().into_iter().flatten()
}

fn object<T>(value: &Value, map: impl FnOnce(&Value) -> T) -> Option<T> {
    value.is_object().then(|| map(value))
}

fn truthy(value: &Value) -> bool {
    match value {
        Value::Null => false,
        Value::Bool(value) => *value,
        Value::Number(_) => value.as_f64().is_some_and(|n| n != 0.0),
        Value::String(s) => !s.is_empty(),
        _ => true,
    }
}

fn breakdown(value: &Value) -> Option<Vec<Value>> {
    let rows: Vec<_> = if let Some(object) = value.as_object() {
        keys_in_js_order(object)
            .into_iter()
            .filter_map(|(label, value)| {
                let tokens = number(value).or_else(|| number(&value["tokens"]))?;
                Some(json!({ "label": label.replace('_', " "), "tokens": tokens }))
            })
            .take(12)
            .collect()
    } else {
        array(value)
            .filter_map(|row| {
                let label = text(&row["label"])
                    .or_else(|| text(&row["name"]))
                    .or_else(|| text(&row["category"]))?;
                let tokens = number(&row["tokens"]).or_else(|| number(&row["value"]))?;
                (!label.is_empty()).then(|| json!({ "label": label, "tokens": tokens }))
            })
            .take(12)
            .collect()
    };
    (!rows.is_empty()).then_some(rows)
}

fn tools(value: &Value) -> Vec<Value> {
    let mut rows: Vec<_> = if let Some(object) = value.as_object() {
        keys_in_js_order(object)
            .into_iter()
            .filter_map(|(name, count)| {
                let n = number(count)
                    .or_else(|| number(&count["count"]))
                    .or_else(|| number(&count["n"]))?;
                Some((name.as_str(), n))
            })
            .collect()
    } else {
        array(value)
            .filter_map(|row| {
                let name = text(&row["name"]).or_else(|| text(&row["tool"]))?;
                let n = number(&row["count"]).or_else(|| number(&row["n"]))?;
                (!name.is_empty()).then_some((name, n))
            })
            .collect()
    };
    rows.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
    rows.into_iter()
        .map(|(name, n)| json!({ "name": name, "n": n }))
        .collect()
}

fn totals(row: &Value) -> Value {
    json!({
        "calls": number(&row["calls"]).or_else(|| number(&row["api_calls"])),
        "input": number(&row["input"]), "output": number(&row["output"]),
        "cacheRead": number(&row["cache_read"]), "cacheWrite": number(&row["cache_write"]),
        "cost": number(&row["cost_usd"]),
        "tools": number(&row["tools"]).or_else(|| number(&row["tool_calls"])),
    })
}

fn session(s: &Value) -> Value {
    let mut steps: Vec<_> = array(&s["steps"])
        .rev()
        .filter_map(|row| {
            let tool = text(&row["tool"])?;
            let status = match row["status"].as_str() {
                Some("error") => "error",
                Some("running") => "running",
                _ => "ok",
            };
            Some(json!({ "tool": tool, "status": status, "ms": number(&row["ms"]) }))
        })
        .take(5)
        .collect();
    steps.reverse();
    let mut prompts: Vec<_> = array(&s["prompt_history"])
        .rev()
        .filter_map(number)
        .take(10)
        .collect();
    prompts.reverse();
    let agents: Vec<_> = array(&s["subagents"]).filter(|a| a.is_object()).take(30).enumerate().map(|(i, a)| {
        let id = text(&a["session_id"]).or_else(|| text(&a["id"])).map_or_else(|| i.to_string(), str::to_owned);
        json!({
            "id": id, "goal": text(&a["goal"]), "role": text(&a["role"]),
            "model": text(&a["model"]), "status": text(&a["status"]),
            "startedAt": date(&a["started_at"]), "ms": number(&a["ms"]), "tools": number(&a["tools"]),
            "input": number(&a["input"]), "output": number(&a["output"]),
            "cacheRead": number(&a["cache_read"]), "cacheWrite": number(&a["cache_write"]), "cost": number(&a["cost_usd"]),
        })
    }).collect();
    let turn = object(&s["turn"], |t| {
        json!({
            "startedAt": date(&t["started_at"]), "calls": number(&t["calls"]),
            "input": number(&t["input"]), "output": number(&t["output"]),
            "cacheRead": number(&t["cache_read"]), "cacheWrite": number(&t["cache_write"]),
            "cost": number(&t["cost_usd"]),
        })
    });
    let current_tool = text(&s["current_tool"]["name"]).map(|name| {
        json!({ "name": name, "preview": text(&s["current_tool"]["preview"]), "startedAt": date(&s["current_tool"]["started_at"]) })
    });
    let last_call = object(&s["last_call"], |c| {
        json!({
            "input": number(&c["in"]), "output": number(&c["out"]),
            "cacheRead": number(&c["cache_read"]), "cacheWrite": number(&c["cache_write"]),
            "prompt": number(&c["prompt"]), "ttfbMs": number(&c["ttfb_ms"]),
            "latencyMs": number(&c["latency_ms"]), "at": date(&c["at"]),
        })
    });
    let context = object(&s["context"], |c| {
        json!({
            "used": number(&c["used"]), "max": number(&c["max"]), "pct": number(&c["pct"]),
            "estimated": truthy(&c["estimated"]), "breakdown": breakdown(&c["breakdown"]),
        })
    });
    let waiting = object(
        &s["waiting"],
        |w| json!({ "kind": text(&w["kind"]).unwrap_or("input"), "since": date(&w["since"]) }),
    );
    let background = object(
        &s["background"],
        |b| json!({ "calls": number(&b["calls"]), "cost": number(&b["cost_usd"]), "tools": number(&b["tool_calls"]) }),
    );
    let tool_counts = if s["tools_by_name"].is_null() {
        &s["totals"]["tools_by_name"]
    } else {
        &s["tools_by_name"]
    };
    let started = if s["started_at"].is_null() {
        &s["first_seen"]
    } else {
        &s["started_at"]
    };
    let aggregates = object(&s["session"], totals).or_else(|| object(&s["totals"], totals));
    let mut normalized = json!({
        "status": text(&s["status"]).filter(|v| matches!(*v, "idle" | "thinking" | "tool" | "waiting" | "compacting" | "error")),
        "model": text(&s["model"]), "turn": turn, "currentTool": current_tool,
        "steps": steps, "lastCall": last_call, "context": context, "waiting": waiting,
        "subagents": agents, "compressions": number(&s["compressions"]),
        "parentSessionId": text(&s["parent_session_id"]).or_else(|| text(&s["parent"])),
        "role": text(&s["role"]), "goal": text(&s["goal"]),
        "startedAt": date(started), "toolsByName": tools(tool_counts), "totals": aggregates,
        "turns": number(&s["turns"]).or_else(|| number(&s["turn_count"])),
        "background": background, "promptHistory": prompts,
        "continuedTo": text(&s["continued_to"]), "continuedFrom": text(&s["continued_from"]),
    });
    // A sparse snapshot can contain many metadata-only session rows. Avoid
    // multiplying their size with defaults the renderer already knows.
    if let Some(fields) = normalized.as_object_mut() {
        fields.retain(|_, value| !value.is_null() && !value.as_array().is_some_and(Vec::is_empty));
    }
    normalized
}

pub(super) fn snapshot(raw: &Value) -> Value {
    if !raw.is_object() {
        return Value::Null;
    }
    let sessions: Map<String, Value> = raw["sessions"]
        .as_object()
        .into_iter()
        .flatten()
        .filter(|(_, row)| row.is_object())
        .map(|(id, row)| (id.clone(), session(row)))
        .collect();
    json!({ "pid": number(&raw["pid"]), "writtenAt": date(&raw["written_at"]), "sessions": sessions })
}

pub(super) fn plan(raw: &Value) -> Option<Value> {
    if !raw.is_object() {
        return None;
    }
    let provider = match raw.get("provider") {
        None => "anthropic",
        Some(p) => p
            .as_str()
            .filter(|p| matches!(*p, "anthropic" | "openai-codex"))?,
    };
    let windows: Vec<_> = array(&raw["windows"]).filter_map(|w| {
        let pct = number(&w["used_percent"]).filter(|pct| *pct >= 0.0)?;
        let scope = text(&w["scope"]);
        let label = text(&w["label"]).or(scope).unwrap_or("window");
        Some(json!({ "label": label, "pct": pct, "resetAt": date(&w["reset_at"]), "scope": scope }))
    }).take(6).collect();
    let details: Vec<_> = array(&raw["details"])
        .filter_map(text)
        .filter(|d| !d.trim_matches(js_space).is_empty())
        .take(4)
        .collect();
    Some(json!({
        "provider": provider, "fetchedAt": date(&raw["fetched_at"]), "windows": windows,
        "unavailable": text(&raw["unavailable_reason"]), "details": details,
    }))
}

pub(super) fn plans(raw: &Value) -> Value {
    match raw.as_array() {
        Some(values) => json!(values.iter().filter_map(plan).collect::<Vec<_>>()),
        None => json!(plan(raw).into_iter().collect::<Vec<_>>()),
    }
}
