//! Tells when a Hermes turn the user is having finished or failed.
//!
//! The `habby-metrics` plugin appends one JSON line per event to
//! `<hermes home>/cache/habby-metrics/events-<pid>.jsonl`. A directory watch wakes the reader,
//! so nothing runs while Hermes is idle. Lines written before the watch began only teach the
//! reader which sessions exist and which turns are open.
use crate::{error::IslandError, integrations::pulse::Pulse};
use notify::{EventKind, RecommendedWatcher, RecursiveMode, Watcher};
use serde::Deserialize;
use std::{
    collections::HashMap,
    fs::{self, File, OpenOptions},
    io::{self, BufRead, BufReader, Read},
    os::unix::fs::{MetadataExt, OpenOptionsExt},
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc, Arc,
    },
};
use tokio::sync::watch;

/// Sessions with these platforms run without the user: delegated, scheduled or scripted work.
const UNATTENDED: [&str; 10] = [
    "a2a",
    "api_server",
    "batch",
    "cron",
    "kanban",
    "msgraph_webhook",
    "oneshot",
    "subagent",
    "tool",
    "webhook",
];
const SNAPSHOT_MAX: u64 = 8 * 1024 * 1024;

#[derive(Deserialize)]
struct Line {
    event: String,
    session_id: Option<String>,
    platform: Option<String>,
    child_session_id: Option<String>,
    continued_from: Option<String>,
    completed: Option<bool>,
    failed: Option<bool>,
    #[serde(default)]
    interrupted: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Outcome {
    Done,
    Failed,
}

#[derive(Default)]
struct Session {
    /// `None` until the log names the session's platform.
    attended: Option<bool>,
    turn_open: bool,
}

#[derive(Default)]
struct Sessions(HashMap<String, Session>);

impl Sessions {
    /// Takes one log line. `platform` looks up a session the log never introduced, such as a
    /// resumed one.
    fn read(
        &mut self,
        line: Line,
        platform: impl FnOnce(&str) -> Option<String>,
    ) -> Option<Outcome> {
        let id = line.session_id?;
        match line.event.as_str() {
            "session_start" => {
                if let Some(platform) = line.platform {
                    self.entry(&id).attended.get_or_insert(attended(&platform));
                }
            }
            "subagent_start" => {
                self.entry(&line.child_session_id?).attended = Some(false);
            }
            "session_continued" => {
                let old = self.entry(&line.continued_from?);
                let (known, open) = (old.attended, std::mem::take(&mut old.turn_open));
                let new = self.entry(&id);
                new.attended = new.attended.or(known);
                new.turn_open |= open;
            }
            "turn_start" => self.entry(&id).turn_open = true,
            "turn_end" => {
                let session = self.entry(&id);
                if !std::mem::take(&mut session.turn_open) || line.interrupted {
                    return None;
                }
                let outcome = match (line.completed, line.failed) {
                    (_, Some(true)) | (Some(false), _) => Outcome::Failed,
                    (Some(true), _) => Outcome::Done,
                    (None, _) => return None,
                };
                if session.attended.is_none() {
                    session.attended = platform(&id).map(|name| attended(&name));
                }
                return (session.attended == Some(true)).then_some(outcome);
            }
            _ => {}
        }
        None
    }

    fn entry(&mut self, id: &str) -> &mut Session {
        self.0.entry(id.to_owned()).or_default()
    }
}

fn attended(platform: &str) -> bool {
    !UNATTENDED.contains(&platform)
}

/// An open log. The handle outlives a rename, so the last lines before a rotation are kept.
struct Log {
    inode: u64,
    snapshot: PathBuf,
    reader: BufReader<File>,
    partial: Vec<u8>,
}

impl Log {
    fn open(dir: &Path, name: &str) -> io::Result<Self> {
        let file = open_regular(&dir.join(name))?;
        let pid = name
            .trim_start_matches("events-")
            .split('.')
            .next()
            .unwrap_or_default();
        Ok(Self {
            inode: file.metadata()?.ino(),
            snapshot: dir.join(format!("snapshot-{pid}.json")),
            reader: BufReader::new(file),
            partial: Vec::new(),
        })
    }

    /// The next complete line; an unfinished one waits for its end.
    fn next_line(&mut self) -> Option<Vec<u8>> {
        self.reader.read_until(b'\n', &mut self.partial).ok()?;
        self.partial
            .ends_with(b"\n")
            .then(|| std::mem::take(&mut self.partial))
    }
}

fn open_regular(path: &Path) -> io::Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)?;
    if file.metadata()?.is_file() {
        Ok(file)
    } else {
        Err(io::ErrorKind::InvalidInput.into())
    }
}

fn snapshot_platform(snapshot: &Path, session: &str) -> Option<String> {
    let mut bytes = Vec::new();
    open_regular(snapshot)
        .ok()?
        .take(SNAPSHOT_MAX)
        .read_to_end(&mut bytes)
        .ok()?;
    let value: serde_json::Value = serde_json::from_slice(&bytes).ok()?;
    value["sessions"][session]["platform"]
        .as_str()
        .map(str::to_owned)
}

struct Reader {
    dir: PathBuf,
    watcher: RecommendedWatcher,
    /// Inode of the watched directory, to notice one that was replaced.
    watched: Option<u64>,
    logs: Vec<Log>,
    sessions: Sessions,
}

impl Reader {
    fn watch(&mut self) {
        let inode = fs::symlink_metadata(&self.dir)
            .ok()
            .filter(fs::Metadata::is_dir)
            .map(|m| m.ino());
        if inode == self.watched {
            return;
        }
        if self.watched.take().is_some() {
            // The old directory is gone, and its watch may have gone with it.
            let _ = self.watcher.unwatch(&self.dir);
        }
        if inode.is_none() {
            return;
        }
        match self.watcher.watch(&self.dir, RecursiveMode::NonRecursive) {
            Ok(()) => self.watched = inode,
            Err(error) => tracing::debug!(%error, "Hermes event log cannot be watched"),
        }
    }

    /// Reads every new line and returns what ended.
    fn read(&mut self) -> Vec<Outcome> {
        let mut names: Vec<String> = fs::read_dir(&self.dir)
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|entry| entry.file_name().into_string().ok())
            .filter(|name| is_log(name))
            .collect();
        // `events-7.1.jsonl` holds the older lines and sorts before `events-7.jsonl`.
        names.sort();
        let mut present = Vec::new();
        for name in names {
            let Ok(log) = Log::open(&self.dir, &name) else {
                continue;
            };
            present.push(log.inode);
            if self.logs.iter().all(|known| known.inode != log.inode) {
                self.logs.push(log);
            }
        }
        let mut ended = Vec::new();
        for log in &mut self.logs {
            while let Some(line) = log.next_line() {
                let Ok(line) = serde_json::from_slice::<Line>(&line) else {
                    continue;
                };
                let snapshot = &log.snapshot;
                ended.extend(
                    self.sessions
                        .read(line, |session| snapshot_platform(snapshot, session)),
                );
            }
        }
        self.logs.retain(|log| present.contains(&log.inode));
        ended
    }
}

fn is_log(name: &str) -> bool {
    name.starts_with("events-") && name.ends_with(".jsonl")
}

pub struct TurnWatch {
    done: Pulse,
    failed: Pulse,
    stop: Arc<AtomicBool>,
    wake: mpsc::SyncSender<()>,
}

impl TurnWatch {
    pub fn start(hermes_home: &Path) -> Result<Self, IslandError> {
        let unavailable = |_| IslandError::unavailable("Hermes cache folder cannot be watched");
        let cache = hermes_home.join("cache");
        let dir = cache.join("habby-metrics");
        // One waiting wake-up is enough: a pass reads everything that is new.
        let (wake, woken) = mpsc::sync_channel(1);
        let (events, target) = (wake.clone(), dir.clone());
        let mut watcher =
            notify::recommended_watcher(move |event: notify::Result<notify::Event>| {
                let relevant = event.map_or(true, |event| {
                    event.need_rescan()
                        || !matches!(event.kind, EventKind::Access(_))
                            && event.paths.iter().any(|path| {
                                *path == target
                                    || path.parent() == Some(&target)
                                        && path
                                            .file_name()
                                            .and_then(|n| n.to_str())
                                            .is_some_and(is_log)
                            })
                });
                if relevant {
                    let _ = events.try_send(());
                }
            })
            .map_err(unavailable)?;
        watcher
            .watch(&cache, RecursiveMode::NonRecursive)
            .map_err(unavailable)?;
        let mut reader = Reader {
            dir,
            watcher,
            watched: None,
            logs: Vec::new(),
            sessions: Sessions::default(),
        };
        reader.watch();
        reader.read();
        let turns = Self {
            done: Pulse::default(),
            failed: Pulse::default(),
            stop: Arc::default(),
            wake,
        };
        let (done, failed, stop) = (turns.done.clone(), turns.failed.clone(), turns.stop.clone());
        std::thread::Builder::new()
            .name("hi-hermes-turns".into())
            .spawn(move || {
                while woken.recv().is_ok() && !stop.load(Ordering::Acquire) {
                    reader.watch();
                    for outcome in reader.read() {
                        match outcome {
                            Outcome::Done => done.fire(),
                            Outcome::Failed => failed.fire(),
                        }
                    }
                }
            })
            .map_err(|_| IslandError::io("Hermes turn reader unavailable"))?;
        Ok(turns)
    }

    pub fn done(&self) -> watch::Receiver<u64> {
        self.done.watch()
    }

    pub fn failed(&self) -> watch::Receiver<u64> {
        self.failed.watch()
    }
}

impl Drop for TurnWatch {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Release);
        let _ = self.wake.try_send(());
    }
}
