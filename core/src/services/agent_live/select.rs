//! Habby's active session and snapshot policy, from QML agent-live-model.js.

use super::model::js_round;
use crate::contract::agent_live::{
    AgentLiveCandidate, AgentLiveProc, AgentLiveRaw, AgentLiveSnapshot, AgentLiveView,
};
use serde::Serialize;
#[cfg(test)]
use serde_json::json;
use serde_json::{Map, Value};
use std::collections::{HashMap, HashSet};

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Entry<'a> {
    pid: f64,
    session_id: &'a str,
    surface: Option<&'a str>,
    started_at: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    chat_id: Option<&'a str>,
    #[serde(skip_serializing_if = "Option::is_none")]
    platform: Option<Option<&'a str>>,
}

fn timestamp(value: &Value) -> Option<f64> {
    let number = |x| js_round(if x < 1e11 { x * 1000.0 } else { x });
    if let Some(x) = value.as_f64() {
        return Some(number(x));
    }
    let text = value.as_str()?.trim_matches(js_space);
    if text.is_empty() {
        return None;
    }
    let digits = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
    if text
        .split_once('.')
        .map_or_else(|| digits(text), |(a, b)| digits(a) && digits(b))
    {
        return text
            .parse::<f64>()
            .ok()
            .filter(|x| x.is_finite())
            .map(number);
    }
    if let Ok(ts) = text.parse::<jiff::Timestamp>() {
        return Some(ts.as_millisecond() as f64);
    }
    // ISO date-only strings are UTC; ISO date and time without an offset is local.
    if let Ok(date) = text.parse::<jiff::civil::Date>() {
        return Some(
            date.at(0, 0, 0, 0)
                .to_zoned(jiff::tz::TimeZone::UTC)
                .ok()?
                .timestamp()
                .as_millisecond() as f64,
        );
    }
    if let Ok(dt) = text.parse::<jiff::civil::DateTime>() {
        return Some(
            dt.to_zoned(jiff::tz::TimeZone::system())
                .ok()?
                .timestamp()
                .as_millisecond() as f64,
        );
    }
    // Older snapshots can carry RFC 2822 timestamps.
    jiff::fmt::rfc2822::parse(text)
        .ok()
        .map(|ts| ts.timestamp().as_millisecond() as f64)
}

pub(super) fn js_space(c: char) -> bool {
    matches!(c, ' ' | '\t'..='\r' | '\u{00a0}' | '\u{1680}' | '\u{2000}'..='\u{200a}' | '\u{2028}' | '\u{2029}' | '\u{202f}' | '\u{205f}' | '\u{3000}' | '\u{feff}')
}

fn parse_entries(raw: &Value) -> Vec<Entry<'_>> {
    raw["entries"]
        .as_array()
        .or_else(|| raw.as_array())
        .into_iter()
        .flatten()
        .filter_map(|v| {
            let chat_id = v["metadata"]["chat_id"]
                .as_str()
                .filter(|id| !id.is_empty());
            Some(Entry {
                pid: v["pid"].as_f64()?,
                session_id: v["session_id"].as_str()?,
                surface: v["surface"].as_str(),
                started_at: timestamp(&v["started_at"]),
                chat_id,
                platform: chat_id.map(|_| v["metadata"]["platform"].as_str()),
            })
        })
        .collect()
}

struct Processes {
    alive: HashSet<u32>,
    children: HashMap<u32, Vec<u32>>,
}

impl Processes {
    fn new(procs: &[AgentLiveProc]) -> Self {
        let mut out = Self {
            alive: HashSet::new(),
            children: HashMap::new(),
        };
        for p in procs {
            out.alive.insert(p.pid);
            if p.pid != p.ppid {
                out.children.entry(p.ppid).or_default().push(p.pid);
            }
        }
        out
    }

    fn descendants(&self, root: u32) -> HashSet<u32> {
        let mut stack = vec![root];
        let mut seen = HashSet::new();
        while let Some(pid) = stack.pop() {
            for &child in self.children.get(&pid).into_iter().flatten() {
                if seen.insert(child) {
                    stack.push(child);
                }
            }
        }
        seen
    }
}

fn set_has_pid(pids: &HashSet<u32>, pid: f64) -> bool {
    let key = pid as u32;
    f64::from(key) == pid && pids.contains(&key)
}

fn choose_entry<'a, 'data>(
    entries: &'a [Entry<'data>],
    procs: Option<&Processes>,
    terminal_pid: Option<u32>,
    island_pid: u32,
) -> (Option<&'a Entry<'data>>, &'static str) {
    let best = |matches: &dyn Fn(&Entry<'_>) -> bool| {
        // min_by keeps the first entry on ties, matching JS stable sort.
        entries.iter().filter(|e| matches(e)).min_by(|a, b| {
            let sort_key = |e: &Entry<'_>| (e.surface != Some("tui"), -e.started_at.unwrap_or(0.0));
            sort_key(a)
                .partial_cmp(&sort_key(b))
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    };
    if let Some(pid) = terminal_pid {
        let mut mine = procs.map(|p| p.descendants(pid)).unwrap_or_default();
        mine.insert(pid);
        if let Some(entry) = best(&|e| set_has_pid(&mine, e.pid)) {
            return (Some(entry), "habby-child");
        }
        if let Some(entry) = procs.and_then(|p| {
            best(&|e| e.surface == Some("gateway:local") && set_has_pid(&p.alive, e.pid))
        }) {
            return (Some(entry), "gateway-local");
        }
    }
    if let Some(p) = procs {
        let mine = p.descendants(island_pid);
        if let Some(entry) = best(&|e| set_has_pid(&mine, e.pid)) {
            return (Some(entry), "habby-child");
        }
        if let Some(entry) = best(&|e| set_has_pid(&p.alive, e.pid)) {
            return (Some(entry), "newest-live");
        }
    } else if let Some(entry) = best(&|_| true) {
        return (Some(entry), "unverified");
    }
    (None, "none")
}

fn snapshot_sessions(f: &AgentLiveSnapshot) -> Option<&Map<String, Value>> {
    f.data["sessions"].as_object()
}

fn knows(f: &AgentLiveSnapshot, id: &str) -> bool {
    snapshot_sessions(f)
        .and_then(|s| s.get(id))
        .is_some_and(Value::is_object)
}

fn canonical_id<'a>(entry: &Entry<'a>, files: &[&AgentLiveSnapshot]) -> &'a str {
    let Some(chat) = entry.chat_id.filter(|&chat| chat != entry.session_id) else {
        return entry.session_id;
    };
    if files.iter().any(|f| knows(f, entry.session_id)) {
        return entry.session_id;
    }
    if files.iter().any(|f| knows(f, chat))
        || entry.platform == Some(Some("local"))
            && entry
                .session_id
                .strip_suffix(chat)
                .is_some_and(|key| key.ends_with(':'))
    {
        return chat;
    }
    entry.session_id
}

/// JavaScript visits array-index keys before the other keys, even on a lexically sorted JSON object.
pub(super) fn keys_in_js_order(sessions: &Map<String, Value>) -> Vec<(&String, &Value)> {
    let array_index = |key: &str| {
        key.parse::<u32>()
            .ok()
            .filter(|n| *n < u32::MAX && n.to_string() == key)
    };
    let mut keys: Vec<_> = sessions.iter().collect();
    keys.sort_by_key(|(id, _)| array_index(id).unwrap_or(u32::MAX));
    keys
}

fn newest_session<'a>(files: &[&'a AgentLiveSnapshot]) -> Option<&'a str> {
    let mut best = None;
    for f in files {
        for (id, s) in snapshot_sessions(f).into_iter().flat_map(keys_in_js_order) {
            if !s.is_object()
                || s["platform"] == "subagent"
                || nonempty(&s["parent_session_id"])
                || nonempty(&s["continued_to"])
            {
                continue;
            }
            let at = timestamp(&s["updated_at"])
                .or_else(|| timestamp(&s["first_seen"]))
                .unwrap_or(0.0);
            if best.is_none_or(|(_, t)| at > t) {
                best = Some((id.as_str(), at));
            }
        }
    }
    best.map(|(id, _)| id)
}

fn nonempty(v: &Value) -> bool {
    v.as_str().is_some_and(|s| !s.is_empty())
}

struct Selection<'a> {
    session_id: Option<&'a str>,
    matched_by: &'static str,
    entry_pid: Option<f64>,
    snapshot: Option<&'a AgentLiveSnapshot>,
    snapshot_pid_alive: Option<bool>,
    pinned: Option<&'a str>,
    candidates: Vec<AgentLiveCandidate>,
}

/// How far back the Live picker lists chats.
pub(super) const PICKER_WINDOW_MS: f64 = 3_600_000.0;
/// Most chats the Live picker lists.
pub(super) const MAX_CANDIDATES: usize = 12;

/// Merge `c` into `list` by id: the newest activity wins, the first source's fields win (the plugin's
/// snapshot is read first, so its live model beats `state.db`'s session-start model).
fn upsert(list: &mut Vec<AgentLiveCandidate>, c: AgentLiveCandidate) {
    match list.iter_mut().find(|o| o.id == c.id) {
        Some(o) => {
            o.last_active_at = o.last_active_at.max(c.last_active_at);
            o.title = o.title.take().or(c.title);
            o.model = o.model.take().or(c.model);
            o.platform = o.platform.take().or(c.platform);
            o.status = o.status.take().or(c.status);
        }
        None => list.push(c),
    }
}

/// Chats the Live picker offers, newest first: top-level sessions a live plugin snapshot reports or
/// `state.db` saw within the window, minus ended ones and opened-but-unused windows.
fn candidates(raw: &AgentLiveRaw, files: &[&AgentLiveSnapshot]) -> Vec<AgentLiveCandidate> {
    let mut by_id: Vec<AgentLiveCandidate> = Vec::new();
    let mut ended: HashSet<&str> = HashSet::new();
    for f in files {
        for (id, s) in snapshot_sessions(f).into_iter().flat_map(keys_in_js_order) {
            if !s.is_object()
                || s["platform"] == "subagent"
                || nonempty(&s["parent_session_id"])
                || nonempty(&s["continued_to"])
            {
                continue;
            }
            let text = |v: &Value| v.as_str().filter(|t| !t.is_empty()).map(str::to_owned);
            upsert(
                &mut by_id,
                AgentLiveCandidate {
                    id: id.clone(),
                    title: None,
                    model: text(&s["model"]),
                    platform: text(&s["platform"]),
                    status: text(&s["status"]),
                    last_active_at: timestamp(&s["updated_at"])
                        .or_else(|| timestamp(&s["first_seen"]))
                        .unwrap_or(0.0),
                },
            );
        }
    }
    let plugin_ids: HashSet<String> = by_id.iter().map(|c| c.id.clone()).collect();
    for row in raw.recent_sessions.iter().flatten() {
        if row.ended_at.is_some() {
            ended.insert(&row.id);
            continue;
        }
        // A window opened and never used has no call; the plugin only reports sessions that ran a turn.
        if row.calls <= 0.0 && !plugin_ids.contains(&row.id) {
            continue;
        }
        let at = [row.last_activity_at, row.started_at, row.last_seen]
            .into_iter()
            .flatten()
            .fold(0.0, f64::max);
        upsert(
            &mut by_id,
            AgentLiveCandidate {
                id: row.id.clone(),
                title: row.title.clone().filter(|t| !t.is_empty()),
                model: row.model.clone().filter(|m| !m.is_empty()),
                platform: None,
                status: None,
                last_active_at: at,
            },
        );
    }
    let since = raw.now - PICKER_WINDOW_MS;
    by_id.retain(|c| !ended.contains(c.id.as_str()) && c.last_active_at >= since);
    by_id.sort_by(|a, b| b.last_active_at.total_cmp(&a.last_active_at));
    by_id.truncate(MAX_CANDIDATES);
    by_id
}

/// The pinned session after following plugin-reported compression continuations (bounded).
fn follow_pin<'a>(pin: &'a str, files: &[&'a AgentLiveSnapshot]) -> &'a str {
    let mut id = pin;
    for _ in 0..super::db::MAX_CHAIN_HOPS {
        let next = files.iter().find_map(|f| {
            snapshot_sessions(f)?
                .get(id)?
                .get("continued_to")?
                .as_str()
                .filter(|n| !n.is_empty() && *n != id)
        });
        match next {
            Some(n) => id = n,
            None => break,
        }
    }
    id
}

fn select<'a>(raw: &'a AgentLiveRaw, pinned: Option<&'a str>) -> Selection<'a> {
    let entries = parse_entries(&raw.active_sessions);
    let procs = raw.procs.as_deref().map(Processes::new);
    let alive = procs.as_ref().map(|p| &p.alive);
    let live = |f: &&AgentLiveSnapshot| alive.is_none_or(|p| p.contains(&f.pid));
    let mut files: Vec<_> = raw.snapshots.iter().filter(live).collect();
    let mut live_files = files.clone();
    if alive.is_none() {
        live_files.retain(|f| f.alive);
    }
    live_files.sort_by(|a, b| b.mtime_ms.total_cmp(&a.mtime_ms));
    live_files.truncate(32);
    let candidates = candidates(raw, &live_files);
    // A pin stays while it is listed. Only an authoritative list (state.db read this poll) can drop
    // it, so a busy database or the history page never unpins.
    let pinned = pinned
        .filter(|p| !p.is_empty())
        .map(|p| follow_pin(p, &live_files))
        .filter(|p| raw.recent_sessions.is_none() || candidates.iter().any(|c| c.id == *p));
    let (entry, mut matched_by) = if pinned.is_some() {
        (None, "pinned")
    } else {
        choose_entry(&entries, procs.as_ref(), raw.terminal_pid, raw.island_pid)
    };
    // Canonicalization checks the first 32 reported files. mtime is used by both fallbacks.
    let mut session_id =
        pinned.or_else(|| entry.map(|e| canonical_id(e, &files[..files.len().min(32)])));
    files.sort_by(|a, b| b.mtime_ms.total_cmp(&a.mtime_ms));
    if session_id.is_none() {
        session_id = newest_session(&live_files);
        if session_id.is_some() {
            matched_by = "snapshot-newest";
        }
    }
    files.truncate(32);
    let direct = entry.and_then(|e| raw.snapshots.iter().find(|f| f64::from(f.pid) == e.pid));
    let snapshot = direct.filter(|f| f.data.is_object()).or_else(|| {
        let id = session_id.filter(|id| !id.is_empty())?;
        files.into_iter().filter(|f| knows(f, id)).min_by(|a, b| {
            let written_at =
                |f: &AgentLiveSnapshot| timestamp(&f.data["written_at"]).unwrap_or(0.0);
            written_at(b)
                .partial_cmp(&written_at(a))
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    });
    let snapshot_pid_alive = snapshot.and_then(|f| {
        let pid = f.data["pid"].as_f64().unwrap_or_else(|| f64::from(f.pid));
        alive.filter(|_| pid != 0.0).map(|p| set_has_pid(p, pid))
    });
    Selection {
        session_id,
        matched_by,
        entry_pid: entry.map(|e| e.pid),
        snapshot,
        snapshot_pid_alive,
        pinned,
        candidates,
    }
}

pub(super) fn shape(
    raw: AgentLiveRaw,
    asked: Option<&str>,
    pinned: Option<&str>,
    log: &super::model::LogState,
) -> AgentLiveView {
    let sel = select(&raw, pinned);
    let same = sel.session_id.is_some() && sel.session_id == asked;
    let mut snapshot_error = None;
    if sel.snapshot.is_none() {
        snapshot_error = Some(
            match raw.snapshot_error.as_deref() {
                Some("not found" | "plugin not installed") => "not installed",
                Some(error) => error,
                None if raw.snapshots.is_empty() => "not installed",
                None => "n/a",
            }
            .into(),
        );
    }
    let log_sessions = log.rows(sel.session_id);
    let session_id = sel.session_id.map(str::to_owned);
    let pinned = sel.pinned.map(str::to_owned);
    let candidates = sel.candidates;
    let (matched_by, hermes_pid, snapshot_pid_alive) =
        (sel.matched_by, sel.entry_pid, sel.snapshot_pid_alive);
    let snapshot_pid = sel.snapshot.map(|f| f.pid);
    let snapshot = sel
        .snapshot
        .map(|f| super::normalize::snapshot(&f.data))
        .unwrap_or_default();
    let process_pids = raw.procs.map(|procs| {
        let watched: HashSet<u32> = raw
            .processes
            .as_array()
            .into_iter()
            .flatten()
            .take(200)
            .filter_map(|e| {
                let pid = e["pid"].as_f64()?;
                let key = pid as u32;
                (f64::from(key) == pid).then_some(key)
            })
            .collect();
        procs
            .into_iter()
            .map(|p| p.pid)
            .filter(|p| watched.contains(p))
            .collect()
    });
    AgentLiveView {
        now: raw.now,
        session_id,
        matched_by,
        hermes_pid,
        active_sessions_error: raw.active_sessions_error,
        snapshot,
        snapshot_pid,
        snapshot_error,
        snapshot_pid_alive,
        plan: super::normalize::plans(&raw.plan),
        plan_error: raw.plan_error,
        log_cursor: raw.log.cursor,
        log_error: raw.log.error,
        log_sessions,
        db: raw.db.filter(|_| same),
        db_error: raw.db_error,
        db_busy: raw.db_busy,
        history: raw.history,
        history_error: raw.history_error,
        processes: raw.processes,
        process_pids,
        pinned,
        candidates,
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
pub(super) fn probe_entries(raw: &Value) -> Value {
    json!(parse_entries(raw))
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
pub(super) fn probe_resolve(input: &Value) -> Value {
    let entries = parse_entries(&input["entries"]);
    let procs: Option<Vec<AgentLiveProc>> = serde_json::from_value(input["procs"].clone()).unwrap();
    let procs = procs.as_deref().map(Processes::new);
    let terminal = serde_json::from_value(input["terminalPid"].clone()).unwrap();
    let island = serde_json::from_value(input["islandPid"].clone()).unwrap();
    let (entry, matched_by) = choose_entry(&entries, procs.as_ref(), terminal, island);
    json!({ "entry": entry, "matchedBy": matched_by })
}
