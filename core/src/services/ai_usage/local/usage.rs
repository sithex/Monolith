//! `local.usage`: filterable fact rows for the AI Stats Usage view.
//!
//! Rows are keyed by (bucket, environment, provider, model) and are aggregated by one pure JS
//! function in the front end, so changing a filter never needs a new poll. Buckets are
//! session-start cohorts (the same basis as `dashboard`), not per-call ledgers.
use super::*;

const HOURS: usize = 24;
const DAYS: i64 = 90;
pub(super) const ROW_LIMIT: usize = 3000;
pub(super) const SESSION_LIMIT: usize = 500;
const TITLE_LIMIT: usize = 80;

/// Flat list prices in USD per million tokens: (model substring, input, cache read), from
/// the Anthropic pricing page (checked 2026-12). First match wins, so longer ids come first.
/// Haiku 5.5 is priced by prompt length per request, which session totals cannot recover,
/// so it stays unpriced; every model not listed is unpriced.
const PRICES: [(&str, f64, f64); 12] = [
    ("fable-5-2", 8.0, 0.2),
    ("opus-5-5", 4.0, 0.2),
    ("opus-5", 5.0, 0.5),
    ("opus-4-8", 5.0, 0.5),
    ("opus-4-7", 5.0, 0.5),
    ("opus-4-6", 5.0, 0.5),
    ("opus-4-5", 5.0, 0.5),
    ("sonnet-5-5", 2.0, 0.1),
    ("sonnet-5", 2.0, 0.2),
    ("sonnet-4", 3.0, 0.3),
    ("haiku-4-5", 1.0, 0.1),
    ("3-5-sonnet", 3.0, 0.3),
];

fn price(model: &str) -> Option<(f64, f64)> {
    let name = model.to_lowercase();
    PRICES
        .iter()
        .find(|(key, ..)| name.contains(key))
        .map(|&(_, input, read)| (input, read))
}

/// Hermes `sessions.source` to environment id.
fn environment(source: &str) -> &'static str {
    match source.to_lowercase().as_str() {
        "cli" | "tui" => "cli",
        "local" | "gui" | "desktop" => "desktop",
        _ => "hermes",
    }
}

fn provider(billing: &str, model: &str) -> &'static str {
    let name = format!("{billing} {model}").to_lowercase();
    if name.contains("gemini") || name.contains("antigravity") {
        "antigravity"
    } else {
        family(billing, model)
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Billing {
    Priced,
    Included,
    Unpriced,
}

fn billing(status: Option<&str>, cost: Option<f64>) -> Billing {
    match status.map(str::to_lowercase).as_deref() {
        Some("estimated" | "actual") => Billing::Priced,
        Some("included") => Billing::Included,
        Some(_) => Billing::Unpriced,
        None if cost.is_some_and(|c| c > 0.0) => Billing::Priced,
        None => Billing::Unpriced,
    }
}

#[derive(Default)]
struct Cell {
    /// Distinct sessions: 1 on the session's first part only, so sums over rows never inflate.
    sessions: u64,
    priced: u64,
    included: u64,
    /// Per-model counts for the model rows (a multi-model session is in each of its model rows).
    model_sessions: u64,
    model_priced: u64,
    model_included: u64,
    calls: f64,
    input: f64,
    cache_read: f64,
    cache_write: f64,
    output: f64,
    reasoning: f64,
    cost: f64,
}

struct Brief {
    start: f64,
    last: Option<f64>,
    env: &'static str,
    provider: &'static str,
    model: String,
    title: String,
    project: String,
    cost: Option<f64>,
    /// Some part has a price and some part has none.
    partial: bool,
    /// No part is priced or unpriced; every part is billed as included in a plan.
    included: bool,
    tokens: [f64; 4],
    calls: f64,
}

fn real(row: &Row<'_>, field: &str) -> rusqlite::Result<Option<f64>> {
    Ok(clean(row.get_ref(field)?).map(Number::real))
}

fn cell(row: &Row<'_>, status: Option<&str>) -> rusqlite::Result<Option<Cell>> {
    let calls = real(row, "api_call_count")?.unwrap_or(0.0);
    if calls <= 0.0 {
        return Ok(None);
    }
    let cost = real(row, "actual_cost_usd")?
        .filter(|c| *c > 0.0)
        .or(real(row, "estimated_cost_usd")?);
    let kind = billing(status, cost);
    Ok(Some(Cell {
        model_sessions: 1,
        model_priced: u64::from(kind == Billing::Priced),
        model_included: u64::from(kind == Billing::Included),
        calls,
        input: real(row, "input_tokens")?.unwrap_or(0.0),
        cache_read: real(row, "cache_read_tokens")?.unwrap_or(0.0),
        cache_write: real(row, "cache_write_tokens")?.unwrap_or(0.0),
        output: real(row, "output_tokens")?.unwrap_or(0.0),
        reasoning: real(row, "reasoning_tokens")?.unwrap_or(0.0),
        cost: if kind == Billing::Priced {
            cost.unwrap_or(0.0)
        } else {
            0.0
        },
        ..Cell::default()
    }))
}

type Part = (String, String, Cell);
type Key = (usize, &'static str, &'static str, String);

fn add(cells: &mut BTreeMap<Key, Cell>, key: Key, c: &Cell) {
    let t = cells.entry(key).or_default();
    t.sessions += c.sessions;
    t.priced += c.priced;
    t.included += c.included;
    t.model_sessions += c.model_sessions;
    t.model_priced += c.model_priced;
    t.model_included += c.model_included;
    t.calls += c.calls;
    t.input += c.input;
    t.cache_read += c.cache_read;
    t.cache_write += c.cache_write;
    t.output += c.output;
    t.reasoning += c.reasoning;
    t.cost += c.cost;
}

fn round(value: f64) -> Value {
    if value.fract() == 0.0 && value.abs() < 9.0e15 {
        json!(value as i64)
    } else {
        json!((value * 1e6).round() / 1e6)
    }
}

fn row_json(key: &Key, c: &Cell) -> Value {
    let savings = price(&key.3).map(|(input, read)| c.cache_read * (input - read) / 1e6);
    json!({"b": key.0, "env": key.1, "provider": key.2, "model": key.3,
        "sessions": c.sessions, "modelSessions": c.model_sessions, "calls": round(c.calls), "input": round(c.input),
        "cacheRead": round(c.cache_read), "cacheWrite": round(c.cache_write),
        "output": round(c.output), "reasoning": round(c.reasoning),
        "costUsd": if c.model_priced > 0 { round(c.cost) } else { Value::Null },
        "priced": c.priced, "included": c.included,
        "modelPriced": c.model_priced, "modelIncluded": c.model_included,
        "cacheSavingsUsd": savings.map_or(Value::Null, round)})
}

fn rows_json(cells: &BTreeMap<Key, Cell>, limit: usize) -> (Vec<Value>, bool) {
    let mut keys: Vec<_> = cells.iter().collect();
    // On overflow keep the rows with the most output, then restore bucket order.
    let truncated = keys.len() > limit;
    if truncated {
        keys.sort_by(|a, b| descending(a.1.output, b.1.output));
        keys.truncate(limit);
        keys.sort_by(|a, b| a.0.cmp(b.0));
    }
    (
        keys.iter().map(|(k, c)| row_json(k, c)).collect(),
        truncated,
    )
}

#[allow(clippy::too_many_arguments)]
pub(super) fn build(
    conn: &Connection,
    now: f64,
    today: Date,
    tz: &TimeZone,
    columns: &HashSet<String>,
    detailed: bool,
    deadline: Instant,
    limits: (usize, usize),
) -> Result<Value> {
    let (row_limit, session_limit) = limits;
    let session_by_cost = session_limit * 3 / 5;
    let first = first_day(today, DAYS)?;
    let day_cutoff = midnight(first, tz)?;
    let hour_cutoff = now - DAY;
    let optional = optional_columns(
        columns,
        &["source", "cost_status", "cwd", "title", "last_activity_at"],
    );
    let mut stmt = conn.prepare(&format!(
        "SELECT id, model, billing_provider, started_at, {optional}, {} FROM sessions
         WHERE started_at >= ? AND started_at <= ?",
        select_fields("")
    ))?;
    let mut details: HashMap<String, Vec<Part>> = HashMap::new();
    if detailed {
        let mut cols = HashSet::new();
        let mut info = conn.prepare("PRAGMA table_info(session_model_usage)")?;
        for name in info.query_map([], |r| r.get::<_, String>(1))? {
            cols.insert(name?);
        }
        let status = if cols.contains("cost_status") {
            "u.cost_status"
        } else {
            "NULL"
        };
        let mut d = conn.prepare(&format!(
            "SELECT u.session_id, u.model, u.billing_provider, {status} AS cost_status, {}
             FROM session_model_usage u JOIN sessions s ON s.id=u.session_id
             WHERE s.started_at >= ? AND s.started_at <= ?",
            select_fields("u.")
        ))?;
        let mut q = d.query([day_cutoff.min(hour_cutoff), now])?;
        while let Some(row) = q.next()? {
            let status: Option<String> = row.get("cost_status")?;
            if let Some(c) = cell(row, status.as_deref())? {
                details.entry(row.get("session_id")?).or_default().push((
                    text(row, "model", "Unknown model")?,
                    text(row, "billing_provider", "")?,
                    c,
                ));
            }
        }
    }
    let mut hourly: BTreeMap<Key, Cell> = BTreeMap::new();
    let mut daily: BTreeMap<Key, Cell> = BTreeMap::new();
    let mut briefs = Vec::new();
    let (mut empty_sessions, mut sessions_seen) = (0u64, 0u64);
    let mut q = stmt.query([day_cutoff.min(hour_cutoff), now])?;
    while let Some(row) = q.next()? {
        check_deadline(deadline)?;
        let start = started(row)?.real();
        let source = text(row, "source", "")?;
        let env = environment(&source);
        let status: Option<String> = row.get("cost_status")?;
        let id: Option<String> = row.get("id")?;
        let whole = cell(row, status.as_deref())?;
        sessions_seen += 1;
        let Some(whole) = whole else {
            empty_sessions += 1;
            continue;
        };
        let model = text(row, "model", "Unknown model")?;
        let billing_name = text(row, "billing_provider", "")?;
        let mut parts: Vec<Part> = match id.as_ref().and_then(|i| details.remove(i)) {
            Some(rows) => rows,
            None => vec![(model.clone(), billing_name.clone(), whole)],
        };
        // Count the session once, on its first part: priced if any part is, else included.
        let any = |f: fn(&Cell) -> u64| parts.iter().any(|(_, _, c)| f(c) > 0);
        let (priced, included) = (any(|c| c.model_priced), any(|c| c.model_included));
        let owner = &mut parts[0].2;
        owner.sessions = 1;
        owner.priced = u64::from(priced);
        owner.included = u64::from(!priced && included);
        let day = local_date(start, tz)?;
        let day_index = (day - first).get_days();
        // The window is (now-24h, now]; a session starting exactly now belongs to the last bin.
        let hour_index = ((start - hour_cutoff) / 3600.0)
            .floor()
            .min(HOURS as f64 - 1.0);
        for (m, b, c) in &parts {
            let p = provider(b, m);
            if start >= day_cutoff && (0..DAYS as i32).contains(&day_index) {
                add(&mut daily, (day_index as usize, env, p, m.clone()), c);
            }
            if start >= hour_cutoff && (0.0..HOURS as f64).contains(&hour_index) {
                add(&mut hourly, (hour_index as usize, env, p, m.clone()), c);
            }
        }
        if start >= day_cutoff {
            let sum = |f: fn(&Cell) -> f64| parts.iter().map(|(_, _, c)| f(c)).sum::<f64>();
            let cost = parts
                .iter()
                .filter(|(_, _, c)| c.model_priced > 0)
                .map(|(_, _, c)| c.cost)
                .reduce(|a, b| a + b);
            let unknown = parts
                .iter()
                .any(|(_, _, c)| c.model_priced == 0 && c.model_included == 0);
            // The session row carries the dominant model; detail rows only refine totals.
            briefs.push(Brief {
                start,
                last: real(row, "last_activity_at")?,
                env,
                provider: provider(&billing_name, &model),
                title: truncate(&text(row, "title", "")?, TITLE_LIMIT),
                project: project(row)?,
                model,
                cost,
                partial: cost.is_some() && unknown,
                included: cost.is_none() && !unknown,
                tokens: [
                    sum(|c| c.input),
                    sum(|c| c.output),
                    sum(|c| c.cache_read),
                    sum(|c| c.cache_write),
                ],
                calls: sum(|c| c.calls),
            });
        }
    }
    let (hourly_rows, hourly_truncated) = rows_json(&hourly, row_limit);
    let (daily_rows, daily_truncated) = rows_json(&daily, row_limit);
    let hours: Vec<Value> = (0..HOURS)
        .map(|i| json!(hour_cutoff + i as f64 * 3600.0))
        .collect();
    let mut day_list = Vec::new();
    let mut date = first;
    while date <= today {
        day_list.push(json!({"date": date.to_string(), "startS": midnight(date, tz)?}));
        date = date.checked_add(Span::new().days(1))?;
    }
    let total_sessions = briefs.len();
    let mut order: Vec<usize> = (0..briefs.len()).collect();
    order.sort_by(|&a, &b| {
        descending(
            briefs[a].cost.unwrap_or(-1.0),
            briefs[b].cost.unwrap_or(-1.0),
        )
    });
    let mut keep: HashSet<usize> = order.iter().take(session_by_cost).copied().collect();
    order.sort_by(|&a, &b| descending(briefs[a].start, briefs[b].start));
    for &i in &order {
        if keep.len() >= session_limit {
            break;
        }
        keep.insert(i);
    }
    let mut keep: Vec<usize> = keep.into_iter().collect();
    keep.sort_by(|&a, &b| descending(briefs[a].start, briefs[b].start));
    let sessions: Vec<Value> = keep
        .iter()
        .map(|&i| {
            let s = &briefs[i];
            json!({"startedAtS": s.start, "env": s.env, "provider": s.provider, "model": s.model,
                "title": s.title, "project": s.project, "costUsd": s.cost.map_or(Value::Null, round),
                "costPartial": s.partial, "included": s.included,
                "input": round(s.tokens[0]), "output": round(s.tokens[1]),
                "cacheRead": round(s.tokens[2]), "cacheWrite": round(s.tokens[3]),
                "calls": round(s.calls),
                "durationS": s.last.map_or(Value::Null, |l| round((l - s.start).max(0.0)))})
        })
        .collect();
    Ok(json!({
        "basis": BASIS,
        "generatedAtS": now,
        "hours": hours,
        "days": day_list,
        "hourly": hourly_rows,
        "daily": daily_rows,
        "sessions": sessions,
        "sessionsTruncated": total_sessions > sessions.len(),
        "rowsTruncated": hourly_truncated || daily_truncated,
        "sessionCount": sessions_seen,
        "emptySessions": empty_sessions,
        "note": "Rows are session-start cohorts. costUsd sums priced sessions only (null when none are priced); cacheSavingsUsd is null for models without a verified price."
    }))
}
