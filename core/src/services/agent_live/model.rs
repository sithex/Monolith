//! Habby's Live model, ported from the QML agent-live-model.js and originally
//! metrics-model.ts. Log events are kept as typed data until the compact reply.

use regex::{Captures, Regex};
use serde::Serialize;
use serde_json::{json, Value};
use std::{
    collections::{HashMap, VecDeque},
    sync::LazyLock,
};

struct Price {
    input: f64,
    output: f64,
    cache_read: f64,
    cache_write: f64,
}

fn price_for(model: Option<&str>) -> Option<&'static Price> {
    static PRICES: LazyLock<Vec<(Regex, Price)>> = LazyLock::new(|| {
        // Aligned with ai_usage::local::usage::PRICES (checked 2026-12); retains fable-5-1 for Live fixtures.
        [
            ("fable-5-2", 8.0, 40.0, 0.2, 10.0),
            ("fable-5-1", 10.0, 50.0, 0.25, 12.5),
            ("opus-5-5", 4.0, 20.0, 0.2, 5.0),
            (
                "opus-5|opus-4-8|opus-4-7|opus-4-6|opus-4-5",
                5.0,
                25.0,
                0.5,
                6.25,
            ),
            ("sonnet-5-5", 2.0, 10.0, 0.1, 2.5),
            ("sonnet-5", 2.0, 10.0, 0.2, 2.5),
            (
                "sonnet-4-6|sonnet-4-5|sonnet-4|3-5-sonnet",
                3.0,
                15.0,
                0.3,
                3.75,
            ),
            ("haiku-4-5", 1.0, 5.0, 0.1, 1.25),
        ]
        .into_iter()
        .map(|(ids, input, output, cache_read, cache_write)| {
            let pattern =
                format!(r"(?:^|[^A-Za-z0-9])(?i-u:(?:{ids})(?:-[0-9]{{8}})?(?:\[[a-z0-9]+\])?)$");
            (
                regex(&pattern),
                Price {
                    input,
                    output,
                    cache_read,
                    cache_write,
                },
            )
        })
        .collect()
    });
    let model = model?;
    PRICES
        .iter()
        .find(|(re, _)| re.is_match(model))
        .map(|(_, p)| p)
}

#[allow(clippy::expect_used)]
fn regex(pattern: &str) -> Regex {
    Regex::new(pattern).expect("static Agent Live regex")
}

// ECMAScript whitespace (used by the original QML regexes).
const SPACE: &str = r"\x{0009}-\x{000d} \x{00a0}\x{1680}\x{2000}-\x{200a}\x{2028}\x{2029}\x{202f}\x{205f}\x{3000}\x{feff}";
static CALL: LazyLock<Regex> = LazyLock::new(|| {
    regex(&format!(
        r"\[(?P<sid>[^\]{SPACE}]+)\] agent\.conversation_loop: API call #(?P<n>[0-9]+): model=(?P<model>[^{SPACE}]+) provider=(?P<provider>[^{SPACE}]+) in=(?P<in>[0-9]+) out=(?P<out>[0-9]+) total=[0-9]+ latency=(?P<lat>[0-9.]+)s(?: cache=(?P<read>[0-9]+)/[0-9]+ \((?P<pct>[0-9]+)%\))?(?: write=(?P<write>[0-9]+))?(?: id=(?P<id>[^{SPACE}]+))?(?: upstream=(?P<up>[^{SPACE}]+))?"
    ))
});
static CALL_UNKNOWN: LazyLock<Regex> = LazyLock::new(|| {
    regex(&format!(
        r"\[(?P<sid>[^\]{SPACE}]+)\] agent\.conversation_loop: API call #(?P<n>[0-9]+): model=(?P<model>[^{SPACE}]+) provider=(?P<provider>[^{SPACE}]+) in=\? out=\?"
    ))
});
static TURN_END: LazyLock<Regex> = LazyLock::new(|| {
    regex(&format!(
        r"\[(?P<sid>[^\]{SPACE}]+)\] agent\.conversation_loop: Turn ended: reason=(?P<reason>[^{SPACE}(]+)"
    ))
});
static TOOL: LazyLock<Regex> = LazyLock::new(|| {
    regex(&format!(
        r"\[(?P<sid>[^\]{SPACE}]+)\] agent\.tool_executor: [Tt]ool (?P<tool>[A-Za-z0-9_.:-]+) (?P<status>completed|failed|returned error) \((?P<secs>[0-9.]+)s"
    ))
});
static CONTEXT: LazyLock<Regex> = LazyLock::new(|| {
    regex(&format!(
        r"(?:\[(?P<sid>[^\]{SPACE}]+)\] )?agent\.context_compressor: Context compressor initialized: [^\r\n\x{{2028}}\x{{2029}}]*?context_length=(?P<len>[0-9]+)"
    ))
});
static ERROR: LazyLock<Regex> = LazyLock::new(|| {
    regex(&format!(
        r"^[^{SPACE}]+ [^{SPACE}]+ (?:ERROR|WARNING) \[(?P<sid>[^\]{SPACE}]+)\] agent\.conversation_loop: (?:API call failed|Retrying API call)"
    ))
});
static RATE_LIMIT: LazyLock<Regex> =
    LazyLock::new(|| regex(r"(?i:429|rate[^\r\n\x{2028}\x{2029}\x{10000}-\x{10ffff}]?limit)"));
static OVERLOADED: LazyLock<Regex> = LazyLock::new(|| regex(r"(?i-u:overloaded|529)"));
static TIME: LazyLock<Regex> = LazyLock::new(|| {
    regex(r"^([0-9]{4})-([0-9]{2})-([0-9]{2}) ([0-9]{2}):([0-9]{2}):([0-9]{2}),([0-9]{3}) ")
});

fn log_time(m: &Captures<'_>, tz: &jiff::tz::TimeZone) -> Option<f64> {
    // Match the JS multi-argument Date constructor, including overflowing calendar
    // fields, its 1900 offset for two-digit years, and compatible DST disambiguation.
    let n = |i: usize| m[i].parse::<i64>().ok();
    let year = n(1)?;
    let year = if year < 100 { year + 1900 } else { year };
    let date = jiff::civil::date(year as i16, 1, 1)
        .checked_add(jiff::Span::new().months(n(2)? - 1).days(n(3)? - 1))
        .ok()?;
    let dt = date
        .at(0, 0, 0, 0)
        .checked_add(
            jiff::Span::new()
                .hours(n(4)?)
                .minutes(n(5)?)
                .seconds(n(6)?)
                .milliseconds(n(7)?),
        )
        .ok()?;
    Some(dt.to_zoned(tz.clone()).ok()?.timestamp().as_millisecond() as f64)
}

// JSON numbers cannot carry JS's NaN and infinities. The view adapter revives
// these spellings on log number fields only (e.g. a malformed "latency=...s").
fn serialize_number<S: serde::Serializer>(n: f64, serializer: S) -> Result<S::Ok, S::Error> {
    if n.is_finite() {
        serializer.serialize_f64(n)
    } else if n.is_nan() {
        serializer.serialize_str("NaN")
    } else if n.is_sign_positive() {
        serializer.serialize_str("Infinity")
    } else {
        serializer.serialize_str("-Infinity")
    }
}

fn number<S: serde::Serializer>(n: &f64, serializer: S) -> Result<S::Ok, S::Error> {
    serialize_number(*n, serializer)
}

fn optional_number<S: serde::Serializer>(
    n: &Option<f64>,
    serializer: S,
) -> Result<S::Ok, S::Error> {
    match n {
        Some(n) => serialize_number(*n, serializer),
        None => serializer.serialize_none(),
    }
}

#[derive(Serialize)]
#[cfg_attr(test, derive(serde::Deserialize))]
#[serde(rename_all = "camelCase")]
struct Call {
    sid: String,
    #[serde(serialize_with = "number")]
    n: f64,
    model: String,
    provider: String,
    #[serde(serialize_with = "optional_number")]
    prompt: Option<f64>,
    #[serde(serialize_with = "optional_number")]
    output: Option<f64>,
    #[serde(serialize_with = "optional_number")]
    latency_s: Option<f64>,
    #[serde(serialize_with = "optional_number")]
    cache_read: Option<f64>,
    #[serde(serialize_with = "optional_number")]
    cache_write: Option<f64>,
    #[serde(serialize_with = "optional_number")]
    hit_pct: Option<f64>,
    id: Option<String>,
    upstream: Option<String>,
    at: f64,
}

impl Call {
    fn parse(m: &Captures<'_>, at: f64) -> Self {
        let numeric = |field| {
            m.name(field)
                .map(|value| value.as_str().parse().unwrap_or(f64::NAN))
        };
        Self {
            sid: m["sid"].into(),
            n: numeric("n").unwrap_or(f64::NAN),
            model: m["model"].into(),
            provider: m["provider"].into(),
            prompt: numeric("in"),
            output: numeric("out"),
            latency_s: numeric("lat"),
            cache_read: numeric("read"),
            cache_write: numeric("write"),
            hit_pct: numeric("pct"),
            id: m.name("id").map(|v| v.as_str().into()),
            upstream: m.name("up").map(|v| v.as_str().into()),
            at,
        }
    }

    fn has_special(&self) -> bool {
        [
            self.prompt,
            self.output,
            self.latency_s,
            self.cache_read,
            self.cache_write,
            self.hit_pct,
        ]
        .into_iter()
        .flatten()
        .any(|x| !x.is_finite())
    }

    fn cost(&self) -> Option<f64> {
        let p = price_for(Some(&self.model))?;
        let cr = self.cache_read.unwrap_or(0.0);
        let cw = self.cache_write.unwrap_or(0.0);
        let uncached = self.prompt? - cr - cw;
        let input = if uncached < 0.0 { 0.0 } else { uncached };
        Some(
            (input * p.input + self.output? * p.output + cr * p.cache_read + cw * p.cache_write)
                / 1e6,
        )
    }
}

#[derive(Serialize)]
#[cfg_attr(test, derive(serde::Deserialize))]
struct Step {
    tool: String,
    status: String,
    #[serde(serialize_with = "number")]
    ms: f64,
    at: f64,
}

#[derive(Clone, Serialize)]
#[cfg_attr(test, derive(serde::Deserialize))]
struct LogError {
    at: f64,
    what: String,
}

#[derive(Serialize)]
#[cfg_attr(test, derive(serde::Deserialize))]
#[serde(
    tag = "kind",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
enum Event {
    Call {
        call: Call,
    },
    TurnEnd {
        sid: String,
        at: f64,
        reason: String,
    },
    Tool {
        sid: String,
        #[serde(flatten)]
        step: Step,
    },
    Ctx {
        sid: Option<String>,
        at: f64,
        #[serde(serialize_with = "number")]
        context_length: f64,
    },
    Error {
        sid: String,
        #[serde(flatten)]
        error: LogError,
    },
}

fn parse_line(line: &str, tz: &jiff::tz::TimeZone) -> Option<Event> {
    if line.len() > 20_000 && line.encode_utf16().take(20_001).count() > 20_000 {
        return None;
    }
    let time = TIME.captures(line)?;
    let at = || log_time(&time, tz);
    if line.contains("API call #") {
        if let Some(m) = CALL.captures(line).or_else(|| CALL_UNKNOWN.captures(line)) {
            return Some(Event::Call {
                call: Call::parse(&m, at()?),
            });
        }
    }
    if line.contains("Turn ended:") {
        if let Some(m) = TURN_END.captures(line) {
            return Some(Event::TurnEnd {
                sid: m["sid"].into(),
                at: at()?,
                reason: m["reason"].into(),
            });
        }
    }
    if line.contains("agent.tool_executor:") {
        if let Some(m) = TOOL.captures(line) {
            // JS parseFloat accepts the numeric prefix of a malformed latency.
            let mut parts = m["secs"].split('.');
            let whole = parts.next().unwrap_or_default();
            let seconds = match parts.next() {
                Some(fraction) => format!("{whole}.{fraction}").parse::<f64>(),
                None => whole.parse(),
            }
            .unwrap_or(f64::NAN);
            return Some(Event::Tool {
                sid: m["sid"].into(),
                step: Step {
                    tool: m["tool"].into(),
                    status: if &m["status"] == "completed" {
                        "ok"
                    } else {
                        "error"
                    }
                    .into(),
                    ms: js_round(seconds * 1000.0),
                    at: at()?,
                },
            });
        }
    }
    if line.contains("context_length=") {
        if let Some(m) = CONTEXT.captures(line) {
            return Some(Event::Ctx {
                sid: m.name("sid").map(|v| v.as_str().into()),
                at: at()?,
                context_length: m["len"].parse().unwrap_or(f64::NAN),
            });
        }
    }
    let m = ERROR.captures(line)?;
    let what = if RATE_LIMIT.is_match(line) {
        "rate-limited"
    } else if OVERLOADED.is_match(line) {
        "overloaded"
    } else {
        "api-error"
    };
    Some(Event::Error {
        sid: m["sid"].into(),
        error: LogError {
            at: at()?,
            what: what.into(),
        },
    })
}

pub(super) fn js_round(n: f64) -> f64 {
    let lower = n.floor();
    if n - lower >= 0.5 {
        lower + 1.0
    } else {
        lower
    }
}

#[derive(Serialize)]
#[cfg_attr(test, derive(serde::Deserialize))]
#[serde(rename_all = "camelCase")]
struct Turn {
    end_at: f64,
    calls: usize,
    #[serde(serialize_with = "optional_number")]
    cost: Option<f64>,
}

#[derive(Serialize, Default)]
#[serde(rename_all = "camelCase")]
struct Session {
    calls: VecDeque<Call>,
    turn_start: usize,
    last_turn_end_at: Option<f64>,
    turns: VecDeque<Turn>,
    steps: VecDeque<Step>,
    last_error: Option<LogError>,
    #[serde(serialize_with = "optional_number")]
    context_length: Option<f64>,
    last_at: f64,
    #[serde(skip)]
    inserted_at: u64,
    special_numbers: bool,
}

#[derive(Default)]
pub(super) struct LogState {
    sessions: HashMap<String, Session>,
    lines: u64,
    last_error: Option<LogError>,
    last_context_length: Option<f64>,
}

impl LogState {
    fn with_session(&mut self, sid: String, apply: impl FnOnce(&mut Session)) {
        if let Some(session) = self.sessions.get_mut(&sid) {
            apply(session);
            return;
        }
        // JS Map evicts the oldest activity, breaking ties by insertion order.
        // A newly inserted row still has lastAt=0 when eviction is evaluated.
        let mut session = Session {
            inserted_at: self.lines,
            ..Session::default()
        };
        if self.sessions.len() >= 200 {
            let Some((key, oldest)) = self.sessions.iter().min_by(|a, b| {
                a.1.last_at
                    .total_cmp(&b.1.last_at)
                    .then(a.1.inserted_at.cmp(&b.1.inserted_at))
            }) else {
                return;
            };
            if oldest.last_at > 0.0 {
                return;
            }
            let key = key.clone();
            self.sessions.remove(&key);
        }
        apply(&mut session);
        self.sessions.insert(sid, session);
    }

    fn apply(&mut self, event: Event) {
        self.lines += 1;
        match event {
            Event::Call { call } => self.with_session(call.sid.clone(), |s| {
                s.special_numbers |= call.has_special();
                s.last_at = call.at;
                s.calls.push_back(call);
                if s.calls.len() > 120 {
                    s.calls.pop_front();
                    s.turn_start = s.turn_start.saturating_sub(1);
                }
            }),
            Event::TurnEnd { sid, at, .. } => self.with_session(sid, |s| {
                let cost = s
                    .calls
                    .iter()
                    .skip(s.turn_start)
                    .try_fold(0.0, |sum, c| Some(sum + c.cost()?));
                s.special_numbers |= cost.is_some_and(|x| !x.is_finite());
                s.turns.push_back(Turn {
                    end_at: at,
                    calls: s.calls.len() - s.turn_start,
                    cost,
                });
                if s.turns.len() > 50 {
                    s.turns.pop_front();
                }
                s.turn_start = s.calls.len();
                s.last_turn_end_at = Some(at);
                s.last_at = at;
            }),
            Event::Tool { sid, step } => self.with_session(sid, |s| {
                s.special_numbers |= !step.ms.is_finite();
                s.last_at = step.at;
                s.steps.push_back(step);
                if s.steps.len() > 5 {
                    s.steps.pop_front();
                }
            }),
            Event::Error { sid, error } => {
                self.last_error = Some(error.clone());
                self.with_session(sid, |s| s.last_error = Some(error));
            }
            Event::Ctx {
                sid,
                context_length,
                ..
            } => {
                self.last_context_length = Some(context_length);
                if let Some(sid) = sid {
                    self.with_session(sid, |s| {
                        s.special_numbers |= !context_length.is_finite();
                        s.context_length = Some(context_length);
                    });
                }
            }
        }
    }

    pub(super) fn feed(&mut self, lines: &[String]) {
        if lines.is_empty() {
            return;
        }
        self.feed_in_zone(lines, &jiff::tz::TimeZone::system());
    }

    pub(super) fn feed_in_zone(&mut self, lines: &[String], tz: &jiff::tz::TimeZone) {
        for line in lines {
            let line = line.strip_suffix('\r').unwrap_or(line);
            if let Some(event) = parse_line(line, tz) {
                self.apply(event);
            }
        }
    }

    pub(super) fn rows(&self, main: Option<&str>) -> Value {
        if main.is_none() {
            return json!({});
        }
        let rows = self.sessions.iter().map(|(id, session)| {
            let row = if main == Some(id.as_str()) {
                json!(session)
            } else {
                // Any retained session can appear under the selected session (including
                // children of last-good DB rows on a busy tick). Only send fields a
                // child can display.
                let calls = session.calls.iter().rev().take(20).rev().map(|c| {
                    json!({ "output": Number(c.output.unwrap_or(0.0)) })
                }).collect::<Vec<_>>();
                json!({
                    "calls": calls, "callCount": session.calls.len(),
                    "turnStart": session.turn_start, "steps": session.steps, "lastAt": session.last_at,
                    "specialNumbers": session.special_numbers,
                    "lastModel": session.calls.back().map(|c| &c.model),
                })
            };
            (id.clone(), row)
        });
        Value::Object(rows.collect())
    }
}

struct Number(f64);
impl Serialize for Number {
    fn serialize<S: serde::Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serialize_number(self.0, serializer)
    }
}

#[cfg(test)]
pub(super) fn probe_parse(line: &str) -> Value {
    json!(parse_line(line, &jiff::tz::TimeZone::system()))
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
pub(super) fn probe_state(events: Value) -> Value {
    let mut state = LogState::default();
    for event in serde_json::from_value::<Vec<Event>>(events).unwrap() {
        state.apply(event);
    }
    json!({
        "sessions": state.sessions,
        "lines": state.lines,
        "lastError": state.last_error,
        "lastContextLength": state.last_context_length,
    })
}
