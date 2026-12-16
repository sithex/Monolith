//! Each session contributes to exactly one local start-day cohort. Replace the
//! entire cohort by source + id, even when its day or model attribution changes.
use super::{Date, Session};
use crate::services::{autostart::atomic_write, read_only_sqlite::open_regular};
use serde::{Deserialize, Serialize};
use std::{
    fs,
    io::{self, Read},
    path::Path,
    time::{SystemTime, UNIX_EPOCH},
};

const VERSION: u32 = 1;

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Ledger {
    version: u32,
    #[serde(with = "display")]
    first_day: Date,
    entries: Vec<Session>,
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
    let mut file = match open_regular(path) {
        Ok(file) => file,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e),
    };
    let mut bytes = Vec::new();
    file.read_to_end(&mut bytes)?;
    if let Ok(ledger) = serde_json::from_slice::<Ledger>(&bytes) {
        if ledger.version == VERSION
            && ledger.entries.iter().all(Session::valid)
            && ledger.entries.windows(2).all(|w| w[0].key() < w[1].key())
        {
            return Ok(Some(ledger));
        }
    }

    // Never overwrite a previous recovery copy or replace a file we couldn't preserve.
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let mut backup = path.as_os_str().to_owned();
    backup.push(format!(".bad-{stamp}"));
    fs::hard_link(path, backup)?;
    // Leave the original in place until the fresh atomic save succeeds.
    tracing::warn!("Invalid AI usage ledger preserved as a recovery copy");
    Ok(None)
}

pub(super) fn merge(path: &Path, sessions: &mut Vec<Session>, today: Date) -> Option<Date> {
    let saved = match read(path) {
        Ok(saved) => saved,
        Err(e) => {
            tracing::warn!(%e, "Could not read AI usage ledger");
            return None;
        }
    };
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
    if !changed {
        return previous;
    }
    let ledger = Ledger {
        version: VERSION,
        first_day: previous.unwrap_or(today),
        entries: std::mem::take(sessions),
    };
    let bytes = serde_json::to_vec(&ledger);
    *sessions = ledger.entries;
    let ok = bytes
        .is_ok_and(|bytes| atomic_write(path, &bytes, "Could not save AI usage ledger").is_ok());
    if ok {
        Some(ledger.first_day)
    } else {
        tracing::warn!("Could not save AI usage ledger");
        previous
    }
}
