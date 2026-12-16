//! `local.usage`: filterable fact rows for the AI Stats Usage view.
//!
//! Rows are keyed by (bucket, environment, provider, source, model) and are aggregated by one
//! pure JS function in the front end, so changing a filter never needs a new poll. Buckets are
//! session-start cohorts (the same basis as `dashboard`), not per-call ledgers.
use super::*;

const HOURS: usize = 24;
pub(super) const ROW_LIMIT: usize = 3000;
pub(super) const SESSION_LIMIT: usize = 500;
const TITLE_LIMIT: usize = 80;

#[derive(Default)]
pub(super) struct NativePart {
    pub(super) model: String,
    pub(super) calls: f64,
    pub(super) input: f64,
    pub(super) cache_read: f64,
    pub(super) cache_write: f64,
    pub(super) cache_write_1h: f64,
    pub(super) output: f64,
    pub(super) reasoning: f64,
}

pub(super) struct NativeSession {
    pub(super) start: f64,
    pub(super) last: Option<f64>,
    pub(super) env: &'static str,
    pub(super) provider: &'static str,
    pub(super) source: &'static str,
    pub(super) title: String,
    pub(super) project: String,
    pub(super) parts: Vec<NativePart>,
}

struct ModelPrice {
    key: &'static str,
    input: f64,
    cache_read: f64,
    output: Option<f64>,
}

const fn p(key: &'static str, input: f64, cache_read: f64, output: Option<f64>) -> ModelPrice {
    ModelPrice {
        key,
        input,
        cache_read,
        output,
    }
}

/// Flat list prices in USD per million tokens (checked 2026-12). First match wins, so longer ids
/// come first. Every model not listed (or lacking a verified output price for native estimates)
/// stays unpriced (`null`, never `0`).
///
/// Sources:
/// - Anthropic: https://platform.claude.com/docs/en/about-claude/pricing (Haiku 5.5 is omitted
///   because it is priced by per-request prompt length, which session totals cannot recover)
/// - OpenAI: https://openai.com/api/pricing (standard-tier <= 272K context list prices)
/// - Google Gemini: https://ai.google.dev/gemini-api/docs/pricing (`gemini-3.8-flash` uses
///   2026-12 introductory rates; standard $1.50/$0.15/$7.50 takes effect 2027-01-01)
const PRICES: [ModelPrice; 26] = [
    // Anthropic
    p("fable-5-2", 8.0, 0.2, Some(40.0)),
    p("opus-5-5", 4.0, 0.2, Some(20.0)),
    p("opus-5", 5.0, 0.5, Some(25.0)),
    p("opus-4-8", 5.0, 0.5, Some(25.0)),
    p("opus-4-7", 5.0, 0.5, Some(25.0)),
    p("opus-4-6", 5.0, 0.5, Some(25.0)),
    p("opus-4-5", 5.0, 0.5, Some(25.0)),
    p("sonnet-5-5", 2.0, 0.1, Some(10.0)),
    p("sonnet-5", 2.0, 0.2, Some(10.0)),
    p("sonnet-4", 3.0, 0.3, Some(15.0)),
    p("haiku-4-5", 1.0, 0.1, Some(5.0)),
    p("3-5-sonnet", 3.0, 0.3, Some(15.0)),
    // OpenAI
    p("gpt-6.3-astra", 8.0, 0.4, Some(40.0)),
    p("gpt-6.2-astra", 8.0, 0.4, Some(40.0)),
    p("gpt-6.2-sol", 2.0, 0.1, Some(10.0)),
    p("gpt-6.1-sol", 2.0, 0.1, Some(10.0)),
    p("gpt-6.1-terra", 1.0, 0.05, Some(5.0)),
    p("gpt-6-luna", 0.10, 0.01, Some(0.50)),
    p("gpt-5.3-codex", 1.75, 0.175, Some(14.0)),
    p("gpt-5-mini", 0.25, 0.025, Some(2.0)),
    p("gpt-5-nano", 0.05, 0.005, Some(0.40)),
    p("gpt-5", 1.25, 0.125, Some(10.0)),
    p("gpt-4o-mini", 0.15, 0.075, Some(0.60)),
    p("gpt-4.1", 2.0, 0.50, Some(8.0)),
    // Google Gemini
    p("gemini-4-hydrogen", 1.50, 0.075, Some(7.50)),
    p("gemini-3.8-flash", 0.75, 0.075, Some(3.75)),
];

fn lookup_price(model: &str) -> Option<&'static ModelPrice> {
    let name = model.to_lowercase();
    PRICES.iter().find(|entry| name.contains(entry.key))
}

// Native Claude transcripts report direct model IDs. Do not let a substring
// (e.g. "opus-5" in a future "opus-5-9") silently price an unknown model.
fn model_price(source: &str, model: &str) -> Option<&'static ModelPrice> {
    if source != "claude-code" {
        return lookup_price(model);
    }
    let name = model.strip_suffix("[1m]").unwrap_or(model);
    let name = name.strip_prefix("claude-")?;
    let name = match name.rsplit_once('-') {
        Some((base, date)) if date.len() == 8 && date.bytes().all(|b| b.is_ascii_digit()) => base,
        _ => name,
    };
    let key = match name {
        "sonnet-4-5" | "sonnet-4-6" => "sonnet-4",
        _ if name.starts_with("gpt") || name.starts_with("gemini") => return None,
        _ => name,
    };
    PRICES.iter().find(|p| p.key == key)
}

fn estimate_cost(source: &str, part: &NativePart) -> Option<f64> {
    let p = model_price(source, &part.model)?;
    // Anthropic standard cache writes are 1.25x input for 5m and 2x for 1h.
    // The 1h counter is a subset of cache_creation_input_tokens.
    let writes = if source == "claude-code" {
        ((part.cache_write - part.cache_write_1h) * 1.25 + part.cache_write_1h * 2.0) * p.input
    } else {
        0.0
    };
    Some(
        (part.input * p.input + part.cache_read * p.cache_read + part.output * p.output? + writes)
            / 1_000_000.0,
    )
}

/// Hermes `sessions.source` to environment id.
fn environment(source: &str) -> &'static str {
    match source.to_lowercase().as_str() {
        "cli" | "tui" => "cli",
        "local" | "gui" | "desktop" => "desktop",
        _ => "hermes",
    }
}

/// Hermes `billing_provider + model` to provider family. Billing provider wins first so an
/// OpenRouter-routed Claude/DeepSeek row stays `"openrouter"`. Only explicit Antigravity entries
/// map to `"antigravity"`; non-Antigravity Gemini endpoints (e.g. Google AI Studio) fall through
/// to `"other"` so they never mix with native Antigravity quota usage.
fn provider(billing: &str, model: &str) -> &'static str {
    let b = billing.to_lowercase();
    let m = model.to_lowercase();
    if b.contains("openrouter") {
        "openrouter"
    } else if b.contains("antigravity") || m.contains("antigravity") {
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
    source: &'static str,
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

/// Model part with resolved `(model, provider, cell)`.
type Part = (String, &'static str, Cell);
type Key<B = usize> = (B, &'static str, &'static str, &'static str, String);

fn add<B: Ord>(cells: &mut BTreeMap<Key<B>, Cell>, key: Key<B>, c: &Cell) {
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

fn row_json<B>(key: &Key<B>, c: &Cell, bucket: usize) -> Value {
    // OpenRouter routes are priced by the gateway's recorded cost, never by the direct list table.
    let savings = if key.2 == "openrouter" {
        None
    } else {
        model_price(key.3, &key.4).map(|p| c.cache_read * (p.input - p.cache_read) / 1e6)
    };
    json!({"b": bucket, "env": key.1, "provider": key.2, "source": key.3, "model": key.4,
        "sessions": c.sessions, "modelSessions": c.model_sessions, "calls": round(c.calls), "input": round(c.input),
        "cacheRead": round(c.cache_read), "cacheWrite": round(c.cache_write),
        "output": round(c.output), "reasoning": round(c.reasoning),
        "costUsd": if c.model_priced > 0 { round(c.cost) } else { Value::Null },
        "priced": c.priced, "included": c.included,
        "modelPriced": c.model_priced, "modelIncluded": c.model_included,
        "cacheSavingsUsd": savings.map_or(Value::Null, round)})
}

fn rows_json<B: Ord + Copy>(
    cells: &BTreeMap<Key<B>, Cell>,
    limit: usize,
    index: impl Fn(B) -> usize,
) -> (Vec<Value>, bool) {
    let mut keys: Vec<_> = cells.iter().collect();
    // On overflow keep the rows with the most output, then restore bucket order.
    let truncated = keys.len() > limit;
    if truncated {
        keys.sort_by(|a, b| descending(a.1.output, b.1.output));
        keys.truncate(limit);
        keys.sort_by(|a, b| a.0.cmp(b.0));
    }
    (
        keys.iter()
            .map(|(k, c)| row_json(k, c, index(k.0)))
            .collect(),
        truncated,
    )
}

// Read the complete date-ordered keys before applying the IPC safety limits.
fn coverage(daily: &BTreeMap<Key<Date>, Cell>, archive_gap: bool) -> Value {
    let mut result = Map::new();
    for (name, source) in [
        ("hermes", "hermes"),
        ("codex", "codex-cli"),
        ("antigravity", "antigravity"),
        ("claude-code", "claude-code"),
    ] {
        let mut dates = daily.keys().filter(|k| k.3 == source).map(|k| k.0);
        let first = dates.next();
        let last = dates.next_back().or(first);
        let note = match name {
            _ if first.is_none() => Some("not found"),
            "claude-code" => Some("Claude Code keeps ~30 days of logs by default"),
            "codex" if archive_gap => Some("Some compressed Codex logs could not be read"),
            _ => None,
        };
        result.insert(
            name.into(),
            json!({
                "firstDay": first.map(|d| d.to_string()),
                "lastDay": last.map(|d| d.to_string()),
                "note": note,
            }),
        );
    }
    Value::Object(result)
}

#[allow(clippy::too_many_arguments)]
fn record_session(
    start: f64,
    last: Option<f64>,
    env: &'static str,
    source: &'static str,
    main_provider: &'static str,
    main_model: String,
    title: String,
    project: String,
    mut parts: Vec<Part>,
    hour_cutoff: f64,
    tz: &TimeZone,
    daily: &mut BTreeMap<Key<Date>, Cell>,
    hourly: &mut BTreeMap<Key, Cell>,
    briefs: &mut Vec<Brief>,
) -> Result<()> {
    if parts.is_empty() {
        return Ok(());
    }
    // Count the session once, on its first part: priced if any part is, else included.
    let any = |f: fn(&Cell) -> u64| parts.iter().any(|(_, _, c)| f(c) > 0);
    let (priced, included) = (any(|c| c.model_priced), any(|c| c.model_included));
    let owner = &mut parts[0].2;
    owner.sessions = 1;
    owner.priced = u64::from(priced);
    owner.included = u64::from(!priced && included);
    let day = local_date(start, tz)?;
    // The window is (now-24h, now]; a session starting exactly now belongs to the last bin.
    let hour_index = ((start - hour_cutoff) / 3600.0)
        .floor()
        .min(HOURS as f64 - 1.0);
    for (m, p, c) in &parts {
        add(daily, (day, env, *p, source, m.clone()), c);
        if start >= hour_cutoff && (0.0..HOURS as f64).contains(&hour_index) {
            add(hourly, (hour_index as usize, env, *p, source, m.clone()), c);
        }
    }
    let sum = |f: fn(&Cell) -> f64| parts.iter().map(|(_, _, c)| f(c)).sum::<f64>();
    let cost = parts
        .iter()
        .filter(|(_, _, c)| c.model_priced > 0)
        .map(|(_, _, c)| c.cost)
        .reduce(|a, b| a + b);
    let unknown = parts
        .iter()
        .any(|(_, _, c)| c.model_priced == 0 && c.model_included == 0);
    briefs.push(Brief {
        start,
        last,
        env,
        provider: main_provider,
        source,
        title,
        project,
        model: main_model,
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
    Ok(())
}

#[allow(clippy::too_many_arguments)]
pub(super) fn build(
    conn: &Connection,
    now: f64,
    today: Date,
    tz: &TimeZone,
    columns: &HashSet<String>,
    detailed: bool,
    native_sessions: &[NativeSession],
    archive_gap: bool,
    deadline: Instant,
    limits: (usize, usize),
) -> Result<Value> {
    let (row_limit, session_limit) = limits;
    let session_by_cost = session_limit * 3 / 5;
    let hour_cutoff = now - DAY;
    let optional = optional_columns(
        columns,
        &["source", "cost_status", "cwd", "title", "last_activity_at"],
    );
    let mut stmt = conn.prepare(&format!(
        "SELECT id, model, billing_provider, started_at, {optional}, {} FROM sessions
         WHERE started_at >= 0 AND started_at <= ?",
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
             WHERE s.started_at >= 0 AND s.started_at <= ?",
            select_fields("u.")
        ))?;
        let mut q = d.query([now])?;
        while let Some(row) = q.next()? {
            let status: Option<String> = row.get("cost_status")?;
            if let Some(c) = cell(row, status.as_deref())? {
                let m = text(row, "model", "Unknown model")?;
                let b = text(row, "billing_provider", "")?;
                let p = provider(&b, &m);
                details
                    .entry(row.get("session_id")?)
                    .or_default()
                    .push((m, p, c));
            }
        }
    }
    let mut hourly: BTreeMap<Key, Cell> = BTreeMap::new();
    let mut daily: BTreeMap<Key<Date>, Cell> = BTreeMap::new();
    let mut briefs = Vec::new();
    let (mut empty_sessions, mut sessions_seen) = (0u64, 0u64);
    let mut q = stmt.query([now])?;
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
        let main_provider = provider(&billing_name, &model);
        let parts: Vec<Part> = match id.as_ref().and_then(|i| details.remove(i)) {
            Some(rows) => rows,
            None => vec![(model.clone(), main_provider, whole)],
        };
        record_session(
            start,
            real(row, "last_activity_at")?,
            env,
            "hermes",
            main_provider,
            model,
            truncate(&text(row, "title", "")?, TITLE_LIMIT),
            project(row)?,
            parts,
            hour_cutoff,
            tz,
            &mut daily,
            &mut hourly,
            &mut briefs,
        )?;
    }
    for ns in native_sessions {
        check_deadline(deadline)?;
        sessions_seen += 1;
        if ns.parts.is_empty() {
            empty_sessions += 1;
            continue;
        }
        let parts: Vec<Part> = ns
            .parts
            .iter()
            .map(|np| {
                let cost = estimate_cost(ns.source, np);
                (
                    np.model.clone(),
                    ns.provider,
                    Cell {
                        model_sessions: 1,
                        model_priced: u64::from(cost.is_some()),
                        model_included: 0,
                        calls: np.calls,
                        input: np.input,
                        cache_read: np.cache_read,
                        cache_write: np.cache_write,
                        output: np.output,
                        reasoning: np.reasoning,
                        cost: cost.unwrap_or(0.0),
                        ..Cell::default()
                    },
                )
            })
            .collect();
        let main_model = ns
            .parts
            .iter()
            .max_by(|a, b| a.output.total_cmp(&b.output))
            .map_or_else(|| "Unknown model".to_owned(), |p| p.model.clone());
        record_session(
            ns.start,
            ns.last,
            ns.env,
            ns.source,
            ns.provider,
            main_model,
            truncate(&ns.title, TITLE_LIMIT),
            ns.project.clone(),
            parts,
            hour_cutoff,
            tz,
            &mut daily,
            &mut hourly,
            &mut briefs,
        )?;
    }
    let first = daily.keys().next().map_or(today, |key| key.0);
    let (hourly_rows, hourly_truncated) = rows_json(&hourly, row_limit, |hour| hour);
    let (daily_rows, daily_truncated) =
        rows_json(&daily, row_limit, |date| (date - first).get_days() as usize);
    let hours: Vec<Value> = (0..HOURS)
        .map(|i| json!(hour_cutoff + i as f64 * 3600.0))
        .collect();
    let mut day_list = Vec::new();
    let mut date = first;
    while date <= today {
        check_deadline(deadline)?;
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
            json!({"startedAtS": s.start, "env": s.env, "provider": s.provider, "source": s.source, "model": s.model,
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
        "coverage": coverage(&daily, archive_gap),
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
