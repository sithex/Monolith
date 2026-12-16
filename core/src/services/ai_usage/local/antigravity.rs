//! Incremental read-only Antigravity session reader
//! (`<home>/.gemini/{antigravity,antigravity-cli,antigravity-ide}/conversations/<uuid>.db`).
//!
//! Each conversation SQLite database stores:
//! - `trajectory_metadata_blob`: protobuf start timestamp (field 2) and workspace URIs (fields 1, 7)
//! - `trajectory_meta`: source enum (`17` = CLI)
//! - `gen_metadata`: per-generation protobuf containing model id (field 1.19), key-value metadata
//!   such as `trajectory_source` and `model_enum` (field 1.20), and token usage (field 1.4:
//!   uncached input = f2, output = f3 = thoughts f9 + text f10, cached input = f5, response id = f7)
//! - `steps`: planner response (`step_type = 15`) and context-compaction (`step_type = 23`) rows
//!   whose `metadata` field 9 carries the same usage protobuf (capturing compaction calls absent
//!   from `gen_metadata`, deduplicated by `response_id`).
//!
//! Only databases modified within the 90-day window (+2 day slack) are opened, and unchanged
//! `(db + wal)` stamps are served straight from the in-memory cache with zero SQLite opens.

use super::{check_deadline, local_date, truncate, NativePart, NativeSession, Result};
use crate::services::read_only_sqlite;
use jiff::{civil::Date, tz::TimeZone};
use serde_json::Value;
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    fs,
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
    time::{Duration, Instant},
};

const MAX_CACHED_DBS: usize = 5000;
const SQLITE_BUSY_TIMEOUT: Duration = Duration::from_secs(1);
const PROFILE_DIRS: [(&str, bool); 3] = [
    (".gemini/antigravity-cli", true),
    (".gemini/antigravity-ide", false),
    (".gemini/antigravity", false),
];

#[derive(Clone, PartialEq, Eq)]
struct FileStamp {
    ino: u64,
    len: u64,
    mtime_sec: i64,
    mtime_nsec: i64,
}

impl FileStamp {
    fn from_path(path: &Path) -> Option<Self> {
        let m = fs::symlink_metadata(path).ok()?;
        if !m.file_type().is_file() {
            return None;
        }
        Some(Self {
            ino: m.ino(),
            len: m.len(),
            mtime_sec: m.mtime(),
            mtime_nsec: m.mtime_nsec(),
        })
    }

    fn mtime_f64(&self) -> f64 {
        self.mtime_sec as f64 + (self.mtime_nsec as f64) / 1e9
    }
}

#[derive(Clone, PartialEq, Eq)]
struct DbStamp {
    main: FileStamp,
    wal: Option<FileStamp>,
}

impl DbStamp {
    fn from_path(path: &Path) -> Option<Self> {
        let main = FileStamp::from_path(path)?;
        let mut wal_os = path.as_os_str().to_os_string();
        wal_os.push("-wal");
        let wal = FileStamp::from_path(Path::new(&wal_os));
        Some(Self { main, wal })
    }

    fn max_mtime_f64(&self) -> f64 {
        let m = self.main.mtime_f64();
        self.wal.as_ref().map_or(m, |w| m.max(w.mtime_f64()))
    }
}

#[derive(Clone, Default)]
struct SummaryInfo {
    title: String,
    project: Option<String>,
    source: String,
    last_modified: Option<f64>,
}

#[derive(Clone)]
struct CachedSummaryDb {
    stamp: DbStamp,
    entries: HashMap<String, SummaryInfo>,
}

#[derive(Clone)]
struct ModelAccum {
    calls: u64,
    input: u64,
    cache_read: u64,
    output: u64,
    reasoning: u64,
}

#[derive(Clone)]
struct ParsedConv {
    start: Option<f64>,
    last: Option<f64>,
    env: &'static str,
    project: Option<String>,
    models: BTreeMap<String, ModelAccum>,
}

#[derive(Clone)]
struct CachedConv {
    stamp: DbStamp,
    parsed: ParsedConv,
}

#[derive(Default)]
pub(super) struct AntigravityCache {
    summaries: HashMap<PathBuf, CachedSummaryDb>,
    convs: HashMap<PathBuf, CachedConv>,
    #[cfg(test)]
    pub(super) db_opens: usize,
    #[cfg(test)]
    pub(super) cache_hits: usize,
}

impl AntigravityCache {
    #[cfg(test)]
    pub(super) fn reset_stats(&mut self) {
        self.db_opens = 0;
        self.cache_hits = 0;
    }
}

// ---- Minimal bounded protobuf wire reader ----

enum PbVal<'a> {
    Varint(u64),
    Bytes(&'a [u8]),
}

struct PbIter<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> PbIter<'a> {
    fn new(buf: &'a [u8]) -> Self {
        Self { buf, pos: 0 }
    }

    fn read_varint(&mut self) -> Option<u64> {
        let mut val = 0u64;
        let mut shift = 0u32;
        while self.pos < self.buf.len() {
            let b = self.buf[self.pos];
            self.pos += 1;
            if shift >= 64 {
                return None;
            }
            val |= u64::from(b & 0x7f) << shift;
            if b & 0x80 == 0 {
                return Some(val);
            }
            shift += 7;
        }
        None
    }
}

impl<'a> Iterator for PbIter<'a> {
    type Item = (u32, PbVal<'a>);

    fn next(&mut self) -> Option<Self::Item> {
        if self.pos >= self.buf.len() {
            return None;
        }
        let tag = self.read_varint()?;
        let field = u32::try_from(tag >> 3).ok()?;
        let wire_type = tag & 7;
        match wire_type {
            0 => Some((field, PbVal::Varint(self.read_varint()?))),
            1 => {
                if self.pos + 8 > self.buf.len() {
                    self.pos = self.buf.len();
                    return None;
                }
                self.pos += 8;
                Some((field, PbVal::Bytes(&[])))
            }
            2 => {
                let len = usize::try_from(self.read_varint()?).ok()?;
                let end = self.pos.checked_add(len)?;
                if end > self.buf.len() {
                    self.pos = self.buf.len();
                    return None;
                }
                let slice = &self.buf[self.pos..end];
                self.pos = end;
                Some((field, PbVal::Bytes(slice)))
            }
            5 => {
                if self.pos + 4 > self.buf.len() {
                    self.pos = self.buf.len();
                    return None;
                }
                self.pos += 4;
                Some((field, PbVal::Bytes(&[])))
            }
            _ => {
                self.pos = self.buf.len();
                None
            }
        }
    }
}

fn parse_pb_timestamp(bytes: &[u8]) -> Option<f64> {
    let mut secs: Option<u64> = None;
    let mut nanos: u64 = 0;
    for (field, val) in PbIter::new(bytes) {
        if let PbVal::Varint(v) = val {
            match field {
                1 => secs = Some(v),
                2 => nanos = v,
                _ => {}
            }
        }
    }
    let s = secs?;
    // Reject sentinel year-0001 / overflow timestamps.
    if !(946_684_800..=4_102_444_800).contains(&s) {
        return None;
    }
    Some(s as f64 + (nanos as f64) / 1e9)
}

fn project_from_uri(uri: &str) -> Option<String> {
    let path = uri.strip_prefix("file://").unwrap_or(uri);
    let name = path
        .rsplit('/')
        .find(|part| !part.is_empty() && *part != ".");
    name.map(|n| truncate(n, 120))
}

fn is_skill_uri(uri: &str) -> bool {
    uri.contains("/.hermes/skills/") || uri.contains("/.agents/skills/")
}

fn fallback_model_name(model_enum: u64) -> Option<&'static str> {
    match model_enum {
        1525 => Some("gemini-4-hydrogen"),
        1318 => Some("gemini-3.8-flash-n"),
        1026 => Some("claude-opus-4-6-thinking"),
        1035 => Some("claude-sonnet-4-6-thinking"),
        _ => None,
    }
}

#[derive(Default)]
struct UsageFields {
    model_enum: Option<u64>,
    input: u64,
    output: u64,
    cache_read: u64,
    reasoning: u64,
    response_id: Option<String>,
}

fn parse_usage_msg(bytes: &[u8]) -> UsageFields {
    let mut u = UsageFields::default();
    for (field, val) in PbIter::new(bytes) {
        match (field, val) {
            (1, PbVal::Varint(v)) => u.model_enum = Some(v),
            (2, PbVal::Varint(v)) => u.input = v,
            (3, PbVal::Varint(v)) => u.output = v,
            (5, PbVal::Varint(v)) => u.cache_read = v,
            (7, PbVal::Bytes(b)) => {
                if let Ok(s) = std::str::from_utf8(b) {
                    if !s.is_empty() {
                        u.response_id = Some(s.to_owned());
                    }
                }
            }
            (9, PbVal::Varint(v)) => u.reasoning = v,
            _ => {}
        }
    }
    u
}

fn parse_kv(bytes: &[u8]) -> Option<(&str, &str)> {
    let mut k = None;
    let mut v = None;
    for (field, val) in PbIter::new(bytes) {
        if let PbVal::Bytes(b) = val {
            if let Ok(s) = std::str::from_utf8(b) {
                match field {
                    1 => k = Some(s),
                    2 => v = Some(s),
                    _ => {}
                }
            }
        }
    }
    Some((k?, v?))
}

fn parse_summary_timestamp(bytes: &[u8]) -> Option<f64> {
    for (field, val) in PbIter::new(bytes) {
        if field == 3 {
            if let PbVal::Bytes(b) = val {
                return parse_pb_timestamp(b);
            }
        }
    }
    None
}

fn clean_title(text: &str) -> String {
    let single: String = text
        .chars()
        .map(|c| {
            if c == '\n' || c == '\r' || c == '\t' {
                ' '
            } else {
                c
            }
        })
        .collect();
    truncate(single.trim(), 80)
}

fn parse_workspace_uris_json(raw: &str) -> Option<String> {
    let Value::Array(arr) = serde_json::from_str::<Value>(raw).ok()? else {
        return None;
    };
    let uris: Vec<&str> = arr.iter().filter_map(Value::as_str).collect();
    uris.iter()
        .copied()
        .find(|u| !is_skill_uri(u))
        .or_else(|| uris.first().copied())
        .and_then(project_from_uri)
}

fn open_db_ro(path: &Path) -> Option<rusqlite::Connection> {
    let mut wal_os = path.as_os_str().to_os_string();
    wal_os.push("-wal");
    let wal_nonempty = fs::symlink_metadata(Path::new(&wal_os)).is_ok_and(|m| m.len() > 0);
    let mut shm_os = path.as_os_str().to_os_string();
    shm_os.push("-shm");
    let shm_exists = fs::symlink_metadata(Path::new(&shm_os)).is_ok();

    if wal_nonempty || shm_exists {
        if let Ok(conn) = read_only_sqlite::open(path, SQLITE_BUSY_TIMEOUT) {
            return Some(conn);
        }
        if wal_nonempty {
            return None;
        }
    }
    // Cleanly closed WAL-mode DBs delete `-wal` and `-shm`, which causes `readonly_shm=1` to
    // reject opening. When no non-empty `-wal` exists, all data is in the main DB file so
    // `immutable=1` is exact and never creates or modifies `-wal`/`-shm`.
    read_only_sqlite::open_regular(path).ok()?;
    let base_uri = read_only_sqlite::ro_uri(path).ok()?;
    let imm_uri = base_uri.replace("?mode=ro&readonly_shm=1", "?mode=ro&immutable=1");
    let db = rusqlite::Connection::open_with_flags(
        imm_uri,
        rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY
            | rusqlite::OpenFlags::SQLITE_OPEN_URI
            | rusqlite::OpenFlags::SQLITE_OPEN_NO_MUTEX
            | rusqlite::OpenFlags::SQLITE_OPEN_NOFOLLOW,
    )
    .ok()?;
    let _ = db.busy_timeout(SQLITE_BUSY_TIMEOUT);
    // SAFETY: handle is live on this thread; bounds unexpected blob size like read_only_sqlite.
    unsafe {
        rusqlite::ffi::sqlite3_limit(
            db.handle(),
            rusqlite::ffi::SQLITE_LIMIT_LENGTH,
            read_only_sqlite::MAX_VALUE_BYTES,
        );
    }
    db.execute_batch("PRAGMA query_only=ON; PRAGMA trusted_schema=OFF;")
        .ok()?;
    Some(db)
}

fn load_summaries(dir: &Path, cache: &mut AntigravityCache) -> HashMap<String, SummaryInfo> {
    let db_path = dir.join("conversation_summaries.db");
    let Some(stamp) = DbStamp::from_path(&db_path) else {
        cache.summaries.remove(&db_path);
        return HashMap::new();
    };
    if let Some(cached) = cache.summaries.get(&db_path) {
        if cached.stamp == stamp {
            return cached.entries.clone();
        }
    }
    let Some(conn) = open_db_ro(&db_path) else {
        return HashMap::new();
    };
    let _ = conn.execute_batch("PRAGMA temp_store=MEMORY");
    let Ok(mut stmt) = conn.prepare(
        "SELECT conversation_id, title, preview, workspace_uris, source, raw_summary FROM conversation_summaries",
    ) else {
        return HashMap::new();
    };
    let mut entries = HashMap::new();
    if let Ok(mut rows) = stmt.query([]) {
        while let Ok(Some(row)) = rows.next() {
            let Ok(cid) = row.get::<_, String>(0) else {
                continue;
            };
            let title: String = row
                .get::<_, Option<String>>(1)
                .ok()
                .flatten()
                .unwrap_or_default();
            let preview: String = row
                .get::<_, Option<String>>(2)
                .ok()
                .flatten()
                .unwrap_or_default();
            let ws_json: String = row
                .get::<_, Option<String>>(3)
                .ok()
                .flatten()
                .unwrap_or_default();
            let source: String = row
                .get::<_, Option<String>>(4)
                .ok()
                .flatten()
                .unwrap_or_default();
            let raw: Option<Vec<u8>> = row.get(5).ok().flatten();
            let picked_title = if !title.trim().is_empty() {
                clean_title(&title)
            } else {
                clean_title(&preview)
            };
            entries.insert(
                cid,
                SummaryInfo {
                    title: picked_title,
                    project: parse_workspace_uris_json(&ws_json),
                    source,
                    last_modified: raw.as_deref().and_then(parse_summary_timestamp),
                },
            );
        }
    }
    cache.summaries.insert(
        db_path,
        CachedSummaryDb {
            stamp,
            entries: entries.clone(),
        },
    );
    entries
}

fn parse_trajectory_blob(bytes: &[u8]) -> (Option<f64>, Option<String>) {
    let mut started = None;
    let mut git_uri: Option<String> = None;
    let mut non_skill_uri: Option<String> = None;
    let mut any_uri: Option<String> = None;

    for (field, val) in PbIter::new(bytes) {
        match (field, val) {
            (2, PbVal::Bytes(b)) => {
                if started.is_none() {
                    started = parse_pb_timestamp(b);
                }
            }
            (1, PbVal::Bytes(b)) => {
                let mut uri = None;
                let mut has_git = false;
                for (sf, sv) in PbIter::new(b) {
                    match (sf, sv) {
                        (1, PbVal::Bytes(ub)) => {
                            if let Ok(s) = std::str::from_utf8(ub) {
                                if !s.is_empty() {
                                    uri = Some(s);
                                }
                            }
                        }
                        (3, PbVal::Bytes(gb)) if !gb.is_empty() => {
                            has_git = true;
                        }
                        _ => {}
                    }
                }
                if let Some(u) = uri {
                    if any_uri.is_none() {
                        any_uri = Some(u.to_owned());
                    }
                    if !is_skill_uri(u) {
                        if non_skill_uri.is_none() {
                            non_skill_uri = Some(u.to_owned());
                        }
                        if has_git && git_uri.is_none() {
                            git_uri = Some(u.to_owned());
                        }
                    }
                }
            }
            (7, PbVal::Bytes(b)) => {
                if let Ok(u) = std::str::from_utf8(b) {
                    if !u.is_empty() {
                        if any_uri.is_none() {
                            any_uri = Some(u.to_owned());
                        }
                        if !is_skill_uri(u) && non_skill_uri.is_none() {
                            non_skill_uri = Some(u.to_owned());
                        }
                    }
                }
            }
            _ => {}
        }
    }
    let chosen = git_uri.or(non_skill_uri).or(any_uri);
    (started, chosen.as_deref().and_then(project_from_uri))
}

fn parse_conversation_db(db_path: &Path, is_cli_dir: bool) -> Option<ParsedConv> {
    let conn = open_db_ro(db_path)?;
    let _ = conn.execute_batch("PRAGMA temp_store=MEMORY");

    let (start, project) = conn
        .query_row(
            "SELECT data FROM trajectory_metadata_blob LIMIT 1",
            [],
            |r| r.get::<_, Vec<u8>>(0),
        )
        .ok()
        .map_or((None, None), |b| parse_trajectory_blob(&b));

    let meta_source: Option<i64> = conn
        .query_row("SELECT source FROM trajectory_meta LIMIT 1", [], |r| {
            r.get(0)
        })
        .ok();

    let mut models: BTreeMap<String, ModelAccum> = BTreeMap::new();
    let mut enum_to_model: HashMap<u64, String> = HashMap::new();
    let mut seen_responses: HashSet<String> = HashSet::new();
    let mut seen_cli_source = false;
    let mut seen_non_cli_source = false;

    if let Ok(mut stmt) = conn.prepare("SELECT data FROM gen_metadata ORDER BY idx") {
        if let Ok(mut rows) = stmt.query([]) {
            while let Ok(Some(row)) = rows.next() {
                let Ok(blob) = row.get::<_, Vec<u8>>(0) else {
                    continue;
                };
                for (top_f, top_v) in PbIter::new(&blob) {
                    if top_f != 1 {
                        continue;
                    }
                    let PbVal::Bytes(m1) = top_v else {
                        continue;
                    };
                    let mut model_str: Option<String> = None;
                    let mut model_enum_str: Option<String> = None;
                    let mut usage: Option<UsageFields> = None;
                    for (f, v) in PbIter::new(m1) {
                        match (f, v) {
                            (19, PbVal::Bytes(b)) => {
                                if let Ok(s) = std::str::from_utf8(b) {
                                    if !s.is_empty() {
                                        model_str = Some(s.to_owned());
                                    }
                                }
                            }
                            (20, PbVal::Bytes(b)) => {
                                if let Some((k, val)) = parse_kv(b) {
                                    if k == "trajectory_source" && !val.is_empty() {
                                        if val.to_uppercase().contains("CLI") {
                                            seen_cli_source = true;
                                        } else {
                                            seen_non_cli_source = true;
                                        }
                                    } else if k == "model_enum" && !val.is_empty() {
                                        model_enum_str = Some(val.to_owned());
                                    }
                                }
                            }
                            (4, PbVal::Bytes(b)) => {
                                usage = Some(parse_usage_msg(b));
                            }
                            _ => {}
                        }
                    }
                    let Some(u) = usage else {
                        continue;
                    };
                    if let (Some(e), Some(m)) = (u.model_enum, model_str.as_ref()) {
                        enum_to_model.entry(e).or_insert_with(|| m.clone());
                    }
                    if u.input == 0 && u.output == 0 && u.cache_read == 0 {
                        continue;
                    }
                    if let Some(rid) = u.response_id {
                        if !seen_responses.insert(rid) {
                            continue;
                        }
                    }
                    let model = model_str
                        .or_else(|| {
                            u.model_enum.and_then(|e| {
                                enum_to_model
                                    .get(&e)
                                    .cloned()
                                    .or_else(|| fallback_model_name(e).map(str::to_owned))
                            })
                        })
                        .or(model_enum_str)
                        .unwrap_or_else(|| "Unknown model".to_owned());
                    let entry = models.entry(model).or_insert(ModelAccum {
                        calls: 0,
                        input: 0,
                        cache_read: 0,
                        output: 0,
                        reasoning: 0,
                    });
                    entry.calls += 1;
                    entry.input += u.input;
                    entry.cache_read += u.cache_read;
                    entry.output += u.output;
                    entry.reasoning += u.reasoning;
                }
            }
        }
    }

    let mut max_step_ts: Option<f64> = None;
    let mut update_step_ts = |meta: &[u8]| {
        for (f, v) in PbIter::new(meta) {
            if matches!(f, 1 | 7 | 8 | 32) {
                if let PbVal::Bytes(b) = v {
                    if let Some(ts) = parse_pb_timestamp(b) {
                        max_step_ts = Some(max_step_ts.map_or(ts, |p| p.max(ts)));
                    }
                }
            }
        }
    };

    if let Ok(mut stmt) = conn.prepare("SELECT metadata FROM steps WHERE step_type IN (15, 23)") {
        if let Ok(mut rows) = stmt.query([]) {
            while let Ok(Some(row)) = rows.next() {
                let Ok(meta) = row.get::<_, Vec<u8>>(0) else {
                    continue;
                };
                update_step_ts(&meta);
                let mut usage: Option<UsageFields> = None;
                let mut step_model_enum: Option<u64> = None;
                for (f, v) in PbIter::new(&meta) {
                    match (f, v) {
                        (9, PbVal::Bytes(b)) => usage = Some(parse_usage_msg(b)),
                        (11, PbVal::Varint(e)) => step_model_enum = Some(e),
                        _ => {}
                    }
                }
                let Some(u) = usage else {
                    continue;
                };
                if u.input == 0 && u.output == 0 && u.cache_read == 0 {
                    continue;
                }
                if let Some(rid) = u.response_id {
                    if !seen_responses.insert(rid) {
                        continue;
                    }
                }
                let model = u
                    .model_enum
                    .or(step_model_enum)
                    .and_then(|e| {
                        enum_to_model
                            .get(&e)
                            .cloned()
                            .or_else(|| fallback_model_name(e).map(str::to_owned))
                            .or_else(|| Some(format!("model-{e}")))
                    })
                    .unwrap_or_else(|| "Unknown model".to_owned());
                let entry = models.entry(model).or_insert(ModelAccum {
                    calls: 0,
                    input: 0,
                    cache_read: 0,
                    output: 0,
                    reasoning: 0,
                });
                entry.calls += 1;
                entry.input += u.input;
                entry.cache_read += u.cache_read;
                entry.output += u.output;
                entry.reasoning += u.reasoning;
            }
        }
    }

    if let Ok(Some(m)) = conn.query_row(
        "SELECT metadata FROM steps ORDER BY idx DESC LIMIT 1",
        [],
        |r| r.get::<_, Option<Vec<u8>>>(0),
    ) {
        update_step_ts(&m);
    }

    let start = start.or_else(|| {
        conn.query_row(
            "SELECT metadata FROM steps ORDER BY idx ASC LIMIT 1",
            [],
            |r| r.get::<_, Option<Vec<u8>>>(0),
        )
        .ok()
        .flatten()
        .and_then(|m| {
            PbIter::new(&m).find_map(|(f, v)| match (f, v) {
                (1, PbVal::Bytes(b)) => parse_pb_timestamp(b),
                _ => None,
            })
        })
    });

    let env = if seen_cli_source || meta_source == Some(17) || (is_cli_dir && !seen_non_cli_source)
    {
        "cli"
    } else {
        "desktop"
    };

    Some(ParsedConv {
        start,
        last: max_step_ts,
        env,
        project,
        models,
    })
}

fn real_dir(dir: &Path) -> bool {
    fs::symlink_metadata(dir).is_ok_and(|m| m.file_type().is_dir())
}

pub(super) fn read_sessions(
    home: &Path,
    now: f64,
    first_day: Date,
    tz: &TimeZone,
    cache: &mut AntigravityCache,
    deadline: Instant,
) -> Result<Vec<NativeSession>> {
    let mtime_cutoff = super::midnight(first_day, tz)? - 2.0 * super::DAY;
    // Deduplicate across profile folders by conversation_id, preferring PROFILE_DIRS order
    // (antigravity-cli / antigravity-ide before antigravity).
    struct Candidate {
        path: PathBuf,
        stamp: DbStamp,
        is_cli_dir: bool,
        summary: Option<SummaryInfo>,
    }
    let mut by_id: HashMap<String, Candidate> = HashMap::new();
    let mut active_summary_dbs = HashSet::new();

    for (rel, is_cli_dir) in PROFILE_DIRS {
        check_deadline(deadline)?;
        let profile_dir = home.join(rel);
        if !real_dir(&profile_dir) {
            continue;
        }
        let conv_dir = profile_dir.join("conversations");
        if !real_dir(&conv_dir) {
            continue;
        }
        let Ok(rd) = fs::read_dir(&conv_dir) else {
            continue;
        };
        let summaries = load_summaries(&profile_dir, cache);
        if !summaries.is_empty() {
            active_summary_dbs.insert(profile_dir.join("conversation_summaries.db"));
        }
        for entry in rd.flatten() {
            let Ok(name) = entry.file_name().into_string() else {
                continue;
            };
            let Some(cid) = name.strip_suffix(".db") else {
                continue;
            };
            if cid.is_empty() || by_id.contains_key(cid) {
                continue;
            }
            let path = entry.path();
            let Some(stamp) = DbStamp::from_path(&path) else {
                continue;
            };
            by_id.insert(
                cid.to_owned(),
                Candidate {
                    path,
                    stamp,
                    is_cli_dir,
                    summary: summaries.get(cid).cloned(),
                },
            );
        }
    }

    cache
        .summaries
        .retain(|k, _| active_summary_dbs.contains(k));
    let seen_paths: HashSet<PathBuf> = by_id.values().map(|c| c.path.clone()).collect();
    cache.convs.retain(|k, _| seen_paths.contains(k));

    let mut sessions = Vec::with_capacity(by_id.len());
    for (_, cand) in by_id {
        check_deadline(deadline)?;
        let cached_hit = cache
            .convs
            .get(&cand.path)
            .filter(|c| c.stamp == cand.stamp)
            .map(|c| c.parsed.clone());

        let parsed = match cached_hit {
            Some(p) => {
                #[cfg(test)]
                {
                    cache.cache_hits += 1;
                }
                p
            }
            None => {
                if cand.stamp.max_mtime_f64() < mtime_cutoff {
                    continue;
                }
                #[cfg(test)]
                {
                    cache.db_opens += 1;
                }
                let Some(p) = parse_conversation_db(&cand.path, cand.is_cli_dir) else {
                    continue;
                };
                if cache.convs.len() < MAX_CACHED_DBS {
                    cache.convs.insert(
                        cand.path,
                        CachedConv {
                            stamp: cand.stamp,
                            parsed: p.clone(),
                        },
                    );
                }
                p
            }
        };

        let Some(start) = parsed.start else {
            continue;
        };
        if start > now {
            continue;
        }
        if local_date(start, tz)? < first_day {
            continue;
        }

        let summary = cand.summary.as_ref();
        let env = if let Some(s) = summary.filter(|s| !s.source.is_empty()) {
            if s.source.to_uppercase().contains("CLI") {
                "cli"
            } else {
                "desktop"
            }
        } else {
            parsed.env
        };
        let title = summary.map(|s| s.title.clone()).unwrap_or_default();
        let project = parsed
            .project
            .or_else(|| summary.and_then(|s| s.project.clone()))
            .unwrap_or_else(|| {
                if title.is_empty() {
                    "Unknown project".to_owned()
                } else {
                    title.clone()
                }
            });
        let last = match (parsed.last, summary.and_then(|s| s.last_modified)) {
            (Some(a), Some(b)) => Some(a.max(b)),
            (a, b) => a.or(b),
        };
        let parts = parsed
            .models
            .iter()
            .filter(|(_, m)| m.calls > 0)
            .map(|(model, m)| NativePart {
                model: model.clone(),
                calls: m.calls as f64,
                input: m.input as f64,
                cache_read: m.cache_read as f64,
                cache_write: 0.0,
                output: m.output as f64,
                reasoning: m.reasoning as f64,
            })
            .collect();
        sessions.push(NativeSession {
            start,
            last,
            env,
            provider: "antigravity",
            source: "antigravity",
            title,
            project,
            parts,
        });
    }
    Ok(sessions)
}
