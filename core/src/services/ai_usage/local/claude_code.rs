//! Claude Code billing facts only. Never retain prompts, completions or tool arguments.
//! The same response can occur in streamed blocks, sidechains and resumed transcripts.
//! Keep compact per-file facts so deleting a file can reveal a surviving copy on refresh.
use super::{
    check_deadline,
    jsonl::{parse_ts, project_from_cwd, real_dir, Cursor, FileStamp, MAX_CACHED_FILES},
    NativePart, NativeSession, Result,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    fs,
    path::{Path, PathBuf},
    time::Instant,
};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Entry {
    #[serde(rename = "type")]
    kind: String,
    timestamp: String,
    session_id: String,
    cwd: Option<String>,
    entrypoint: Option<String>,
    request_id: Option<String>,
    message: Option<Message>,
}

#[derive(Deserialize)]
struct Message {
    id: Option<String>,
    model: Option<String>,
    usage: Option<Usage>,
    stop_reason: Option<String>,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
struct Usage {
    input_tokens: u64,
    output_tokens: u64,
    cache_read_input_tokens: u64,
    cache_creation_input_tokens: Option<u64>,
    cache_creation: Option<Creation>,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
struct Creation {
    ephemeral_5m_input_tokens: u64,
    ephemeral_1h_input_tokens: u64,
}

type Key = (String, String);

#[derive(Clone)]
struct Response {
    hash: String,
    session: String,
    model: String,
    first_at: f64,
    at: f64,
    complete: bool,
    usage: Usage,
}

fn response_hash(id: &str, request: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(b"monolith-claude-resp-v1\0");
    hasher.update((id.len() as u64).to_le_bytes());
    hasher.update(id.as_bytes());
    hasher.update((request.len() as u64).to_le_bytes());
    hasher.update(request.as_bytes());
    let digest = hasher.finalize();
    URL_SAFE_NO_PAD.encode(&digest[..16])
}

#[derive(Clone)]
struct Start {
    // Keep the earliest recognized entrypoint even if the first line omits it.
    environment: Option<(f64, &'static str)>,
    at: f64,
    project: Option<String>,
}

#[derive(Default)]
struct Facts {
    starts: HashMap<String, Start>,
    responses: HashMap<Key, Response>,
}

impl Facts {
    fn start(&mut self, session: String, start: Start) {
        self.starts
            .entry(session)
            .and_modify(|first| {
                if first.project.is_none() || (start.at < first.at && start.project.is_some()) {
                    first.project.clone_from(&start.project);
                }
                if let Some((at, env)) = start.environment {
                    if first.environment.is_none_or(|(old, _)| at < old) {
                        first.environment = Some((at, env));
                    }
                }
                first.at = first.at.min(start.at);
            })
            .or_insert(start);
    }

    fn response(&mut self, key: Key, response: Response) {
        // A final stop record supersedes intermediate usage, even across files.
        self.responses
            .entry(key)
            .and_modify(|old| {
                // Attribute copies to the earliest observed session, regardless
                // of the order in which the transcript files were discovered.
                if response.first_at < old.first_at {
                    old.first_at = response.first_at;
                    old.session.clone_from(&response.session);
                }
                if (response.complete, response.at) > (old.complete, old.at) {
                    old.usage = response.usage.clone();
                    old.complete = response.complete;
                    old.at = response.at;
                }
            })
            .or_insert(response);
    }

    fn parse(&mut self, line: &[u8]) -> Option<()> {
        let entry: Entry = serde_json::from_slice(line).ok()?;
        if entry.session_id.is_empty() || entry.session_id.len() > 256 {
            return None;
        }
        let at = parse_ts(&entry.timestamp)?;
        if at <= 0.0 {
            return None;
        }
        let start = Start {
            environment: match entry.entrypoint.as_deref() {
                Some("claude-desktop") => Some((at, "desktop")),
                Some("claude-vscode") => Some((at, "vscode")),
                Some("cli") => Some((at, "cli")),
                _ => None,
            },
            at,
            project: entry.cwd.as_deref().and_then(project_from_cwd),
        };
        if entry.kind == "user" {
            self.start(entry.session_id, start);
            return Some(());
        }
        if entry.kind != "assistant" {
            return None;
        }
        let message = entry.message?;
        let model = message
            .model
            .filter(|m| !m.is_empty() && m != "<synthetic>" && m.len() <= 256)?;
        let id = message.id.filter(|id| !id.is_empty() && id.len() <= 256)?;
        let request = entry.request_id.unwrap_or_default();
        if request.len() > 256 {
            return None;
        }
        let mut usage = message.usage?;
        let split = usage.cache_creation.as_ref();
        let short = split.map_or(0, |s| s.ephemeral_5m_input_tokens);
        let long = split.map_or(0, |s| s.ephemeral_1h_input_tokens);
        let writes = short.checked_add(long)?;
        let total = *usage.cache_creation_input_tokens.get_or_insert(writes);
        if writes > total
            || (total == 0
                && usage.input_tokens == 0
                && usage.output_tokens == 0
                && usage.cache_read_input_tokens == 0)
        {
            return None;
        }
        self.start(entry.session_id.clone(), start);
        let hash = response_hash(&id, &request);
        self.response(
            (id, request),
            Response {
                hash,
                session: entry.session_id,
                model,
                first_at: at,
                at,
                complete: message.stop_reason.is_some(),
                usage,
            },
        );
        Some(())
    }

    fn merge(&mut self, other: &Self, deadline: Instant) -> Result<()> {
        for (id, start) in &other.starts {
            self.start(id.clone(), start.clone());
        }
        for (key, response) in &other.responses {
            check_deadline(deadline)?;
            self.response(key.clone(), response.clone());
        }
        Ok(())
    }

    fn sessions(
        self,
        now: f64,
        retained_owners: &HashMap<String, String>,
    ) -> (Vec<NativeSession>, BTreeMap<String, Vec<String>>) {
        let mut sessions = BTreeMap::new();
        let mut live_owners: BTreeMap<String, Vec<String>> = BTreeMap::new();
        for r in self.responses.into_values() {
            if r.at > now {
                continue;
            }
            if retained_owners
                .get(&r.hash)
                .is_some_and(|owner| owner != &r.session)
            {
                continue;
            }
            if !self.starts.contains_key(&r.session) {
                continue;
            }
            live_owners
                .entry(r.session.clone())
                .or_default()
                .push(r.hash);
            let (last, models) = sessions
                .entry(r.session)
                .or_insert_with(|| (r.at, BTreeMap::new()));
            *last = last.max(r.at);
            let part = models.entry(r.model.clone()).or_insert_with(|| NativePart {
                model: r.model,
                ..NativePart::default()
            });
            let u = r.usage;
            part.calls += 1.0;
            part.input += u.input_tokens as f64;
            part.output += u.output_tokens as f64;
            part.cache_read += u.cache_read_input_tokens as f64;
            part.cache_write += u.cache_creation_input_tokens.unwrap_or_default() as f64;
            part.cache_write_1h +=
                u.cache_creation.map_or(0, |s| s.ephemeral_1h_input_tokens) as f64;
        }
        for hashes in live_owners.values_mut() {
            hashes.sort();
            hashes.dedup();
        }
        let built = sessions
            .into_iter()
            .filter_map(|(id, (last, models))| {
                let start = self.starts.get(&id)?;
                Some(NativeSession {
                    id,
                    start: start.at,
                    last: Some(last),
                    env: start.environment.map_or("cli", |(_, env)| env),
                    provider: "claude",
                    source: "claude-code",
                    preview: None,
                    title: String::new(),
                    project: start
                        .project
                        .clone()
                        .unwrap_or_else(|| "Unknown project".into()),
                    parts: models.into_values().collect(),
                })
            })
            .collect();
        (built, live_owners)
    }
}

struct Cached {
    stamp: FileStamp,
    cursor: Cursor,
    facts: Facts,
}

#[derive(Default)]
pub(super) struct ClaudeCache {
    files: HashMap<PathBuf, Cached>,
    #[cfg(test)]
    pub(super) lines_read: usize,
}

pub(super) fn read_sessions(
    home: &Path,
    now: f64,
    cache: &mut ClaudeCache,
    deadline: Instant,
    saved_claude_ids: &HashSet<&str>,
    saved_owners: Option<&BTreeMap<String, Vec<String>>>,
) -> Result<(Vec<NativeSession>, BTreeMap<String, Vec<String>>)> {
    let root = home.join(".claude");
    if !real_dir(&root) || !real_dir(&root.join("projects")) {
        cache.files.clear();
        return Ok((Vec::new(), BTreeMap::new()));
    }
    let mut dirs = vec![root.join("projects")];
    let mut paths = BTreeMap::new();
    while let Some(dir) = dirs.pop() {
        let Ok(entries) = fs::read_dir(dir) else {
            continue;
        };
        for entry in entries.flatten() {
            check_deadline(deadline)?;
            let path = entry.path();
            let Ok(kind) = entry.file_type() else {
                continue;
            };
            if kind.is_dir() {
                dirs.push(path);
            } else if kind.is_file() && path.extension().is_some_and(|ext| ext == "jsonl") {
                if let Ok(meta) = entry.metadata() {
                    paths.insert(path, FileStamp::from_meta(&meta));
                }
            }
        }
    }
    cache.files.retain(|path, _| paths.contains_key(path));
    let mut all = Facts::default();
    for (path, stamp) in paths {
        check_deadline(deadline)?;
        if let Some(hit) = cache.files.get(&path).filter(|c| c.stamp == stamp) {
            all.merge(&hit.facts, deadline)?;
            continue;
        }
        let previous = cache
            .files
            .remove(&path)
            .filter(|c| stamp.grew_from(c.stamp));
        let mut file = previous.unwrap_or_else(|| Cached {
            stamp,
            cursor: Cursor::default(),
            facts: Facts::default(),
        });
        let Some((reader, cursor, resume)) = stamp.read_from(&path, file.cursor) else {
            continue;
        };
        if !resume {
            file.facts = Facts::default();
        }
        file.cursor = cursor.scan(reader, deadline, |line| {
            #[cfg(test)]
            {
                cache.lines_read += 1;
            }
            file.facts.parse(line);
        })?;
        file.stamp = stamp;
        all.merge(&file.facts, deadline)?;
        if cache.files.len() < MAX_CACHED_FILES {
            cache.files.insert(path, file);
        }
    }
    let mut retained_owners = HashMap::new();
    if let Some(owners) = saved_owners {
        let live_ids: HashSet<&str> = all
            .responses
            .values()
            .filter(|r| r.at <= now && all.starts.contains_key(&r.session))
            .map(|r| r.session.as_str())
            .collect();
        for (owner, hashes) in owners {
            if saved_claude_ids.contains(owner.as_str()) && !live_ids.contains(owner.as_str()) {
                for hash in hashes {
                    retained_owners
                        .entry(hash.clone())
                        .or_insert_with(|| owner.clone());
                }
            }
        }
    }
    Ok(all.sessions(now, &retained_owners))
}
