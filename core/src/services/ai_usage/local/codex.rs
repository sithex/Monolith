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

use super::jsonl::{parse_ts, project_from_cwd, real_dir, Cursor, FileStamp, MAX_CACHED_FILES};
use super::{check_deadline, redact_text, NativePart, NativeSession, Result};
use jiff::civil::Date;
use serde_json::Value;
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    fs,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    time::Instant,
};

#[derive(Clone, Copy, Default, PartialEq, Eq)]
struct TokenTotals {
    input: u64,
    cached: u64,
    cache_write: u64,
    output: u64,
    reasoning: u64,
}

impl TokenTotals {
    fn from_json_with_prev(v: &Value, prev: Option<Self>) -> Option<Self> {
        let obj = v.as_object()?;
        // A damaged cumulative record must never become a new baseline.
        // Older clients may omit optional counters, but present ones must parse.
        let present = |key: &str| match obj.get(key) {
            Some(val) => Some(Some(val.as_u64()?)),
            None => Some(None),
        };
        // Legacy snapshots may report just one side of the usage.
        if !obj.contains_key("input_tokens") && !obj.contains_key("output_tokens") {
            return None;
        }
        let input = present("input_tokens")?.unwrap_or(0);
        let output = present("output_tokens")?.unwrap_or(0);
        let keep_prev = prev.filter(|p| input >= p.input && output >= p.output);
        let cached =
            present("cached_input_tokens")?.unwrap_or_else(|| keep_prev.map_or(0, |p| p.cached));
        let cache_write = present("cache_write_input_tokens")?
            .unwrap_or_else(|| keep_prev.map_or(0, |p| p.cache_write));
        let reasoning = present("reasoning_output_tokens")?
            .unwrap_or_else(|| keep_prev.map_or(0, |p| p.reasoning));
        let totals = Self {
            input,
            cached,
            cache_write,
            output,
            reasoning,
        };
        (totals.cached <= totals.input && totals.reasoning <= totals.output).then_some(totals)
    }

    fn delta_from(self, prev: Option<Self>) -> Self {
        let Some(p) = prev else {
            return self;
        };
        if self.input >= p.input && self.output >= p.output {
            Self {
                input: self.input - p.input,
                cached: self.cached.saturating_sub(p.cached),
                cache_write: self.cache_write.saturating_sub(p.cache_write),
                output: self.output - p.output,
                reasoning: self.reasoning.saturating_sub(p.reasoning),
            }
        } else {
            // Primary counter reset mid-file: treat this snapshot as a fresh baseline.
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
    cursor: Cursor,
    id: Option<String>,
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
            cursor: Cursor::default(),
            id: None,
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

#[derive(Clone)]
pub(super) struct CachedFile {
    stamp: FileStamp,
    parsed: ParsedCodex,
}

#[derive(Default)]
pub(super) struct CodexCache {
    files: HashMap<PathBuf, CachedFile>,
    pub(super) archive_gap: bool,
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

fn parse_dir_date(year: &str, month: &str, day: &str) -> Option<Date> {
    if year.len() != 4 || month.len() != 2 || day.len() != 2 {
        return None;
    }
    let y: i16 = year.parse().ok()?;
    let m: i8 = month.parse().ok()?;
    let d: i8 = day.parse().ok()?;
    Date::new(y, m, d).ok()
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
            if let Some(id) = payload
                .get("id")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty() && s.len() <= 256)
            {
                state.id = Some(id.to_owned());
            }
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
                    state.title = redact_text(title, 80);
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
                .and_then(|v| TokenTotals::from_json_with_prev(v, state.prev_total))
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
            entry.calls = entry.calls.saturating_add(1);
            entry.input = entry.input.saturating_add(uncached_input);
            entry.cache_read = entry.cache_read.saturating_add(delta.cached);
            entry.cache_write = entry.cache_write.saturating_add(delta.cache_write);
            entry.output = entry.output.saturating_add(delta.output);
            entry.reasoning = entry.reasoning.saturating_add(delta.reasoning);
        }
        _ => {}
    }
}

// Archived rollouts are immutable snapshots. Decode only on a stamp change.
// Give the decoder the checked file descriptor, never a path from the transcript.
// Do not accept partial results from a missing decoder or corrupt archive.
fn read_archive(
    path: &Path,
    stamp: FileStamp,
    state: &mut ParsedCodex,
    deadline: Instant,
) -> Result<bool> {
    let Some(file) = stamp.open(path) else {
        return Ok(false);
    };
    let Ok(mut child) = Command::new("/usr/bin/zstd")
        .args(["-dcq", "-M64MB"])
        .env_clear()
        .stdin(file)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
    else {
        return Ok(false);
    };
    let scan = child
        .stdout
        .take()
        .map(|out| Cursor::default().scan(out, deadline, |line| process_line(line, state)));
    if !matches!(scan, Some(Ok(_))) {
        let _ = child.kill();
    }
    let success = child.wait().is_ok_and(|status| status.success());
    check_deadline(deadline)?;
    Ok(success && matches!(scan, Some(Ok(_))))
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
    cache: &mut CodexCache,
    deadline: Instant,
) -> Result<Vec<NativeSession>> {
    cache.archive_gap = false;
    let root = home.join(".codex/sessions");
    if !real_dir(&root) {
        cache.files.clear();
        return Ok(Vec::new());
    }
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
                let Some(_) = parse_dir_date(&year, &month, &day) else {
                    continue;
                };
                let d_path = d_entry.path();
                if !real_dir(&d_path) {
                    continue;
                }
                for (name, f_entry) in dir_entries(&d_path) {
                    if !name.starts_with("rollout-")
                        || !(name.ends_with(".jsonl") || name.ends_with(".jsonl.zst"))
                    {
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
        let archived = path.extension().is_some_and(|ext| ext == "zst");
        if archived && seen.contains(&path.with_extension("")) {
            continue;
        }
        let cached = cache.files.get(&path);
        let parsed = if let Some(hit) = cached.filter(|entry| entry.stamp == stamp) {
            #[cfg(test)]
            {
                cache.cache_hits += 1;
            }
            hit.parsed.clone()
        } else {
            let previous = cached.filter(|entry| !archived && stamp.grew_from(entry.stamp));
            let mut next = ParsedCodex::default();
            if archived {
                if !read_archive(&path, stamp, &mut next, deadline)? {
                    cache.archive_gap = true;
                    continue;
                }
                #[cfg(test)]
                {
                    cache.full_parses += 1;
                }
            } else {
                let old = previous
                    .map(|entry| entry.parsed.cursor)
                    .unwrap_or_default();
                let Some((reader, cursor, resume)) = stamp.read_from(&path, old) else {
                    continue;
                };
                if let Some(entry) = previous.filter(|_| resume) {
                    next = entry.parsed.clone();
                }
                next.cursor =
                    cursor.scan(reader, deadline, |line| process_line(line, &mut next))?;
                #[cfg(test)]
                if resume {
                    cache.incremental_appends += 1;
                } else {
                    cache.full_parses += 1;
                }
            }
            if cached.is_some() || cache.files.len() < MAX_CACHED_FILES {
                cache.files.insert(
                    path.clone(),
                    CachedFile {
                        stamp,
                        parsed: next.clone(),
                    },
                );
            }
            next
        };
        let Some(start) = parsed.start.or(parsed.earliest_ts) else {
            continue;
        };
        if start > now {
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
                cache_write_1h: 0.0,
                output: m.output as f64,
                reasoning: m.reasoning as f64,
            })
            .collect();
        // Old rollouts may have no metadata. Compression must not change their key.
        let id = parsed.id.unwrap_or_else(|| {
            let name = path.file_name().unwrap_or_default().to_string_lossy();
            format!("file:{}", name.trim_end_matches(".zst"))
        });
        sessions.push(NativeSession {
            id,
            start,
            last: parsed.last,
            env: parsed.env,
            provider: "codex",
            source: "codex-cli",
            preview: None,
            title: parsed.title,
            project: parsed.project,
            parts,
        });
    }
    Ok(sessions)
}
