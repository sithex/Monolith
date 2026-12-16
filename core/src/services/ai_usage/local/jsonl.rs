//! Shared read-only primitives for native append-only transcripts.
use super::{check_deadline, truncate, Result, Unavailable};
use jiff::Timestamp;
use std::{
    fs,
    io::{BufRead, BufReader, Read, Seek, SeekFrom},
    os::unix::fs::{MetadataExt, OpenOptionsExt},
    path::Path,
    time::Instant,
};

pub(super) const MAX_CACHED_FILES: usize = 5000;
const MAX_LINE: u64 = 16 * 1024 * 1024;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) struct FileStamp {
    ino: u64,
    len: u64,
    mtime_sec: i64,
    mtime_nsec: i64,
}

impl FileStamp {
    pub(super) fn from_meta(m: &fs::Metadata) -> Self {
        Self {
            ino: m.ino(),
            len: m.len(),
            mtime_sec: m.mtime(),
            mtime_nsec: m.mtime_nsec(),
        }
    }

    pub(super) fn grew_from(self, old: Self) -> bool {
        self.ino == old.ino && self.len > old.len
    }

    pub(super) fn open(self, path: &Path) -> Option<fs::File> {
        let file = fs::OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
            .open(path)
            .ok()?;
        let meta = file.metadata().ok()?;
        (meta.is_file() && Self::from_meta(&meta) == self).then_some(file)
    }

    pub(super) fn read_from(self, path: &Path, offset: u64) -> Option<impl Read> {
        let mut file = self.open(path)?;
        file.seek(SeekFrom::Start(offset)).ok()?;
        Some(file.take(self.len.checked_sub(offset)?))
    }
}

pub(super) fn real_dir(dir: &Path) -> bool {
    fs::symlink_metadata(dir).is_ok_and(|m| m.file_type().is_dir())
}

pub(super) fn parse_ts(text: &str) -> Option<f64> {
    let ts: Timestamp = text.parse().ok()?;
    Some(ts.as_second() as f64 + f64::from(ts.subsec_nanosecond()) / 1e9)
}

pub(super) fn project_from_cwd(cwd: &str) -> Option<String> {
    let name = cwd
        .rsplit('/')
        .find(|part| !part.is_empty() && *part != ".");
    name.map(|n| truncate(n, 120))
}

/// Resume at the beginning of an incomplete record. An oversized record is discarded
/// through its newline, including when its remaining bytes arrive on a later poll.
#[derive(Clone, Copy, Default)]
pub(super) struct Cursor {
    pub(super) offset: u64,
    skipping: bool,
}

impl Cursor {
    pub(super) fn scan(
        mut self,
        reader: impl Read,
        deadline: Instant,
        mut accept: impl FnMut(&[u8]),
    ) -> Result<Self> {
        let mut input = BufReader::with_capacity(256 * 1024, reader);
        let mut line = Vec::new();
        loop {
            check_deadline(deadline)?;
            line.clear();
            let n = input
                .by_ref()
                .take(MAX_LINE + 1)
                .read_until(b'\n', &mut line)
                .map_err(|_| Unavailable::Read)? as u64;
            if n == 0 {
                break;
            }
            if line.last() == Some(&b'\n') {
                if !self.skipping {
                    accept(&line[..line.len() - 1]);
                }
                self.skipping = false;
            } else if n > MAX_LINE || self.skipping {
                self.skipping = true;
            } else {
                break;
            }
            self.offset += n;
        }
        Ok(self)
    }
}
