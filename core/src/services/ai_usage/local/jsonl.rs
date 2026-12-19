//! Shared read-only primitives for native append-only transcripts.
use super::{check_deadline, truncate, Result, Unavailable};
use jiff::Timestamp;
use std::{
    fs,
    hash::{DefaultHasher, Hasher},
    io::{BufRead, BufReader, Read, Seek, SeekFrom},
    os::unix::fs::{FileExt, MetadataExt, OpenOptionsExt},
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

    // A copy-truncate rotation can outgrow the old length between polls
    // without changing the inode. Verify a bounded sample at the previous
    // end before trusting cached facts. Keep no transcript text in the cursor.
    pub(super) fn read_from(
        self,
        path: &Path,
        previous: Cursor,
    ) -> Option<(impl Read, Cursor, bool)> {
        let mut file = self.open(path)?;
        let fingerprint = |end: u64| {
            let mut bytes = [0; 1024];
            let start = end.saturating_sub(bytes.len() as u64);
            let sample = &mut bytes[..(end - start) as usize];
            file.read_exact_at(sample, start).ok()?;
            let mut hash = DefaultHasher::new();
            hash.write(sample);
            Some(hash.finish())
        };
        let resume = match previous.checkpoint {
            Some((end, hash)) => fingerprint(end)? == hash,
            None => false,
        };
        let mut cursor = if resume { previous } else { Cursor::default() };
        cursor.checkpoint = Some((self.len, fingerprint(self.len)?));
        file.seek(SeekFrom::Start(cursor.offset)).ok()?;
        Some((
            file.take(self.len.checked_sub(cursor.offset)?),
            cursor,
            resume,
        ))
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
    offset: u64,
    checkpoint: Option<(u64, u64)>,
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
