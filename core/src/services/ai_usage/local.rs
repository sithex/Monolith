//! Read-only sources and an optional Monolith-owned usage ledger. Counters are cumulative per session or model.

use crate::services::{profile_dir, read_only_sqlite};
use jiff::{civil::Date, tz::TimeZone, Span, Timestamp};
use rusqlite::{ffi, types::ValueRef, Connection, Row};
use serde_json::{json, Map, Value};
use std::{
    cmp::Ordering,
    collections::{BTreeMap, HashMap, HashSet},
    ffi::{CStr, CString, OsStr, OsString},
    os::unix::ffi::OsStrExt,
    path::{Path, PathBuf},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

const BASIS: &str = "session_started_at";
const DAY: f64 = 86_400.0;
const PERIODS: [(i64, &str); 3] = [(1, "today"), (7, "week"), (30, "month")];
const FAMILIES: [&str; 4] = ["claude", "codex", "openrouter", "other"];
const RECENCY: f64 = 180.0;
const OUTPUT_LIMIT: usize = 1024 * 1024;
const FIELDS: [(&str, &str); 8] = [
    ("input_tokens", "inputTokens"),
    ("output_tokens", "outputTokens"),
    ("cache_read_tokens", "cacheReadTokens"),
    ("cache_write_tokens", "cacheWriteTokens"),
    ("reasoning_tokens", "reasoningTokens"),
    ("api_call_count", "apiCallCount"),
    ("estimated_cost_usd", "estimatedCostUsd"),
    ("actual_cost_usd", "actualCostUsd"),
];
const INPUT: usize = 0;
const OUTPUT: usize = 1;
const CACHE_READ: usize = 2;
const CACHE_WRITE: usize = 3;
const REASONING: usize = 4;
const CALLS: usize = 5;
const ESTIMATE: usize = 6;

#[derive(Debug)]
enum Unavailable {
    Database,
    Read,
}

type Result<T> = std::result::Result<T, Unavailable>;

impl From<rusqlite::Error> for Unavailable {
    fn from(error: rusqlite::Error) -> Self {
        match error {
            rusqlite::Error::SqliteFailure(err, _)
                if err.code == ffi::ErrorCode::OperationInterrupted =>
            {
                Self::Read
            }
            _ => Self::Database,
        }
    }
}

impl From<jiff::Error> for Unavailable {
    fn from(_: jiff::Error) -> Self {
        Self::Database
    }
}

fn unavailable(reason: Unavailable) -> Value {
    let reason = match reason {
        Unavailable::Database => {
            "Local usage database is missing, busy, unreadable, or has an unsupported schema."
        }
        Unavailable::Read => "Local usage could not be read.",
    };
    json!({"available": false, "periodDays": 30, "periodBasis": BASIS,
           "totals": null, "models": [], "unavailableReason": reason})
}

use std::sync::{Arc, Mutex};

#[derive(Default)]
pub(super) struct NativeCache {
    ledger_path: Option<PathBuf>,
    codex: codex::CodexCache,
    claude_code: claude_code::ClaudeCache,
    antigravity: antigravity::AntigravityCache,
}

impl NativeCache {
    pub(super) fn with_ledger(path: PathBuf) -> Self {
        Self {
            ledger_path: Some(path),
            ..Self::default()
        }
    }
}

#[cfg(test)]
pub(super) fn read_bounded(home: PathBuf, profile: Option<OsString>, timeout: Duration) -> Value {
    read_bounded_cached(home, profile, timeout, None)
}

pub(super) fn read_bounded_cached(
    home: PathBuf,
    profile: Option<OsString>,
    timeout: Duration,
    native_cache: Option<Arc<Mutex<NativeCache>>>,
) -> Value {
    if timeout.is_zero() {
        return unavailable(Unavailable::Read);
    }
    let deadline = Instant::now() + timeout;
    let (send, receive) = std::sync::mpsc::sync_channel(1);
    let worker = std::thread::Builder::new()
        .name("local-ai-usage".into())
        .spawn(move || {
            let mut guard = native_cache
                .as_ref()
                .map(|lock| lock.lock().unwrap_or_else(|e| e.into_inner()));
            let path = database_path(profile.as_deref(), &home);
            let result = read_with_native(
                path.as_deref().ok(),
                &TimeZone::system(),
                unix_now,
                deadline,
                Some(&home),
                guard.as_deref_mut(),
            );
            let _ = send.send(result);
        });
    let result = worker.ok().and_then(|_| {
        receive
            .recv_timeout(deadline.saturating_duration_since(Instant::now()))
            .ok()
    });
    result
        .unwrap_or(Err(Unavailable::Read))
        .unwrap_or_else(unavailable)
}

fn database_path(override_home: Option<&OsStr>, home: &Path) -> Result<PathBuf> {
    let profile = profile_dir(
        override_home
            .filter(|path| !path.is_empty())
            .map(OsStr::to_os_string),
        home,
    );
    let profile = if let Some(rest) = profile.as_os_str().as_bytes().strip_prefix(b"~") {
        let split = rest
            .iter()
            .position(|&byte| byte == b'/')
            .unwrap_or(rest.len());
        let (user, suffix) = rest.split_at(split);
        let base = if user.is_empty() {
            home.to_owned()
        } else {
            user_home(user)?
        };
        let suffix = suffix
            .iter()
            .position(|&byte| byte != b'/')
            .map_or(&[][..], |start| &suffix[start..]);
        base.join(OsStr::from_bytes(suffix))
    } else {
        profile
    };
    // Resolve profile aliases like Path.expanduser().resolve() while leaving state.db itself
    // to the shared opener, which rejects symlinks and non-regular files.
    Ok(profile
        .canonicalize()
        .map_err(|_| Unavailable::Database)?
        .join("state.db"))
}

fn user_home(user: &[u8]) -> Result<PathBuf> {
    let name = CString::new(user).map_err(|_| Unavailable::Database)?;
    let mut pwd = std::mem::MaybeUninit::<libc::passwd>::uninit();
    let mut result = std::ptr::null_mut();
    let mut buffer = vec![0u8; 16 * 1024];
    // SAFETY: all pointers refer to live storage. A successful lookup keeps pw_dir in buffer.
    unsafe {
        if libc::getpwnam_r(
            name.as_ptr(),
            pwd.as_mut_ptr(),
            buffer.as_mut_ptr().cast(),
            buffer.len(),
            &mut result,
        ) != 0
            || result.is_null()
        {
            return Err(Unavailable::Database);
        }
        let path = CStr::from_ptr((*result).pw_dir).to_bytes();
        Ok(PathBuf::from(OsStr::from_bytes(path)))
    }
}

fn unix_now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f64()
}

fn local_date(seconds: f64, tz: &TimeZone) -> Result<Date> {
    if !seconds.is_finite() {
        return Err(Unavailable::Read);
    }
    // Python datetime.fromtimestamp rounds fractional seconds to microseconds.
    let whole = seconds.trunc();
    let micros = ((seconds - whole) * 1_000_000.0).round_ties_even() as i32;
    Ok(Timestamp::new(
        (whole as i64).saturating_add(i64::from(micros / 1_000_000)),
        (micros % 1_000_000) * 1000,
    )?
    .to_zoned(tz.clone())
    .date())
}

fn midnight(date: Date, tz: &TimeZone) -> Result<f64> {
    Ok(date.to_zoned(tz.clone())?.timestamp().as_second() as f64)
}

fn first_day(today: Date, days: i64) -> Result<Date> {
    Ok(today.checked_sub(Span::new().days(days - 1))?)
}

#[derive(Clone, Copy)]
enum Number {
    Int(i128),
    Real(f64),
}

impl Number {
    const ZERO: Self = Self::Int(0);

    fn from_sql(value: ValueRef<'_>) -> Option<Self> {
        match value {
            ValueRef::Integer(value) => Some(Self::Int(value.into())),
            ValueRef::Real(value) => Some(Self::Real(value)),
            _ => None,
        }
    }

    fn real(self) -> f64 {
        match self {
            Self::Int(value) => value as f64,
            Self::Real(value) => value,
        }
    }

    fn add(self, other: Self) -> Self {
        match (self, other) {
            (Self::Int(a), Self::Int(b)) => Self::Int(a + b),
            _ => Self::Real(self.real() + other.real()),
        }
    }

    fn subtract(self, other: Self) -> Self {
        match (self, other) {
            (Self::Int(a), Self::Int(b)) => Self::Int(a - b),
            _ => Self::Real(self.real() - other.real()),
        }
    }

    fn json(self) -> Result<Value> {
        match self {
            Self::Int(value) => Ok(serde_json::Number::from_i128(value)
                .map_or_else(|| json!(value as f64), Value::Number)),
            Self::Real(value) => serde_json::Number::from_f64(value)
                .map(Value::Number)
                .ok_or(Unavailable::Read),
        }
    }
}

// Match CPython's sum for SQLite integers and reals. The first real converts
// the integer subtotal with ordinary addition. Compensation begins on the next item.
fn total(iter: impl IntoIterator<Item = Option<Number>>) -> Option<Number> {
    let mut values = iter.into_iter().flatten().peekable();
    values.peek()?;
    let mut hi = Number::ZERO;
    let mut lo = 0.0;
    let mut wide_integer = false;
    for value in values {
        let next = hi.add(value);
        if !wide_integer {
            match hi {
                Number::Real(a) => {
                    let (b, sum) = (value.real(), next.real());
                    lo += if a.abs() >= b.abs() {
                        (a - sum) + b
                    } else {
                        (b - sum) + a
                    };
                }
                Number::Int(_) => {
                    // An overflow of CPython's machine-word accumulator switches to
                    // general Python arithmetic for the rest of the same sum.
                    wide_integer = matches!(next, Number::Int(n) if i64::try_from(n).is_err());
                }
            }
        }
        hi = next;
    }
    if lo != 0.0 && lo.is_finite() {
        hi = hi.add(Number::Real(lo));
    }
    Some(hi)
}

type Metrics = [Option<Number>; FIELDS.len()];

fn clean(value: ValueRef<'_>) -> Option<Number> {
    Number::from_sql(value).filter(|n| n.real().is_finite() && n.real() >= 0.0)
}

fn metrics(row: &Row<'_>) -> rusqlite::Result<Metrics> {
    let mut values = [None; FIELDS.len()];
    for (slot, (field, _)) in values.iter_mut().zip(FIELDS) {
        *slot = clean(row.get_ref(field)?);
    }
    Ok(values)
}

fn number(value: Option<Number>) -> Result<Value> {
    value.map_or(Ok(Value::Null), Number::json)
}

fn prompt(m: &Metrics) -> Option<Number> {
    total([Some(m[INPUT]?), Some(m[CACHE_READ]?), Some(m[CACHE_WRITE]?)])
}

fn cache_share(read: Option<Number>, prompt: Option<Number>) -> Option<f64> {
    Some((read?.real() / positive(prompt)?).min(1.0))
}

fn positive(value: Option<Number>) -> Option<f64> {
    value.map(Number::real).filter(|&value| value > 0.0)
}

fn metric_json(values: &Metrics) -> Result<Map<String, Value>> {
    FIELDS
        .iter()
        .zip(values)
        .map(|((_, name), value)| Ok(((*name).to_owned(), number(*value)?)))
        .collect()
}

fn select_fields(prefix: &str) -> String {
    FIELDS
        .map(|(field, _)| format!("{prefix}{field}"))
        .join(", ")
}

fn legacy(
    conn: &Connection,
    detailed: bool,
    clock: &impl Fn() -> f64,
) -> Result<(Value, Vec<Value>)> {
    let fields = select_fields("");
    let source = format!("SELECT id AS session_id, model, billing_provider, {fields} FROM sessions WHERE started_at >= ?");
    let model_source = if detailed {
        let fields = select_fields("u.");
        format!(
            "WITH recent AS ({source})
            SELECT u.session_id, u.model, u.billing_provider, {fields}
            FROM session_model_usage u JOIN recent r ON r.session_id = u.session_id
            UNION ALL SELECT * FROM recent r WHERE NOT EXISTS (
                SELECT 1 FROM session_model_usage u WHERE u.session_id = r.session_id
            )"
        )
    } else {
        source.clone()
    };
    let sums = FIELDS
        .map(|(field, name)| format!("SUM({field}) AS {name}"))
        .join(", ");
    let totals_sql = format!("SELECT COUNT(DISTINCT session_id), {sums} FROM ({source})");
    let models_sql = format!(
        "SELECT COUNT(DISTINCT session_id), {sums}, COALESCE(model, 'Unknown') AS model,
        COALESCE(billing_provider, '') AS provider FROM ({model_source})
        GROUP BY model, billing_provider ORDER BY SUM(input_tokens) + SUM(output_tokens) DESC"
    );
    let mut totals = aggregate(conn, &totals_sql, clock() - 30.0 * DAY, false)?;
    let models = aggregate(conn, &models_sql, clock() - 30.0 * DAY, true)?;
    Ok((totals.pop().ok_or(Unavailable::Database)?, models))
}

fn aggregate(conn: &Connection, sql: &str, cutoff: f64, group: bool) -> Result<Vec<Value>> {
    let mut stmt = conn.prepare(sql)?;
    let mut rows = stmt.query([cutoff])?;
    let mut result = Vec::new();
    while let Some(row) = rows.next()? {
        let mut values = [None; FIELDS.len()];
        for (index, (_, name)) in FIELDS.iter().enumerate() {
            let value = Number::from_sql(row.get_ref(*name)?);
            values[index] = if index < ESTIMATE {
                value.or(Some(Number::ZERO))
            } else {
                value
            };
        }
        let combined = values[INPUT]
            .unwrap_or(Number::ZERO)
            .add(values[OUTPUT].unwrap_or(Number::ZERO));
        let mut entry = metric_json(&values)?;
        entry.insert("totalTokens".into(), combined.json()?);
        entry.insert("sessions".into(), json!(row.get::<_, i64>(0)?));
        if group {
            entry.insert("model".into(), json!(row.get::<_, String>("model")?));
            entry.insert("provider".into(), json!(row.get::<_, String>("provider")?));
        }
        result.push(Value::Object(entry));
    }
    Ok(result)
}

struct Model {
    name: String,
    provider: String,
    family: &'static str,
    metrics: Metrics,
}

impl Model {
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Self> {
        let name = text(row, "model", "Unknown model")?;
        let provider = text(row, "billing_provider", "")?;
        let family = family(&provider, &name);
        Ok(Self {
            name,
            provider,
            family,
            metrics: metrics(row)?,
        })
    }
}

fn family(provider: &str, model: &str) -> &'static str {
    // The billing provider is checked first so OpenRouter-routed models keep their own family.
    let provider = provider.to_lowercase();
    if provider.contains("openrouter") {
        return "openrouter";
    }
    let name = format!("{provider} {model}").to_lowercase();
    if name.contains("anthropic") || name.contains("claude") {
        "claude"
    } else if name.contains("openai") || name.contains("codex") || name.contains("gpt-") {
        "codex"
    } else {
        "other"
    }
}

fn text(row: &Row<'_>, column: &str, default: &str) -> rusqlite::Result<String> {
    Ok(row
        .get::<_, Option<String>>(column)?
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| default.to_owned()))
}

fn truncate(text: &str, limit: usize) -> String {
    text.chars().take(limit).collect()
}

/// Redact common credential formats and absolute home directories from free-text
/// metadata (titles, title-as-project fallbacks, and display previews) before
/// retaining them in the ledger or returning them over IPC.
pub(super) fn redact_text(text: &str, limit: usize) -> String {
    use regex::Regex;
    use std::sync::OnceLock;
    static RULES: OnceLock<Vec<(Regex, &'static str)>> = OnceLock::new();
    let rules = RULES.get_or_init(|| {
        [
            (
                r#"(?i)(--?(?:password|passwd|pass|pwd|token|secret|api[-_]?key)(?:=|\s+))(?:"(?:[^"\\]|\\[\s\S])*(?:"|$)|'(?:[^'])*(?:'|$)|[^\s]+)"#,
                "$1***",
            ),
            (
                r#"(?i)\b(password|passwd|pwd|secret|api[-_]?key|access[-_]?token)(\s*[=:]\s*)(?:"(?:[^"\\]|\\[\s\S])*(?:"|$)|'(?:[^'])*(?:'|$)|[^\s]+)"#,
                "$1$2***",
            ),
            (r"(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+/=-]+", "$1 ***"),
            (
                r"\b(?:sk-ant-[A-Za-z0-9_-]{8,}|sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|xox[baprs]-[A-Za-z0-9-]{10,})",
                "***",
            ),
            (r#"(^|[\s"'=(:\[/])/(?:home|Users)/[^/\s"'():\]]+"#, "$1~"),
        ]
        .into_iter()
        .filter_map(|(pat, rep)| Regex::new(pat).ok().map(|re| (re, rep)))
        .collect()
    });
    let mut cleaned: String = text
        .chars()
        .map(|c| if c.is_control() { ' ' } else { c })
        .collect();
    for (re, rep) in rules {
        cleaned = re.replace_all(&cleaned, *rep).into_owned();
    }
    truncate(cleaned.trim(), limit)
}

fn project(row: &Row<'_>) -> rusqlite::Result<String> {
    let cwd = text(row, "cwd", "")?;
    let name = cwd
        .rsplit('/')
        .find(|part| !part.is_empty() && *part != ".");
    Ok(match name {
        Some(name) => truncate(name, 120),
        None => redact_text(&text(row, "title", "Unknown project")?, 120),
    })
}

fn optional_columns(columns: &HashSet<String>, optional: &[&str]) -> String {
    optional
        .iter()
        .map(|&name| {
            if columns.contains(name) {
                name.to_owned()
            } else {
                format!("NULL AS {name}")
            }
        })
        .collect::<Vec<_>>()
        .join(", ")
}

fn numeric(row: &Row<'_>, field: &str) -> rusqlite::Result<Option<Number>> {
    Ok(clean(row.get_ref(field)?))
}

fn started(row: &Row<'_>) -> Result<Number> {
    Number::from_sql(row.get_ref("started_at")?).ok_or(Unavailable::Read)
}

fn descending(a: f64, b: f64) -> Ordering {
    b.partial_cmp(&a).unwrap_or(Ordering::Equal)
}

struct Cohort<'a> {
    id: &'a Option<String>,
    project: &'a str,
    model: &'a Model,
    started: f64,
    date: Date,
}

struct Session {
    id: Option<String>,
    project: String,
    model: Model,
    started: Number,
    last: Option<Number>,
    ended: bool,
}

fn summarize(rows: &[&Cohort<'_>]) -> Result<Map<String, Value>> {
    let mut values = [None; FIELDS.len()];
    for (index, value) in values.iter_mut().enumerate() {
        let all = || rows.iter().map(|r| r.model.metrics[index]);
        if index >= ESTIMATE || all().all(|v| v.is_some()) {
            *value = total(all());
        }
    }
    let mut result = metric_json(&values)?;
    result.insert(
        "sessions".into(),
        json!(rows.iter().map(|r| r.id).collect::<HashSet<_>>().len()),
    );
    result.insert(
        "totalTokens".into(),
        number(
            values[INPUT]
                .zip(values[OUTPUT])
                .map(|(input, output)| input.add(output)),
        )?,
    );
    result.insert(
        "partialCost".into(),
        json!(rows.iter().any(|r| r.model.metrics[ESTIMATE].is_none())),
    );
    result.insert(
        "cacheReadShare".into(),
        json!(cache_share(values[CACHE_READ], prompt(&values))),
    );
    let providers: Map<String, Value> = FAMILIES
        .into_iter()
        .map(|family| {
            let selected = || rows.iter().filter(|r| r.model.family == family);
            let cost = total(selected().map(|r| r.model.metrics[ESTIMATE]));
            let tokens = total(
                selected()
                    .map(|r| r.model.metrics[INPUT])
                    .chain(selected().map(|r| r.model.metrics[OUTPUT])),
            );
            Ok((
                family.into(),
                json!({"costUsd": number(cost)?, "tokens": number(tokens)?}),
            ))
        })
        .collect::<Result<_>>()?;
    result.insert("byProvider".into(), Value::Object(providers));
    Ok(result)
}

fn shares<'a>(
    rows: &[&'a Cohort<'a>],
    name: impl Fn(&'a Cohort<'a>) -> &'a str,
) -> Result<Vec<Value>> {
    let mut groups: BTreeMap<&str, Vec<&Cohort<'_>>> = BTreeMap::new();
    for &row in rows {
        groups.entry(name(row)).or_default().push(row);
    }
    let mut result: Vec<_> = groups
        .into_iter()
        .map(|(name, rows)| {
            let mut summary = summarize(&rows)?;
            summary.insert("name".into(), json!(name));
            summary.insert("family".into(), json!(rows[0].model.family));
            Ok(Value::Object(summary))
        })
        .collect::<Result<_>>()?;
    result.sort_by(|a, b| {
        descending(
            a["estimatedCostUsd"].as_f64().unwrap_or(-1.0),
            b["estimatedCostUsd"].as_f64().unwrap_or(-1.0),
        )
    });
    result.truncate(20);
    Ok(result)
}

fn dashboard(
    conn: &Connection,
    now: f64,
    today: Date,
    tz: &TimeZone,
    columns: &HashSet<String>,
    detailed: bool,
    deadline: Instant,
) -> Result<Value> {
    let first = first_day(today, 91)?;
    let cutoff = midnight(first, tz)?;
    let optional = optional_columns(columns, &["cwd", "title", "last_activity_at", "ended_at"]);
    let recency = if columns.contains("last_activity_at") {
        "last_activity_at"
    } else {
        "NULL"
    };
    let mut statement = conn.prepare(&format!(
        "SELECT id, model, billing_provider, started_at, {optional}, {} FROM sessions
        WHERE (started_at >= ? OR {recency} >= ?) AND started_at <= ?",
        select_fields("")
    ))?;
    let mut query = statement.query([cutoff, now - RECENCY, now])?;
    let mut sessions = Vec::new();
    while let Some(row) = query.next()? {
        sessions.push(Session {
            id: row.get("id")?,
            project: project(row)?,
            model: Model::from_row(row)?,
            started: started(row)?,
            last: numeric(row, "last_activity_at")?,
            ended: !matches!(row.get_ref("ended_at")?, ValueRef::Null),
        });
    }
    let mut details: HashMap<Option<String>, Vec<Model>> = HashMap::new();
    if detailed {
        let mut statement = conn.prepare(&format!("SELECT u.session_id, u.model, u.billing_provider, {}
            FROM session_model_usage u JOIN sessions s ON s.id=u.session_id WHERE s.started_at >= ? AND s.started_at <= ?", select_fields("u.")))?;
        let mut query = statement.query([cutoff, now])?;
        while let Some(row) = query.next()? {
            details
                .entry(row.get("session_id")?)
                .or_default()
                .push(Model::from_row(row)?);
        }
    }
    let mut rows = Vec::new();
    let mut active = Vec::new();
    for session in &sessions {
        check_deadline(deadline)?;
        let start = session.started.real();
        if start >= cutoff {
            let models = details
                .get(&session.id)
                .map_or(std::slice::from_ref(&session.model), Vec::as_slice);
            let date = local_date(start, tz)?;
            rows.extend(models.iter().map(|model| Cohort {
                id: &session.id,
                project: &session.project,
                model,
                started: start,
                date,
            }));
        }
        if let Some(last) = session
            .last
            .filter(|last| !session.ended && (0.0..=RECENCY).contains(&(now - last.real())))
        {
            active.push(json!({"sessionId": session.id, "project": session.project, "model": session.model.name,
                "provider": session.model.provider, "family": session.model.family, "startedAtS": session.started.json()?,
                "lastActivityAtS": last.json()?, "outputTokens": number(session.model.metrics[OUTPUT])?,
                "costUsd": number(session.model.metrics[ESTIMATE])?}));
        }
    }
    active.sort_by(|a, b| {
        descending(
            a["lastActivityAtS"].as_f64().unwrap_or_default(),
            b["lastActivityAtS"].as_f64().unwrap_or_default(),
        )
    });
    active.truncate(20);

    let all: Vec<_> = rows.iter().collect();
    let mut by_date: BTreeMap<Date, Vec<&Cohort<'_>>> = BTreeMap::new();
    for row in &rows {
        by_date.entry(row.date).or_default().push(row);
    }
    let mut date = first;
    let mut days = Vec::new();
    let mut active_days = 0;
    let mut streak = 0;
    let mut busiest: Option<(Date, f64, Value)> = None;
    for index in 0..91 {
        check_deadline(deadline)?;
        let selected = by_date.get(&date).map_or(&[][..], Vec::as_slice);
        let mut day = summarize(selected)?;
        day.insert("date".into(), json!(date.to_string()));
        if let Some(cost) = day["estimatedCostUsd"].as_f64() {
            if busiest.as_ref().is_none_or(|(_, best, _)| cost > *best) {
                busiest = Some((date, cost, day["estimatedCostUsd"].clone()));
            }
        }
        if selected.is_empty() {
            streak = 0;
        } else {
            active_days += 1;
            streak += 1;
        }
        days.push(Value::Object(day));
        if index < 90 {
            date = date.tomorrow()?;
        }
    }
    let mut hours = Vec::new();
    let mut start = midnight(today, tz)?;
    let end = midnight(today.tomorrow()?, tz)?;
    while start < end {
        check_deadline(deadline)?;
        let selected: Vec<_> = all
            .iter()
            .copied()
            .filter(|r| (start..start + 3600.0).contains(&r.started))
            .collect();
        let mut hour = summarize(&selected)?;
        hour.insert("startS".into(), json!(start));
        hours.push(Value::Object(hour));
        start += 3600.0;
    }
    let mut periods = Map::new();
    for (length, key) in PERIODS {
        check_deadline(deadline)?;
        let first = first_day(today, length)?;
        let selected: Vec<_> = all.iter().copied().filter(|r| r.date >= first).collect();
        let mut period = summarize(&selected)?;
        period.insert(
            "models".into(),
            json!(shares(&selected, |r| &r.model.name)?),
        );
        period.insert("projects".into(), json!(shares(&selected, |r| r.project)?));
        periods.insert(key.into(), Value::Object(period));
    }
    let mut activity = summarize(&all)?;
    activity.insert("activeDays".into(), json!(active_days));
    activity.insert("streak".into(), json!(streak));
    activity.insert(
        "busiestDay".into(),
        busiest.map_or(
            Value::Null,
            |(date, _, cost)| json!({"date": date.to_string(), "costUsd": cost}),
        ),
    );
    Ok(
        json!({"periodBasis": BASIS, "periods": periods, "hours": hours, "days": days,
        "active": active, "activity": activity, "projectBasis": "cwd_basename_then_title",
        "note": "API-equivalent estimates · session-start cohorts, not per-call calendar spend."}),
    )
}

struct Insight {
    title: String,
    project: String,
    model: Model,
    source: String,
    subagent: bool,
    messages: Option<Number>,
    tools: Option<Number>,
    started: Number,
    date: Date,
    duration: Option<Number>,
    prompt: Option<Number>,
    included: bool,
}

impl Insight {
    fn from_row(row: &Row<'_>, tz: &TimeZone) -> Result<Self> {
        let project = project(row)?;
        let model = Model::from_row(row)?;
        let prompt = prompt(&model.metrics);
        let started = started(row)?;
        let last = numeric(row, "last_activity_at")?;
        let end = if positive(last).is_some() {
            last
        } else {
            numeric(row, "ended_at")?
        };
        let duration =
            end.map(|end| end.subtract(started))
                .map(|d| if d.real() > 0.0 { d } else { Number::ZERO });
        Ok(Self {
            title: truncate(&text(row, "title", &project)?, 80),
            project,
            model,
            source: truncate(&text(row, "source", "unknown")?, 40),
            subagent: !matches!(row.get_ref("parent_session_id")?, ValueRef::Null),
            messages: numeric(row, "message_count")?,
            tools: numeric(row, "tool_call_count")?,
            started,
            date: local_date(started.real(), tz)?,
            duration,
            prompt,
            included: matches!(row.get_ref("cost_status")?, ValueRef::Text(b"included")),
        })
    }

    fn top_session(&self) -> Result<Value> {
        Ok(
            json!({"title": self.title, "project": self.project, "model": self.model.name, "family": self.model.family,
            "source": self.source, "subagent": self.subagent, "estimatedCostUsd": number(self.model.metrics[ESTIMATE])?,
            "promptTokens": number(self.prompt)?, "outputTokens": number(self.model.metrics[OUTPUT])?,
            "apiCallCount": number(self.model.metrics[CALLS])?, "durationS": number(self.duration)?, "startedAtS": self.started.json()?}),
        )
    }
}

struct Source<'a> {
    name: &'a str,
    sessions: usize,
    cost: Option<Number>,
}

fn sources(used: &[&Insight]) -> Result<Vec<Value>> {
    let mut positions = HashMap::new();
    let mut sources: Vec<Source<'_>> = Vec::new();
    for r in used {
        let name = r.source.as_str();
        let index = *positions.entry(name).or_insert_with(|| {
            sources.push(Source {
                name,
                sessions: 0,
                cost: None,
            });
            sources.len() - 1
        });
        let source = &mut sources[index];
        source.sessions += 1;
        if let Some(cost) = r.model.metrics[ESTIMATE].filter(|n| n.real() > 0.0) {
            source.cost = Some(source.cost.unwrap_or(Number::ZERO).add(cost));
        }
    }
    sources.sort_by(|a, b| {
        descending(
            a.cost.unwrap_or(Number::ZERO).real(),
            b.cost.unwrap_or(Number::ZERO).real(),
        )
        .then_with(|| b.sessions.cmp(&a.sessions))
    });
    sources
        .into_iter()
        .take(8)
        .map(|s| Ok(json!({"name": s.name, "sessions": s.sessions, "costUsd": number(s.cost)?})))
        .collect()
}

fn insights_period(selected: &[&Insight]) -> Result<Value> {
    let used: Vec<_> = selected
        .iter()
        .copied()
        .filter(|r| positive(r.model.metrics[CALLS]).is_some())
        .collect();
    let mut priced: Vec<_> = used
        .iter()
        .copied()
        .filter(|r| positive(r.model.metrics[ESTIMATE]).is_some())
        .collect();
    let cost = total(priced.iter().map(|r| r.model.metrics[ESTIMATE]));
    let priced_calls = total(priced.iter().map(|r| r.model.metrics[CALLS]));
    priced.sort_by(|a, b| {
        descending(
            a.model.metrics[ESTIMATE].unwrap_or(Number::ZERO).real(),
            b.model.metrics[ESTIMATE].unwrap_or(Number::ZERO).real(),
        )
    });
    let count = priced.len();
    let middle = count / 2;
    let median = priced
        .get(middle)
        .and_then(|r| r.model.metrics[ESTIMATE])
        .map(|mid| {
            if count % 2 == 0 {
                let previous = priced[middle - 1].model.metrics[ESTIMATE].unwrap_or(Number::ZERO);
                Number::Real(mid.add(previous).real() / 2.0)
            } else {
                mid
            }
        });
    let metric_total = |index: usize| total(selected.iter().map(|r| r.model.metrics[index]));
    let prompt = total(selected.iter().map(|r| r.prompt));
    let cache_read = metric_total(CACHE_READ);
    let duration = total(used.iter().map(|r| r.duration));
    let timed = used.iter().filter(|r| r.duration.is_some()).count();
    Ok(json!({
        "sessions": selected.len(), "usedSessions": used.len(), "emptySessions": selected.len() - used.len(),
        "subagentSessions": used.iter().filter(|r| r.subagent).count(), "pricedSessions": count,
        "includedSessions": used.iter().filter(|r| r.included).count(),
        "unpricedSessions": used.iter().filter(|r| !r.included && positive(r.model.metrics[ESTIMATE]).is_none()).count(),
        "costUsd": number(cost)?, "avgCostUsd": cost.map(|cost| cost.real() / count as f64),
        "medianCostUsd": number(median)?, "maxCostUsd": number(priced.first().and_then(|r| r.model.metrics[ESTIMATE]))?,
        "apiCalls": number(total(used.iter().map(|r| r.model.metrics[CALLS])))?,
        "messages": number(total(used.iter().map(|r| r.messages)))?, "toolCalls": number(total(used.iter().map(|r| r.tools)))?,
        "costPerCallUsd": number(cost.zip(positive(priced_calls)).map(|(cost, calls)| Number::Real(cost.real() / calls)))?,
        "inputTokens": number(metric_total(INPUT))?, "outputTokens": number(metric_total(OUTPUT))?,
        "cacheReadTokens": number(cache_read)?, "cacheWriteTokens": number(metric_total(CACHE_WRITE))?,
        "reasoningTokens": number(metric_total(REASONING))?, "promptTokens": number(prompt)?,
        "cacheHitRate": cache_share(cache_read, prompt),
        "avgDurationS": duration.map(|duration| duration.real() / timed as f64), "totalDurationS": number(duration)?,
        "sources": sources(&used)?, "topSessions": priced.into_iter().take(6).map(Insight::top_session).collect::<Result<Vec<_>>>()?,
    }))
}

fn insights(
    conn: &Connection,
    now: f64,
    today: Date,
    tz: &TimeZone,
    columns: &HashSet<String>,
    deadline: Instant,
) -> Result<Value> {
    let cutoff = midnight(first_day(today, 30)?, tz)?;
    let optional = optional_columns(
        columns,
        &[
            "cwd",
            "title",
            "last_activity_at",
            "ended_at",
            "source",
            "parent_session_id",
            "message_count",
            "tool_call_count",
            "cost_status",
        ],
    );
    let mut statement = conn.prepare(&format!("SELECT model, billing_provider, started_at, {optional}, {} FROM sessions WHERE started_at >= ? AND started_at <= ?", select_fields("")))?;
    let mut query = statement.query([cutoff, now])?;
    let mut rows = Vec::new();
    while let Some(row) = query.next()? {
        rows.push(Insight::from_row(row, tz)?);
    }
    let mut periods = Map::new();
    for (length, key) in PERIODS {
        check_deadline(deadline)?;
        let first = first_day(today, length)?;
        let selected: Vec<_> = rows.iter().filter(|r| r.date >= first).collect();
        periods.insert(key.into(), insights_period(&selected)?);
    }
    Ok(json!({"periodBasis": BASIS, "periods": periods,
        "note": "Prompt tokens = uncached input + cache reads + cache writes."}))
}

fn check_deadline(deadline: Instant) -> Result<()> {
    if Instant::now() >= deadline {
        Err(Unavailable::Read)
    } else {
        Ok(())
    }
}

unsafe extern "C" fn expired(data: *mut std::ffi::c_void) -> std::ffi::c_int {
    // SAFETY: read registers a pointer to its deadline, which outlives its SQLite connection.
    i32::from(check_deadline(unsafe { *data.cast::<Instant>() }).is_err())
}

#[cfg(test)]
fn read(path: &Path, tz: &TimeZone, clock: impl Fn() -> f64, deadline: Instant) -> Result<Value> {
    read_with_native(Some(path), tz, clock, deadline, None, None)
}

fn read_with_native(
    path: Option<&Path>,
    tz: &TimeZone,
    clock: impl Fn() -> f64,
    deadline: Instant,
    native_home: Option<&Path>,
    native_cache: Option<&mut NativeCache>,
) -> Result<Value> {
    let now = clock();
    let today = local_date(now, tz)?;
    let ledger_path = native_cache.as_ref().and_then(|c| c.ledger_path.clone());
    // Hermes may itself have been removed. Keep the Usage tab usable if the
    // native readers or saved history still have data. Never invent legacy totals.
    let (mut value, mut sessions) = match path
        .ok_or(Unavailable::Database)
        .and_then(|p| read_hermes(p, tz, clock, deadline, now, today))
    {
        Ok(v) => v,
        Err(Unavailable::Database) if ledger_path.is_some() => {
            (unavailable(Unavailable::Database), Vec::new())
        }
        Err(e) => return Err(e),
    };
    let saved_ledger = ledger_path.as_deref().map(usage::load_ledger);
    let (native_sessions, archive_gap, live_claude_owners) = match native_home {
        Some(home) => {
            let mut fallback;
            let cache = match native_cache {
                Some(c) => c,
                None => {
                    fallback = NativeCache::default();
                    &mut fallback
                }
            };
            let mut combined = codex::read_sessions(home, now, &mut cache.codex, deadline)?;
            combined.extend(antigravity::read_sessions(
                home,
                now,
                &mut cache.antigravity,
                deadline,
            )?);
            let saved_claude_ids = saved_ledger
                .as_ref()
                .map(usage::SavedLedger::claude_ids)
                .unwrap_or_default();
            let saved_owners = saved_ledger
                .as_ref()
                .and_then(usage::SavedLedger::claude_owners);
            let (claude_sessions, claude_owners) = claude_code::read_sessions(
                home,
                now,
                &mut cache.claude_code,
                deadline,
                &saved_claude_ids,
                saved_owners,
            )?;
            combined.extend(claude_sessions);
            (combined, cache.codex.archive_gap, claude_owners)
        }
        None => (Vec::new(), false, BTreeMap::new()),
    };
    let ledger_arg = ledger_path.as_deref().zip(saved_ledger);
    let recorded = usage::collect(
        &mut sessions,
        native_sessions,
        tz,
        today,
        ledger_arg,
        live_claude_owners,
        deadline,
    )?;
    // A clock correction can put retained sessions in the future. Apply the
    // live readers’ time fence after persistence so they survive the correction.
    sessions.retain(|session| session.start <= now);
    if value["available"] == false {
        if sessions.is_empty() {
            return Err(Unavailable::Database);
        }
        value["available"] = json!(true);
    }
    // The usage block is the only unbounded-by-design part: halve its row limits until it fits.
    let mut limits = (usage::ROW_LIMIT, usage::SESSION_LIMIT);
    loop {
        value["usage"] = usage::build(
            &sessions,
            now,
            today,
            tz,
            (archive_gap, recorded),
            deadline,
            limits,
        )?;
        check_deadline(deadline)?;
        if python_json_len(&value) < OUTPUT_LIMIT {
            return Ok(value);
        }
        if limits.0 < 8 {
            return Err(Unavailable::Read);
        }
        limits = (limits.0 / 2, limits.1 / 2);
    }
}

fn read_hermes(
    path: &Path,
    tz: &TimeZone,
    clock: impl Fn() -> f64,
    deadline: Instant,
    now: f64,
    today: Date,
) -> Result<(Value, Vec<usage::Session>)> {
    check_deadline(deadline)?;
    let conn =
        read_only_sqlite::open(path, Duration::from_secs(2)).map_err(|_| Unavailable::Database)?;
    // SAFETY: all SQLite work takes place on this thread. conn drops before deadline goes away.
    unsafe {
        ffi::sqlite3_progress_handler(
            conn.handle(),
            1000,
            Some(expired),
            std::ptr::from_ref(&deadline).cast_mut().cast(),
        )
    };
    // The read-only VFS rejects temporary files. GROUP BY and ORDER BY may need temporary storage.
    conn.execute_batch("PRAGMA temp_store=MEMORY")?;
    let detailed = conn.query_row("SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type='table' AND name='session_model_usage')", [], |row| row.get(0))?;
    let (totals, models) = legacy(&conn, detailed, &clock)?;
    let mut stmt = conn.prepare("PRAGMA table_info(sessions)")?;
    let columns = stmt
        .query_map([], |row| row.get(1))?
        .collect::<rusqlite::Result<HashSet<String>>>()?;
    let dashboard = dashboard(&conn, now, today, tz, &columns, detailed, deadline)?;
    let insights = insights(&conn, now, today, tz, &columns, deadline)?;
    let value = json!({"available": true, "periodDays": 30, "periodBasis": BASIS,
        "totals": totals, "models": models, "dashboard": dashboard, "insights": insights,
        "usage": null, "unavailableReason": null});
    let sessions = usage::hermes_sessions(&conn, now, tz, &columns, detailed, deadline)?;
    Ok((value, sessions))
}

// Preserve the cap on the previous helper's stdout, including Python's ASCII escaping,
// spaced separators, float exponent spelling and the final newline (added by the caller).
fn python_json_len(value: &Value) -> usize {
    fn string_len(text: &str) -> usize {
        2 + text
            .chars()
            .map(|c| match c {
                '"' | '\\' | '\u{8}' | '\u{c}' | '\n' | '\r' | '\t' => 2,
                '\u{20}'..='\u{7e}' => 1,
                '\0'..='\u{ffff}' => 6,
                _ => 12,
            })
            .sum::<usize>()
    }
    match value {
        Value::Object(map) => {
            2 + 2 * map.len().saturating_sub(1)
                + map
                    .iter()
                    .map(|(key, value)| 2 + string_len(key) + python_json_len(value))
                    .sum::<usize>()
        }
        Value::Array(items) => {
            2 + 2 * items.len().saturating_sub(1) + items.iter().map(python_json_len).sum::<usize>()
        }
        Value::String(text) => string_len(text),
        Value::Number(number) if number.is_f64() => {
            let repr = format!("{:?}", number.as_f64().unwrap_or_default());
            repr.split_once('e')
                .map_or(repr.len(), |(mantissa, exponent)| {
                    mantissa.len() + 2 + exponent.trim_start_matches('-').len().max(2)
                })
        }
        Value::Number(number) => number.to_string().len(),
        Value::Bool(true) | Value::Null => 4,
        Value::Bool(false) => 5,
    }
}

mod antigravity;
mod claude_code;
mod codex;
mod jsonl;
mod usage;
use usage::{NativePart, NativeSession};

#[cfg(test)]
mod tests;
