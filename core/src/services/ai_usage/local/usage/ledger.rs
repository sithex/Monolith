//! Each session contributes to exactly one local start-day cohort. Replace the
//! entire cohort by source + id, even when its day or model attribution changes.
use super::{Date, Session};
use crate::services::{autostart::atomic_write, read_only_sqlite::open_regular};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeMap, HashSet},
    fs,
    io::{self, Read},
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

const VERSION: u32 = 1;
const CLAUDE_INDEX_VERSION: u32 = 1;
const MAX_LEDGER_BYTES: u64 = 128 * 1024 * 1024;
const MAX_CLAUDE_INDEX_BYTES: u64 = 64 * 1024 * 1024;

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(super) struct Ledger {
    version: u32,
    #[serde(with = "display")]
    first_day: Date,
    entries: Vec<Session>,
}

/// Companion ownership index for Claude Code response deduplication across pruned transcripts.
/// Stored as a sibling file so `ai-usage-ledger.json` remains strictly version-1 compatible.
#[derive(Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(super) struct ClaudeIndex {
    version: u32,
    pub(super) owners: BTreeMap<String, Vec<String>>,
}

impl Ledger {
    pub(super) fn claude_ids(&self) -> HashSet<&str> {
        self.entries
            .iter()
            .filter(|s| s.source == "claude-code")
            .map(|s| s.session_id.as_str())
            .collect()
    }
}

fn claude_index_path(ledger_path: &Path) -> PathBuf {
    let mut path = ledger_path.as_os_str().to_owned();
    path.push(".claude-index.json");
    PathBuf::from(path)
}

fn quarantine(path: &Path, message: &str) -> io::Result<()> {
    // Never overwrite a previous recovery copy or replace a file we couldn't preserve.
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let mut backup = path.as_os_str().to_owned();
    backup.push(format!(".bad-{stamp}"));
    fs::hard_link(path, backup)?;
    // Leave the original in place until the fresh atomic save succeeds.
    tracing::warn!("{message}");
    Ok(())
}

// Preserve every bit of fractional timestamps and prices even with serde_json's
// default (non-roundtrip) float parser. Counters are integral JSON numbers.
pub(super) mod display {
    use serde::{Deserialize, Deserializer, Serializer};
    use std::{fmt::Display, str::FromStr};

    pub fn serialize<S: Serializer>(value: &impl Display, s: S) -> Result<S::Ok, S::Error> {
        s.collect_str(value)
    }

    pub fn deserialize<'de, T: FromStr, D: Deserializer<'de>>(d: D) -> Result<T, D::Error>
    where
        T::Err: Display,
    {
        String::deserialize(d)?
            .parse()
            .map_err(serde::de::Error::custom)
    }
}

fn read(path: &Path) -> io::Result<Option<Ledger>> {
    read_with_limit(path, MAX_LEDGER_BYTES)
}

fn read_with_limit(path: &Path, max_bytes: u64) -> io::Result<Option<Ledger>> {
    let file = match open_regular(path) {
        Ok(file) => file,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e),
    };
    let mut bytes = Vec::new();
    file.take(max_bytes + 1).read_to_end(&mut bytes)?;
    if bytes.len() as u64 <= max_bytes {
        if let Ok(ledger) = serde_json::from_slice::<Ledger>(&bytes) {
            if ledger.version == VERSION
                && ledger.entries.iter().all(Session::valid)
                && ledger.entries.windows(2).all(|w| w[0].key() < w[1].key())
            {
                return Ok(Some(ledger));
            }
        }
    }

    quarantine(path, "Invalid AI usage ledger preserved as a recovery copy")?;
    Ok(None)
}

pub(super) struct SavedState {
    pub(super) ledger: Option<Ledger>,
    pub(super) ledger_readable: bool,
    pub(super) claude_index: Option<ClaudeIndex>,
    pub(super) claude_index_readable: bool,
}

fn read_claude_index(path: &Path) -> io::Result<Option<ClaudeIndex>> {
    let file = match open_regular(path) {
        Ok(file) => file,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e),
    };
    let mut bytes = Vec::new();
    file.take(MAX_CLAUDE_INDEX_BYTES + 1)
        .read_to_end(&mut bytes)?;
    if bytes.len() as u64 <= MAX_CLAUDE_INDEX_BYTES {
        if let Ok(index) = serde_json::from_slice::<ClaudeIndex>(&bytes) {
            if index.version == CLAUDE_INDEX_VERSION {
                return Ok(Some(index));
            }
        }
    }
    quarantine(
        path,
        "Invalid Claude response index preserved as a recovery copy",
    )?;
    Ok(None)
}

pub(super) fn load(path: &Path) -> SavedState {
    let (ledger, ledger_readable) = match read(path) {
        Ok(saved) => (saved, true),
        Err(e) => {
            tracing::warn!(%e, "Could not read AI usage ledger");
            (None, false)
        }
    };
    let (claude_index, claude_index_readable) = if ledger_readable {
        match read_claude_index(&claude_index_path(path)) {
            Ok(index) => (index, true),
            Err(e) => {
                tracing::warn!(%e, "Could not read Claude response index");
                (None, false)
            }
        }
    } else {
        (None, false)
    };
    SavedState {
        ledger,
        ledger_readable,
        claude_index,
        claude_index_readable,
    }
}

pub(super) fn merge(
    path: &Path,
    saved_state: SavedState,
    sessions: &mut Vec<Session>,
    today: Date,
    live_claude_owners: BTreeMap<String, Vec<String>>,
) -> Option<Date> {
    if !saved_state.ledger_readable {
        return None;
    }
    let saved = saved_state.ledger;
    let previous = saved.as_ref().map(|s| s.first_day);
    let mut changed = saved.is_none();
    if let Some(saved) = saved {
        // Both inputs are sorted and unique. Never sum saved and live parts.
        let live = sessions.len();
        let mut matched = 0;
        for old in saved.entries {
            match sessions[..live].binary_search_by(|s| s.key().cmp(&old.key())) {
                Ok(i) => {
                    matched += 1;
                    changed |= sessions[i] != old;
                }
                Err(_) => sessions.push(old),
            }
        }
        changed |= matched != live;
        sessions.sort_by(|a, b| a.key().cmp(&b.key()));
    }
    let (recorded, ledger_ok) = if !changed {
        (previous, true)
    } else {
        let ledger = Ledger {
            version: VERSION,
            first_day: previous.unwrap_or(today),
            entries: std::mem::take(sessions),
        };
        let bytes = serde_json::to_vec(&ledger);
        *sessions = ledger.entries;
        let ok = bytes.is_ok_and(|bytes| {
            atomic_write(path, &bytes, "Could not save AI usage ledger").is_ok()
        });
        if ok {
            (Some(ledger.first_day), true)
        } else {
            tracing::warn!("Could not save AI usage ledger");
            (previous, false)
        }
    };
    if ledger_ok && saved_state.claude_index_readable {
        let mut merged_owners = BTreeMap::new();
        let prev_owners = saved_state.claude_index.as_ref().map(|idx| &idx.owners);
        for session in sessions.iter().filter(|s| s.source == "claude-code") {
            if let Some(hashes) = live_claude_owners.get(&session.session_id) {
                if !hashes.is_empty() {
                    merged_owners.insert(session.session_id.clone(), hashes.clone());
                }
            } else if let Some(hashes) = prev_owners.and_then(|o| o.get(&session.session_id)) {
                if !hashes.is_empty() {
                    merged_owners.insert(session.session_id.clone(), hashes.clone());
                }
            }
        }
        let unchanged = match saved_state.claude_index.as_ref() {
            None => merged_owners.is_empty(),
            Some(prev) => prev.owners == merged_owners,
        };
        if !unchanged {
            let index = ClaudeIndex {
                version: CLAUDE_INDEX_VERSION,
                owners: merged_owners,
            };
            if let Ok(bytes) = serde_json::to_vec(&index) {
                let _ = atomic_write(
                    &claude_index_path(path),
                    &bytes,
                    "Could not save Claude response index",
                );
            }
        }
    }
    recorded
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[test]
    fn oversized_ledger_is_quarantined_without_unbounded_read() {
        let dir = std::env::temp_dir().join(format!(
            "monolith-ledger-cap-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("ai-usage-ledger.json");
        let valid = br#"{"version":1,"firstDay":"2026-11-01","entries":[]}"#;
        fs::write(&path, valid).unwrap();
        assert!(read_with_limit(&path, 16).unwrap().is_none());
        let backups: Vec<_> = fs::read_dir(&dir)
            .unwrap()
            .flatten()
            .filter(|e| e.file_name().to_string_lossy().contains(".bad-"))
            .collect();
        assert_eq!(backups.len(), 1);
        assert_eq!(fs::read(backups[0].path()).unwrap(), valid);
        let _ = fs::remove_dir_all(dir);
    }
}
