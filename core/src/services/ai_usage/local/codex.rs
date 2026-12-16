//! Incremental read-only Codex CLI session reader (`<home>/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`).
//!
//! Each rollout file records cumulative `total_token_usage` and per-call `last_token_usage` on
//! `event_msg` (`payload.type = "token_count"`). Consecutive events can repeat the same
//! `total_token_usage` (e.g. rate-limit snapshots); deduplicating on `total_token_usage` and
//! attributing deltas to the active `turn_context.model` preserves exact per-model sums that match
//! the session's final cumulative totals.
//!
//! Codex `input_tokens` includes `cached_input_tokens`; this reader normalises `input` to
//! uncached input (`input_tokens.saturating_sub(cached_input_tokens)`) and `cache_read` to
//! `cached_input_tokens`.

use super::{check_deadline, local_date, truncate, NativePart, NativeSession, Result};
use jiff::{civil::Date, tz::TimeZone, Timestamp};
use serde_json::Value;
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    fs,
    io::{Read, Seek, SeekFrom},
    os::unix::fs::{MetadataExt, OpenOptionsExt},
    path::{Path, PathBuf},
    time::Instant,
};

const MAX_LINE: usize = 16 * 1024 * 1024;
const READ_CHUNK: usize = 256 * 1024;
const MAX_CACHED_FILES: usize = 5000;

#[derive(Clone, Copy, Default, PartialEq, Eq)]
struct TokenTotals {
    input: u64,
    cached: u64,
    cache_write: u64,
    output: u64,
    reasoning: u64,
}

impl TokenTotals {
    fn from_json(v: &Value) -> Option<Self> {
        let obj = v.as_object()?;
        Some(Self {
            input: obj.get("input_tokens").and_then(Value::as_u64).unwrap_or(0),
            cached: obj
                .get("cached_input_tokens")
                .and_then(Value::as_u64)
                .unwrap_or(0),
            cache_write: obj
                .get("cache_write_input_tokens")
                .and_then(Value::as_u64)
                .unwrap_or(0),
            output: obj
                .get("output_tokens")
                .and_then(Value::as_u64)
                .unwrap_or(0),
            reasoning: obj
                .get("reasoning_output_tokens")
                .and_then(Value::as_u64)
                .unwrap_or(0),
        })
    }

    fn delta_from(self, prev: Option<Self>) -> Self {
        let Some(p) = prev else {
            return self;
        };
        if self.input >= p.input
            && self.cached >= p.cached
            && self.cache_write >= p.cache_write
            && self.output >= p.output
            && self.reasoning >= p.reasoning
        {
            Self {
                input: self.input - p.input,
                cached: self.cached - p.cached,
                cache_write: self.cache_write - p.cache_write,
                output: self.output - p.output,
                reasoning: self.reasoning - p.reasoning,
            }
        } else {
            // Counter reset mid-file: treat this snapshot as a fresh baseline.
            self
        }
    }
}

#[derive(Clone)]
struct ModelAccum {
    calls: u64,
    input: u64,
    cache_read: u64,
    cache_write: u64,
    output: u64,
    reasoning: u64,
}

#[derive(Clone)]
struct ParsedCodex {
    offset: u64,
    skipping_huge: bool,
    start: Option<f64>,
    earliest_ts: Option<f64>,
    last: Option<f64>,
    env: &'static str,
    project: String,
    title: String,
    current_model: Option<String>,
    prev_total: Option<TokenTotals>,
    models: BTreeMap<String, ModelAccum>,
}

impl Default for ParsedCodex {
    fn default() -> Self {
        Self {
            offset: 0,
            skipping_huge: false,
            start: None,
            earliest_ts: None,
            last: None,
            env: "cli",
            project: "Unknown project".to_owned(),
            title: String::new(),
            current_model: None,
            prev_total: None,
            models: BTreeMap::new(),
        }
    }
}

#[derive(Clone, PartialEq, Eq)]
struct FileStamp {
    ino: u64,
    len: u64,
    mtime_sec: i64,
    mtime_nsec: i64,
}

impl FileStamp {
    fn from_meta(m: &fs::Metadata) -> Self {
        Self {
            ino: m.ino(),
            len: m.len(),
            mtime_sec: m.mtime(),
            mtime_nsec: m.mtime_nsec(),
        }
    }
}

#[derive(Clone)]
pub(super) struct CachedFile {
    stamp: FileStamp,
    parsed: ParsedCodex,
}

#[derive(Default)]
pub(super) struct CodexCache {
    files: HashMap<PathBuf, CachedFile>,
    #[cfg(test)]
    pub(super) full_parses: usize,
    #[cfg(test)]
    pub(super) incremental_appends: usize,
    #[cfg(test)]
    pub(super) cache_hits: usize,
}

impl CodexCache {
    #[cfg(test)]
    pub(super) fn reset_stats(&mut self) {
        self.full_parses = 0;
        self.incremental_appends = 0;
        self.cache_hits = 0;
    }
}

fn open_read_regular(path: &Path) -> std::io::Result<(fs::File, FileStamp)> {
    let f = fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)?;
    let m = f.metadata()?;
    if !m.is_file() {
        return Err(std::io::Error::new(
            std::io::ErrorKind::InvalidInput,
            "not a regular file",
        ));
    }
    Ok((f, FileStamp::from_meta(&m)))
}

fn real_dir(dir: &Path) -> bool {
    fs::symlink_metadata(dir).is_ok_and(|m| m.file_type().is_dir())
}

fn parse_dir_date(year: &str, month: &str, day: &str) -> Option<Date> {
    if year.len() != 4 || month.len() != 2 || day.len() != 2 {
        return None;
    }
    let y: i16 = year.parse().ok()?;
    let m: i8 = month.parse().ok()?;
    let d: i8 = day.parse().ok()?;
    Date::new(y, m, d).ok()
}

fn parse_ts(text: &str) -> Option<f64> {
    let ts: Timestamp = text.parse().ok()?;
    Some(ts.as_second() as f64 + f64::from(ts.subsec_nanosecond()) / 1e9)
}

fn map_env(source: &str, originator: &str) -> &'static str {
    let s = source.to_lowercase();
    let o = originator.to_lowercase();
    if s.contains("vscode") || o.contains("vscode") {
        "vscode"
    } else if s.contains("desktop") || o.contains("desktop") {
        "desktop"
    } else {
        "cli"
    }
}

fn project_from_cwd(cwd: &str) -> Option<String> {
    let name = cwd
        .rsplit('/')
        .find(|part| !part.is_empty() && *part != ".");
    name.map(|n| truncate(n, 120))
}

fn might_be_relevant(line: &[u8]) -> bool {
    let Ok(s) = std::str::from_utf8(line) else {
        return false;
    };
    s.contains("\"session_meta\"")
        || s.contains("\"turn_context\"")
        || s.contains("\"token_count\"")
}

fn process_line(line: &[u8], state: &mut ParsedCodex) {
    if line.is_empty() || !might_be_relevant(line) {
        return;
    }
    let Ok(v) = serde_json::from_slice::<Value>(line) else {
        return;
    };
    let Some(obj) = v.as_object() else {
        return;
    };
    let top_ts = obj
        .get("timestamp")
        .and_then(Value::as_str)
        .and_then(parse_ts);
    if let Some(ts) = top_ts {
        state.earliest_ts = Some(state.earliest_ts.map_or(ts, |prev| prev.min(ts)));
        state.last = Some(state.last.map_or(ts, |prev| prev.max(ts)));
    }
    let Some(kind) = obj.get("type").and_then(Value::as_str) else {
        return;
    };
    let Some(payload) = obj.get("payload").and_then(Value::as_object) else {
        return;
    };
    match kind {
        "session_meta" => {
            let meta_ts = payload
                .get("timestamp")
                .and_then(Value::as_str)
                .and_then(parse_ts)
                .or(top_ts);
            if let Some(ts) = meta_ts {
                state.start = Some(state.start.map_or(ts, |prev| prev.min(ts)));
            }
            let src = payload.get("source").and_then(Value::as_str).unwrap_or("");
            let orig = payload
                .get("originator")
                .and_then(Value::as_str)
                .unwrap_or("");
            state.env = map_env(src, orig);
            if let Some(cwd) = payload.get("cwd").and_then(Value::as_str) {
                if let Some(name) = project_from_cwd(cwd) {
                    state.project = name;
                }
            }
            if state.title.is_empty() {
                if let Some(title) = payload.get("title").and_then(Value::as_str) {
                    state.title = truncate(title, 80);
                }
            }
        }
        "turn_context" => {
            if let Some(model) = payload
                .get("model")
                .and_then(Value::as_str)
                .filter(|m| !m.is_empty())
            {
                state.current_model = Some(model.to_owned());
            }
            if state.project == "Unknown project" {
                if let Some(cwd) = payload.get("cwd").and_then(Value::as_str) {
                    if let Some(name) = project_from_cwd(cwd) {
                        state.project = name;
                    }
                }
            }
        }
        "event_msg" => {
            if payload.get("type").and_then(Value::as_str) != Some("token_count") {
                return;
            }
            let Some(info) = payload.get("info").and_then(Value::as_object) else {
                return;
            };
            let Some(tot) = info
                .get("total_token_usage")
                .and_then(TokenTotals::from_json)
            else {
                return;
            };
            if state.prev_total == Some(tot) {
                return;
            }
            let delta = tot.delta_from(state.prev_total);
            state.prev_total = Some(tot);
            let uncached_input = delta.input.saturating_sub(delta.cached);
            let model = state
                .current_model
                .clone()
                .unwrap_or_else(|| "Unknown model".to_owned());
            let entry = state.models.entry(model).or_insert(ModelAccum {
                calls: 0,
                input: 0,
                cache_read: 0,
                cache_write: 0,
                output: 0,
                reasoning: 0,
            });
            entry.calls += 1;
            entry.input += uncached_input;
            entry.cache_read += delta.cached;
            entry.cache_write += delta.cache_write;
            entry.output += delta.output;
            entry.reasoning += delta.reasoning;
        }
        _ => {}
    }
}

fn read_incremental(path: &Path, state: &mut ParsedCodex, expected: &FileStamp) -> bool {
    let Ok((mut file, actual)) = open_read_regular(path) else {
        return false;
    };
    if actual.ino != expected.ino || actual.len < state.offset {
        *state = ParsedCodex::default();
    }
    let start_off = state.offset;
    if start_off >= actual.len {
        return true;
    }
    if file.seek(SeekFrom::Start(start_off)).is_err() {
        return false;
    }
    let mut buf = vec![0u8; READ_CHUNK];
    let mut carry = Vec::new();
    let mut read_at = start_off;
    while read_at < actual.len {
        let want = buf.len().min((actual.len - read_at) as usize);
        let n = match file.read(&mut buf[..want]) {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => return false,
        };
        let chunk = &buf[..n];
        let mut s = 0;
        while let Some(rel) = chunk[s..].iter().position(|&b| b == b'\n') {
            let i = s + rel;
            if state.skipping_huge {
                state.skipping_huge = false;
            } else if carry.len() + (i - s) <= MAX_LINE {
                if carry.is_empty() {
                    process_line(&chunk[s..i], state);
                } else {
                    carry.extend_from_slice(&chunk[s..i]);
                    process_line(&carry, state);
                }
            }
            carry.clear();
            state.offset = read_at + i as u64 + 1;
            s = i + 1;
        }
        if !state.skipping_huge && s < n {
            if carry.len() + (n - s) > MAX_LINE {
                carry.clear();
                state.skipping_huge = true;
                state.offset = read_at + n as u64;
            } else {
                carry.extend_from_slice(&chunk[s..]);
            }
        } else if state.skipping_huge {
            state.offset = read_at + n as u64;
        }
        read_at += n as u64;
    }
    true
}

fn dir_entries(dir: &Path) -> Vec<(String, fs::DirEntry)> {
    if !real_dir(dir) {
        return Vec::new();
    }
    let Ok(rd) = fs::read_dir(dir) else {
        return Vec::new();
    };
    rd.flatten()
        .filter_map(|e| Some((e.file_name().into_string().ok()?, e)))
        .collect()
}

pub(super) fn read_sessions(
    home: &Path,
    now: f64,
    first_day: Date,
    tz: &TimeZone,
    cache: &mut CodexCache,
    deadline: Instant,
) -> Result<Vec<NativeSession>> {
    let root = home.join(".codex/sessions");
    if !real_dir(&root) {
        cache.files.clear();
        return Ok(Vec::new());
    }
    // Subtract 2 days from first_day for directory pruning so timezone offsets across UTC/local
    // day boundaries never prune an active 90-day session.
    let dir_cutoff = first_day
        .checked_sub(jiff::Span::new().days(2))
        .unwrap_or(first_day);
    let mut candidate_paths = Vec::new();
    for (year, y_entry) in dir_entries(&root) {
        check_deadline(deadline)?;
        if year.len() != 4 || !year.bytes().all(|b| b.is_ascii_digit()) {
            continue;
        }
        let y_path = y_entry.path();
        if !real_dir(&y_path) {
            continue;
        }
        for (month, m_entry) in dir_entries(&y_path) {
            if month.len() != 2 || !month.bytes().all(|b| b.is_ascii_digit()) {
                continue;
            }
            let m_path = m_entry.path();
            if !real_dir(&m_path) {
                continue;
            }
            for (day, d_entry) in dir_entries(&m_path) {
                let Some(dir_date) = parse_dir_date(&year, &month, &day) else {
                    continue;
                };
                if dir_date < dir_cutoff {
                    continue;
                }
                let d_path = d_entry.path();
                if !real_dir(&d_path) {
                    continue;
                }
                for (name, f_entry) in dir_entries(&d_path) {
                    if !name.starts_with("rollout-") || !name.ends_with(".jsonl") {
                        continue;
                    }
                    let Ok(meta) = fs::symlink_metadata(f_entry.path()) else {
                        continue;
                    };
                    if !meta.file_type().is_file() {
                        continue;
                    }
                    candidate_paths.push((f_entry.path(), FileStamp::from_meta(&meta)));
                }
            }
        }
    }

    let seen: HashSet<PathBuf> = candidate_paths.iter().map(|(p, _)| p.clone()).collect();
    cache.files.retain(|k, _| seen.contains(k));

    let mut sessions = Vec::with_capacity(candidate_paths.len());
    for (path, stamp) in candidate_paths {
        check_deadline(deadline)?;
        let parsed = match cache.files.get_mut(&path) {
            Some(entry) if entry.stamp == stamp => {
                #[cfg(test)]
                {
                    cache.cache_hits += 1;
                }
                entry.parsed.clone()
            }
            Some(entry) => {
                let reset = entry.stamp.ino != stamp.ino
                    || stamp.len < entry.stamp.len
                    || (stamp.len == entry.stamp.len && entry.stamp != stamp);
                if reset {
                    entry.parsed = ParsedCodex::default();
                }
                if read_incremental(&path, &mut entry.parsed, &stamp) {
                    #[cfg(test)]
                    {
                        if reset {
                            cache.full_parses += 1;
                        } else {
                            cache.incremental_appends += 1;
                        }
                    }
                    entry.stamp = stamp;
                    entry.parsed.clone()
                } else {
                    continue;
                }
            }
            None => {
                let mut parsed = ParsedCodex::default();
                if !read_incremental(&path, &mut parsed, &stamp) {
                    continue;
                }
                #[cfg(test)]
                {
                    cache.full_parses += 1;
                }
                if cache.files.len() < MAX_CACHED_FILES {
                    cache.files.insert(
                        path,
                        CachedFile {
                            stamp,
                            parsed: parsed.clone(),
                        },
                    );
                }
                parsed
            }
        };
        let Some(start) = parsed.start.or(parsed.earliest_ts) else {
            continue;
        };
        if start > now {
            continue;
        }
        // Only emit sessions whose local start date is at least `first_day` (matching Hermes).
        if local_date(start, tz)? < first_day {
            continue;
        }
        let parts = parsed
            .models
            .iter()
            .filter(|(_, m)| m.calls > 0)
            .map(|(model, m)| NativePart {
                model: model.clone(),
                calls: m.calls as f64,
                input: m.input as f64,
                cache_read: m.cache_read as f64,
                cache_write: m.cache_write as f64,
                output: m.output as f64,
                reasoning: m.reasoning as f64,
            })
            .collect();
        sessions.push(NativeSession {
            start,
            last: parsed.last,
            env: parsed.env,
            provider: "codex",
            source: "codex-cli",
            title: parsed.title,
            project: parsed.project,
            parts,
        });
    }
    Ok(sessions)
}
