//! `local.usage`: filterable fact rows for the AI Stats Usage view.
//!
//! Rows are keyed by (bucket, environment, provider, source, model) and are aggregated by one
//! pure JS function in the front end, so changing a filter never needs a new poll. Buckets are
//! session-start cohorts (the same basis as `dashboard`), not per-call ledgers.
use super::*;
use serde::{Deserialize, Serialize};

mod ledger;

const HOURS: usize = 24;
const MAX_AXIS_DAYS: i64 = 365 * 5;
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
    pub(super) id: String,
    pub(super) start: f64,
    pub(super) last: Option<f64>,
    pub(super) env: &'static str,
    pub(super) provider: &'static str,
    pub(super) source: &'static str,
    pub(super) title: String,
    pub(super) preview: Option<String>,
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

/// Flat list prices in USD per million tokens (checked 2026-12). Every model not listed (or lacking a verified output price for native estimates)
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

// Match whole IDs after removing known provider and snapshot decorations.
// A family prefix alone does not establish the rate for another variant.
fn model_price(source: &str, model: &str) -> Option<&'static ModelPrice> {
    let lower = model.to_ascii_lowercase();
    let name = match lower.split_once('/') {
        Some(("anthropic" | "openai" | "google", id)) if source == "hermes" => id,
        _ => lower.as_str(),
    };
    let name = name.strip_suffix("[1m]").unwrap_or(name);
    let key = if let Some(claude) = name.strip_prefix("claude-") {
        let base = match claude.rsplit_once('-') {
            Some((base, date)) if date.len() == 8 && date.bytes().all(|b| b.is_ascii_digit()) => {
                base
            }
            _ => claude.strip_suffix("-thinking").unwrap_or(claude),
        };
        match base {
            "sonnet-4-5" | "sonnet-4-6" => "sonnet-4",
            _ if base.starts_with("gpt") || base.starts_with("gemini") => return None,
            _ => base,
        }
    } else if source == "claude-code" {
        return None;
    } else if name.starts_with("gpt-") {
        name.split_at_checked(name.len().saturating_sub(11))
            .and_then(|(base, suffix)| {
                suffix.strip_prefix('-')?.parse::<Date>().ok()?;
                Some(base)
            })
            .unwrap_or(name)
    } else if name == "gemini-3.8-flash-n" {
        "gemini-3.8-flash"
    } else {
        name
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

#[derive(Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Billing {
    Priced,
    Included,
    Unpriced,
}

fn billing(status: Option<&str>, cost: Option<f64>) -> Billing {
    match status.map(str::to_lowercase).as_deref() {
        Some("estimated" | "actual") if cost.is_some() => Billing::Priced,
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
    subagents: u64,
    messages: f64,
    tools: f64,
    work_sessions: u64,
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
    cache_savings: Option<f64>,
    cached_unpriced: u64,
}

#[derive(PartialEq, Serialize, Deserialize)]
struct Exact(#[serde(with = "ledger::display")] f64);

#[derive(PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(super) struct Session {
    source: String,
    session_id: String,
    #[serde(with = "ledger::display")]
    day: Date,
    #[serde(with = "ledger::display")]
    pub(super) start: f64,
    last: Option<Exact>,
    env: String,
    provider: String,
    model: String,
    title: String,
    project: String,
    parts: Vec<Part>,
    #[serde(default)]
    subagent: bool,
    #[serde(default)]
    messages: Option<f64>,
    #[serde(default)]
    tools: Option<f64>,
    #[serde(skip, default)]
    preview: Option<String>,
}

impl Session {
    fn key(&self) -> (&str, &str) {
        (&self.source, &self.session_id)
    }

    fn resume_id(&self) -> Option<&str> {
        if (self.source == "hermes" && self.session_id.starts_with("anonymous:"))
            || (self.source == "codex-cli" && self.session_id.starts_with("file:"))
        {
            return None;
        }
        Some(&self.session_id)
    }

    fn valid(&self) -> bool {
        matches!(
            self.source.as_str(),
            "hermes" | "codex-cli" | "antigravity" | "claude-code"
        ) && !self.session_id.is_empty()
            && self.start.is_finite()
            && self.start >= 0.0
            && self.last.as_ref().is_none_or(|v| v.0.is_finite())
            && super::local_date(self.start, &TimeZone::UTC)
                .is_ok_and(|utc| (utc - self.day).get_days().abs() <= 1)
            && self.parts.iter().all(|p| {
                p.calls > 0.0
                    && (p.billing == Billing::Priced) == p.cost.is_some()
                    && p.cost
                        .as_ref()
                        .is_none_or(|v| v.0.is_finite() && v.0 >= 0.0)
                    && [p.input, p.output, p.cache_read, p.cache_write, p.reasoning]
                        .iter()
                        .all(|v| *v >= 0.0)
            })
    }
}

#[derive(PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Part {
    model: String,
    provider: String,
    billing: Billing,
    cost: Option<Exact>,
    calls: f64,
    input: f64,
    cache_read: f64,
    cache_write: f64,
    output: f64,
    reasoning: f64,
}

struct Brief<'a> {
    session: &'a Session,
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

fn part(row: &Row<'_>, status: Option<&str>) -> rusqlite::Result<Option<Part>> {
    let calls = real(row, "api_call_count")?.unwrap_or(0.0);
    if calls <= 0.0 {
        return Ok(None);
    }
    let cost = real(row, "actual_cost_usd")?
        .filter(|c| *c > 0.0)
        .or(real(row, "estimated_cost_usd")?);
    let kind = billing(status, cost);
    let model = text(row, "model", "Unknown model")?;
    let provider = provider(&text(row, "billing_provider", "")?, &model);
    Ok(Some(Part {
        model,
        provider: provider.into(),
        billing: kind,
        cost: cost.filter(|_| kind == Billing::Priced).map(Exact),
        calls,
        input: real(row, "input_tokens")?.unwrap_or(0.0),
        cache_read: real(row, "cache_read_tokens")?.unwrap_or(0.0),
        cache_write: real(row, "cache_write_tokens")?.unwrap_or(0.0),
        output: real(row, "output_tokens")?.unwrap_or(0.0),
        reasoning: real(row, "reasoning_tokens")?.unwrap_or(0.0),
    }))
}

type Key<'a, B = usize> = (B, &'a str, &'a str, &'a str, &'a str);
type ProjectKey<'a, B> = (B, &'a str, &'a str, &'a str);

impl Cell {
    fn add_part(&mut self, part: &Part) {
        self.model_sessions += 1;
        self.model_priced += u64::from(part.billing == Billing::Priced);
        self.model_included += u64::from(part.billing == Billing::Included);
        self.calls += part.calls;
        self.input += part.input;
        self.cache_read += part.cache_read;
        self.cache_write += part.cache_write;
        self.output += part.output;
        self.reasoning += part.reasoning;
        self.cost += part.cost.as_ref().map_or(0.0, |v| v.0);
    }

    fn add_session(&mut self, session: &Session, priced: bool, included: bool) {
        self.sessions += 1;
        self.priced += u64::from(priced);
        self.included += u64::from(!priced && included);
        self.subagents += u64::from(session.subagent);
        // A single coverage count describes both workload metrics.
        if let (Some(messages), Some(tools)) = (session.messages, session.tools) {
            self.work_sessions += 1;
            self.messages += messages;
            self.tools += tools;
        }
    }

    fn add_cell(&mut self, other: &Cell, source: &str, provider: &str, model: &str) {
        self.sessions += other.sessions;
        self.priced += other.priced;
        self.included += other.included;
        self.subagents += other.subagents;
        self.messages += other.messages;
        self.tools += other.tools;
        self.work_sessions += other.work_sessions;
        self.model_sessions += other.model_sessions;
        self.model_priced += other.model_priced;
        self.model_included += other.model_included;
        self.calls += other.calls;
        self.input += other.input;
        self.cache_read += other.cache_read;
        self.cache_write += other.cache_write;
        self.output += other.output;
        self.reasoning += other.reasoning;
        self.cost += other.cost;
        if let Some(s) = cache_savings(source, provider, model, other.cache_read) {
            self.cache_savings = Some(self.cache_savings.unwrap_or(0.0) + s);
        } else if other.cache_read > 0.0 {
            self.cached_unpriced += 1;
        }
    }

    fn cost_json(&self) -> Value {
        if self.model_priced > 0 {
            round(self.cost)
        } else {
            Value::Null
        }
    }
}

fn round(value: f64) -> Value {
    if value.fract() == 0.0 && value.abs() < 9.0e15 {
        json!(value as i64)
    } else {
        json!((value * 1e6).round() / 1e6)
    }
}

fn cache_savings(source: &str, provider: &str, model: &str, cache_read: f64) -> Option<f64> {
    // OpenRouter routes are priced by the gateway's recorded cost, never by the direct list table.
    if provider == "openrouter" {
        None
    } else {
        model_price(source, model).map(|p| cache_read * (p.input - p.cache_read) / 1e6)
    }
}

fn row_json<B>(key: &Key<B>, c: &Cell, bucket: usize) -> Value {
    json!({"b": bucket, "env": key.1, "provider": key.2, "source": key.3, "model": key.4,
        "sessions": c.sessions, "modelSessions": c.model_sessions, "calls": round(c.calls), "input": round(c.input),
        "cacheRead": round(c.cache_read), "cacheWrite": round(c.cache_write),
        "output": round(c.output), "reasoning": round(c.reasoning),
        "costUsd": c.cost_json(),
        "priced": c.priced, "included": c.included,
        "subagents": c.subagents, "messages": round(c.messages), "tools": round(c.tools), "workSessions": c.work_sessions,
        "modelPriced": c.model_priced, "modelIncluded": c.model_included,
        "cacheSavingsUsd": cache_savings(key.3, key.2, key.4, c.cache_read).map_or(Value::Null, round)})
}

fn project_json<B>(key: &ProjectKey<B>, c: &Cell, bucket: usize) -> Value {
    json!({"b": bucket, "env": key.1, "provider": key.2, "project": key.3,
        "sessions": c.sessions, "modelSessions": c.model_sessions, "calls": round(c.calls), "input": round(c.input),
        "cacheRead": round(c.cache_read), "cacheWrite": round(c.cache_write),
        "output": round(c.output), "reasoning": round(c.reasoning), "costUsd": c.cost_json(),
        "priced": c.priced, "included": c.included,
        "modelPriced": c.model_priced, "modelIncluded": c.model_included,
        "subagents": c.subagents, "messages": round(c.messages), "tools": round(c.tools), "workSessions": c.work_sessions})
}

fn rows_json<'a, K: Ord + 'a>(
    cells: impl IntoIterator<Item = (&'a K, &'a Cell)>,
    limit: usize,
    to_json: impl Fn(&K, &Cell) -> Value,
) -> (Vec<Value>, bool) {
    let mut keys: Vec<_> = cells.into_iter().collect();
    // On overflow keep the highest-cost (then highest-token) rows, then restore bucket order.
    let truncated = keys.len() > limit;
    if truncated {
        keys.sort_by(|a, b| {
            let cost_a = if a.1.model_priced > 0 { a.1.cost } else { -1.0 };
            let cost_b = if b.1.model_priced > 0 { b.1.cost } else { -1.0 };
            let tok_a = a.1.input + a.1.cache_read + a.1.cache_write + a.1.output;
            let tok_b = b.1.input + b.1.cache_read + b.1.cache_write + b.1.output;
            descending(cost_a, cost_b).then_with(|| descending(tok_a, tok_b))
        });
        keys.truncate(limit);
        keys.sort_by(|a, b| a.0.cmp(b.0));
    }
    (
        keys.into_iter().map(|(k, c)| to_json(k, c)).collect(),
        truncated,
    )
}

fn range_totals_json(
    hourly: &BTreeMap<Key, Cell>,
    daily: &BTreeMap<Key<Date>, Cell>,
    first: Date,
    today: Date,
) -> Value {
    let summarize = |groups: BTreeMap<(&str, &str), Cell>| -> Vec<Value> {
        groups
            .into_iter()
            .map(|((env, provider), c)| {
                json!({
                    "env": env,
                    "provider": provider,
                    "sessions": c.sessions,
                    "modelSessions": c.model_sessions,
                    "calls": round(c.calls),
                    "input": round(c.input),
                    "cacheRead": round(c.cache_read),
                    "cacheWrite": round(c.cache_write),
                    "output": round(c.output),
                    "reasoning": round(c.reasoning),
                    "costUsd": c.cost_json(),
                    "priced": c.priced,
                    "included": c.included,
                    "subagents": c.subagents,
                    "messages": round(c.messages),
                    "tools": round(c.tools),
                    "workSessions": c.work_sessions,
                    "modelPriced": c.model_priced,
                    "modelIncluded": c.model_included,
                    "cacheSavingsUsd": c.cache_savings.map_or(Value::Null, round),
                    "cachedUnpriced": c.cached_unpriced
                })
            })
            .collect()
    };

    let mut out = Map::new();
    let mut h_groups: BTreeMap<(&str, &str), Cell> = BTreeMap::new();
    for (k, c) in hourly {
        h_groups
            .entry((k.1, k.2))
            .or_default()
            .add_cell(c, k.3, k.2, k.4);
    }
    out.insert("24h".into(), Value::Array(summarize(h_groups)));

    let day_span = i64::from((today - first).get_days()) + 1;
    let fold_daily = |lo: Option<Date>, hi: Date| -> Vec<Value> {
        let mut groups: BTreeMap<(&str, &str), Cell> = BTreeMap::new();
        for (k, c) in daily {
            if lo.is_none_or(|start| k.0 >= start) && k.0 <= hi {
                groups
                    .entry((k.1, k.2))
                    .or_default()
                    .add_cell(c, k.3, k.2, k.4);
            }
        }
        summarize(groups)
    };
    for (label, n) in [("7d", 7i64), ("30d", 30), ("90d", 90)] {
        let start = today.checked_sub(Span::new().days(n - 1)).ok();
        out.insert(label.into(), Value::Array(fold_daily(start, today)));
    }
    out.insert("all".into(), Value::Array(fold_daily(None, today)));
    for (label, n) in [("prev7d", 7i64), ("prev30d", 30)] {
        if 2 * n <= day_span {
            if let (Ok(lo), Ok(hi)) = (
                today.checked_sub(Span::new().days(2 * n - 1)),
                today.checked_sub(Span::new().days(n)),
            ) {
                out.insert(label.into(), Value::Array(fold_daily(Some(lo), hi)));
            }
        }
    }
    Value::Object(out)
}

fn session_models(session: &Session) -> Vec<Value> {
    let mut models = BTreeMap::new();
    for part in &session.parts {
        let tokens = part.input + part.output + part.cache_read + part.cache_write;
        let (cell, primary, primary_tokens) = models
            .entry(part.model.as_str())
            .or_insert_with(|| (Cell::default(), part.provider.as_str(), tokens));
        cell.add_part(part);
        if tokens > *primary_tokens {
            *primary = &part.provider;
            *primary_tokens = tokens;
        }
    }
    let mut rows: Vec<_> = models
        .into_iter()
        .map(|(model, (cell, provider, _))| {
            let tokens = cell.input + cell.output + cell.cache_read + cell.cache_write;
            (
                tokens,
                json!({"model": model, "provider": provider, "calls": round(cell.calls),
            "tokens": round(tokens), "costUsd": cell.cost_json()}),
            )
        })
        .collect();
    rows.sort_by(|a, b| descending(a.0, b.0));
    rows.into_iter().map(|(_, row)| row).collect()
}

// Read the complete date-ordered keys before applying the IPC safety limits.
fn coverage(daily: &BTreeMap<Key<Date>, Cell>, archive_gap: bool, recorded: Option<Date>) -> Value {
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
    result.insert(
        "monolith".into(),
        json!({
            "firstDay": recorded.map(|d| d.to_string()),
            "note": recorded.map(|_| "Monolith keeps all history from here on")
        }),
    );
    Value::Object(result)
}

pub(super) fn hermes_sessions(
    conn: &Connection,
    now: f64,
    tz: &TimeZone,
    columns: &HashSet<String>,
    detailed: bool,
    deadline: Instant,
) -> Result<Vec<Session>> {
    let optional = optional_columns(
        columns,
        &[
            "source",
            "cost_status",
            "cwd",
            "title",
            "last_activity_at",
            "parent_session_id",
            "message_count",
            "tool_call_count",
        ],
    );
    let mut stmt = conn.prepare(&format!(
        "SELECT id, rowid AS fallback_id, model, billing_provider, started_at, {optional}, {} FROM sessions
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
            if let Some(p) = part(row, status.as_deref())? {
                details.entry(row.get("session_id")?).or_default().push(p);
            }
        }
    }
    let mut sessions = Vec::new();
    let mut q = stmt.query([now])?;
    while let Some(row) = q.next()? {
        check_deadline(deadline)?;
        let start = started(row)?.real();
        let source = text(row, "source", "")?;
        let env = environment(&source);
        let status: Option<String> = row.get("cost_status")?;
        let id: Option<String> = row.get("id")?;
        let model = text(row, "model", "Unknown model")?;
        let main_provider = provider(&text(row, "billing_provider", "")?, &model);
        let parts = match part(row, status.as_deref())? {
            Some(whole) => id
                .as_ref()
                .and_then(|i| details.remove(i))
                .unwrap_or_else(|| vec![whole]),
            None => Vec::new(),
        };
        let session_id = match id.filter(|id| !id.is_empty()) {
            Some(id) => id,
            None => format!("anonymous:{start}:{}", row.get::<_, i64>("fallback_id")?),
        };
        sessions.push(Session {
            session_id,
            day: local_date(start, tz)?,
            start,
            last: real(row, "last_activity_at")?.map(Exact),
            env: env.into(),
            source: "hermes".into(),
            provider: main_provider.into(),
            model,
            title: redact_text(&text(row, "title", "")?, TITLE_LIMIT),
            project: project(row)?,
            parts,
            subagent: !matches!(row.get_ref("parent_session_id")?, ValueRef::Null),
            messages: real(row, "message_count")?,
            tools: real(row, "tool_call_count")?,
            preview: None,
        });
    }
    Ok(sessions)
}

pub(super) struct SavedLedger(ledger::SavedState);

impl SavedLedger {
    pub(super) fn claude_ids(&self) -> HashSet<&str> {
        self.0
            .ledger
            .as_ref()
            .map(ledger::Ledger::claude_ids)
            .unwrap_or_default()
    }

    pub(super) fn claude_owners(&self) -> Option<&BTreeMap<String, Vec<String>>> {
        self.0.claude_index.as_ref().map(|idx| &idx.owners)
    }
}

pub(super) fn load_ledger(path: &Path) -> SavedLedger {
    SavedLedger(ledger::load(path))
}

pub(super) fn collect(
    sessions: &mut Vec<Session>,
    native: Vec<NativeSession>,
    tz: &TimeZone,
    today: Date,
    ledger_state: Option<(&Path, SavedLedger)>,
    live_claude_owners: BTreeMap<String, Vec<String>>,
    deadline: Instant,
) -> Result<Option<Date>> {
    let mut previews = Vec::new();
    for ns in native {
        check_deadline(deadline)?;
        let model = ns
            .parts
            .iter()
            .max_by(|a, b| a.output.total_cmp(&b.output))
            .map_or_else(|| "Unknown model".to_owned(), |p| p.model.clone());
        let parts = ns
            .parts
            .into_iter()
            .map(|np| {
                let cost = estimate_cost(ns.source, &np);
                Part {
                    model: np.model,
                    provider: ns.provider.into(),
                    billing: if cost.is_some() {
                        Billing::Priced
                    } else {
                        Billing::Unpriced
                    },
                    cost: cost.map(Exact),
                    calls: np.calls,
                    input: np.input,
                    cache_read: np.cache_read,
                    cache_write: np.cache_write,
                    output: np.output,
                    reasoning: np.reasoning,
                }
            })
            .collect();
        if let Some(preview) = ns.preview {
            previews.push((ns.source, ns.id.clone(), preview));
        }
        sessions.push(Session {
            session_id: ns.id,
            day: local_date(ns.start, tz)?,
            start: ns.start,
            last: ns.last.map(Exact),
            env: ns.env.into(),
            source: ns.source.into(),
            provider: ns.provider.into(),
            model,
            title: redact_text(&ns.title, TITLE_LIMIT),
            project: ns.project,
            parts,
            subagent: false,
            messages: None,
            tools: None,
            preview: None,
        });
    }
    // Deterministic on disk despite native directory and HashMap iteration order.
    sessions.sort_by(|a, b| {
        a.key().cmp(&b.key()).then_with(|| {
            let last = |s: &Session| s.last.as_ref().map_or(s.start, |v| v.0);
            last(b).total_cmp(&last(a))
        })
    });
    sessions.dedup_by(|a, b| a.key() == b.key());
    check_deadline(deadline)?;
    let recorded = ledger_state
        .and_then(|(p, saved)| ledger::merge(p, saved.0, sessions, today, live_claude_owners));
    // The persisted day reflects the importing time zone. Use the same local
    // calendar as live sessions without rewriting history when travelling.
    for session in sessions.iter_mut() {
        session.day = local_date(session.start, tz)?;
    }
    // Message previews may only fill the live view, after persistence.
    for (source, id, preview) in previews {
        if let Ok(i) = sessions.binary_search_by(|s| s.key().cmp(&(source, &id))) {
            sessions[i].preview = Some(preview);
        }
    }
    Ok(recorded)
}

pub(super) fn build(
    sessions: &[Session],
    now: f64,
    today: Date,
    tz: &TimeZone,
    coverage_info: (bool, Option<Date>),
    deadline: Instant,
    limits: (usize, usize),
) -> Result<Value> {
    let (row_limit, session_limit) = limits;
    let session_by_cost = session_limit * 3 / 5;
    let hour_cutoff = now - DAY;
    let mut hourly: BTreeMap<Key, Cell> = BTreeMap::new();
    let mut daily: BTreeMap<Key<Date>, Cell> = BTreeMap::new();
    let mut hourly_projects: BTreeMap<ProjectKey<usize>, Cell> = BTreeMap::new();
    let mut projects: BTreeMap<ProjectKey<Date>, Cell> = BTreeMap::new();
    let mut briefs = Vec::new();
    let mut empty_sessions = 0;
    for s in sessions {
        check_deadline(deadline)?;
        if s.parts.is_empty() {
            empty_sessions += 1;
            continue;
        }
        let cost = s
            .parts
            .iter()
            .filter_map(|p| p.cost.as_ref().map(|v| v.0))
            .reduce(|a, b| a + b);
        let included = s.parts.iter().any(|p| p.billing == Billing::Included);
        let unknown = s.parts.iter().any(|p| p.billing == Billing::Unpriced);
        let hour = (s.start >= hour_cutoff && s.start <= now)
            .then(|| ((s.start - hour_cutoff) / 3600.0).floor() as usize)
            .map(|h| h.min(HOURS - 1));
        let project = if s.project == "Unknown project" {
            ""
        } else {
            &s.project
        };
        for (i, p) in s.parts.iter().enumerate() {
            // The first model owns the distinct session count, even for mixed billing.
            let add = |cell: &mut Cell| {
                cell.add_part(p);
                if i == 0 {
                    cell.add_session(s, cost.is_some(), included);
                }
            };
            add(daily
                .entry((s.day, &s.env, &p.provider, &s.source, &p.model))
                .or_default());
            add(projects
                .entry((s.day, &s.env, &p.provider, project))
                .or_default());
            if let Some(h) = hour {
                add(hourly
                    .entry((h, &s.env, &p.provider, &s.source, &p.model))
                    .or_default());
                add(hourly_projects
                    .entry((h, &s.env, &p.provider, project))
                    .or_default());
            }
        }
        let sum = |f: fn(&Part) -> f64| s.parts.iter().map(f).sum::<f64>();
        briefs.push(Brief {
            session: s,
            cost,
            partial: cost.is_some() && unknown,
            included: cost.is_none() && !unknown,
            tokens: [
                sum(|p| p.input),
                sum(|p| p.output),
                sum(|p| p.cache_read),
                sum(|p| p.cache_write),
            ],
            calls: sum(|p| p.calls),
        });
    }
    let sessions_seen = sessions.len();
    let first = daily.keys().next().map_or(today, |key| key.0);
    let max_axis_first = today
        .checked_sub(Span::new().days(MAX_AXIS_DAYS - 1))
        .unwrap_or(first);
    let axis_first = first.max(max_axis_first);
    let axis_truncated = axis_first > first;
    let day_index = |date: Date| (date - axis_first).get_days() as usize;
    let (hourly_rows, hourly_truncated) = rows_json(&hourly, row_limit, |k, c| row_json(k, c, k.0));
    let (daily_rows, daily_cap_truncated) = rows_json(
        daily.iter().filter(|(k, _)| k.0 >= axis_first),
        row_limit,
        |k, c| row_json(k, c, day_index(k.0)),
    );
    let (project_rows, projects_cap_truncated) = rows_json(
        projects.iter().filter(|(k, _)| k.0 >= axis_first),
        row_limit,
        |k, c| project_json(k, c, day_index(k.0)),
    );
    let (hourly_project_rows, hourly_projects_truncated) =
        rows_json(&hourly_projects, row_limit, |k, c| project_json(k, c, k.0));
    let daily_truncated = daily_cap_truncated || axis_truncated;
    let projects_truncated = projects_cap_truncated || axis_truncated;
    let rows_truncated = hourly_truncated || daily_truncated;
    let project_rows_truncated = projects_truncated || hourly_projects_truncated;
    let hours: Vec<Value> = (0..HOURS)
        .map(|i| json!(hour_cutoff + i as f64 * 3600.0))
        .collect();
    let mut day_list = Vec::new();
    let mut date = axis_first;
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
    order.sort_by(|&a, &b| descending(briefs[a].session.start, briefs[b].session.start));
    for &i in &order {
        if keep.len() >= session_limit {
            break;
        }
        keep.insert(i);
    }
    let mut keep: Vec<usize> = keep.into_iter().collect();
    keep.sort_by(|&a, &b| {
        descending(briefs[a].session.start, briefs[b].session.start).then(a.cmp(&b))
    });
    let sessions: Vec<Value> = keep
        .iter()
        .map(|&i| {
            let brief = &briefs[i];
            let s = brief.session;
            let savings = s.parts.iter().filter_map(|p| cache_savings(&s.source, &p.provider, &p.model, p.cache_read)).reduce(|a, b| a + b);
            let preview = s.preview.as_deref().map(|p| redact_text(p, 120));
            let title = preview.as_deref().unwrap_or(&s.title);
            let project = if s.project == "Unknown project" { preview.as_deref().unwrap_or(&s.project) } else { &s.project };
            json!({"startedAtS": s.start, "env": s.env, "provider": s.provider, "source": s.source, "model": s.model,
                "title": title, "project": project, "costUsd": brief.cost.map_or(Value::Null, round),
                "costPartial": brief.partial, "included": brief.included,
                "id": s.resume_id(), "reasoning": round(s.parts.iter().map(|p| p.reasoning).sum()),
                "cacheSavingsUsd": savings.map_or(Value::Null, round), "models": session_models(s),
                "subagent": s.subagent, "messages": s.messages.map_or(Value::Null, round), "tools": s.tools.map_or(Value::Null, round),
                "input": round(brief.tokens[0]), "output": round(brief.tokens[1]),
                "cacheRead": round(brief.tokens[2]), "cacheWrite": round(brief.tokens[3]),
                "calls": round(brief.calls),
                "durationS": s.last.as_ref().map_or(Value::Null, |l| round((l.0 - s.start).max(0.0)))})
        })
        .collect();
    let mut payload = json!({
        "basis": BASIS,
        "generatedAtS": now,
        "hours": hours,
        "days": day_list,
        "coverage": coverage(&daily, coverage_info.0, coverage_info.1),
        "hourly": hourly_rows,
        "daily": daily_rows,
        "projects": project_rows,
        "hourlyProjects": hourly_project_rows,
        "projectRowsTruncated": project_rows_truncated,
        "sessions": sessions,
        "sessionsTruncated": total_sessions > sessions.len(),
        "rowsTruncated": rows_truncated,
        "sessionCount": sessions_seen,
        "emptySessions": empty_sessions,
        "note": "Rows are session-start cohorts. costUsd sums priced sessions only (null when none are priced); cacheSavingsUsd is null for models without a verified price."
    });
    if rows_truncated || project_rows_truncated {
        payload["rangeTotals"] = range_totals_json(&hourly, &daily, first, today);
    }
    Ok(payload)
}
