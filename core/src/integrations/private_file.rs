//! Private, bounded instance-only persistence used by the Phase 6b apps.
use crate::error::IslandError;
use std::os::unix::fs::{MetadataExt, OpenOptionsExt};
use std::{
    fs::{self, OpenOptions},
    io::{Read, Write},
    path::Path,
    sync::atomic::{AtomicU64, Ordering},
};
static SERIAL: AtomicU64 = AtomicU64::new(0);

pub fn read(path: &Path, cap: usize) -> Result<Option<Vec<u8>>, IslandError> {
    let file = match OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC | libc::O_NONBLOCK)
        .open(path)
    {
        Ok(f) => f,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(_) => return Err(IslandError::io("Private file cannot be opened")),
    };
    let meta = file
        .metadata()
        .map_err(|_| IslandError::io("Private file metadata unavailable"))?;
    if !meta.is_file()
        || meta.uid() != unsafe { libc::geteuid() }
        || meta.mode() & 0o077 != 0
        || meta.len() > cap as u64
    {
        return Err(IslandError::invalid(
            "Private file permissions, type or size invalid",
        ));
    }
    let mut bytes = Vec::new();
    file.take(cap as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| IslandError::io("Private file read failed"))?;
    if bytes.len() > cap {
        return Err(IslandError::invalid("Private file too large"));
    }
    Ok(Some(bytes))
}

pub fn write(path: &Path, bytes: &[u8], cap: usize) -> Result<(), IslandError> {
    if bytes.len() > cap {
        return Err(IslandError::invalid("Private file too large"));
    }
    let parent = path
        .parent()
        .ok_or_else(|| IslandError::invalid("Private file has no parent"))?;
    let temp = parent.join(format!(
        ".apps-{}-{}.tmp",
        std::process::id(),
        SERIAL.fetch_add(1, Ordering::Relaxed)
    ));
    write_atomic(path, parent, &temp, bytes)
}

fn write_atomic(path: &Path, parent: &Path, temp: &Path, bytes: &[u8]) -> Result<(), IslandError> {
    let mut file = OpenOptions::new()
        .create_new(true)
        .write(true)
        .mode(0o600)
        .open(temp)
        .map_err(|_| IslandError::io("Private atomic save failed"))?;
    // We own the temporary name only from exclusive creation until rename.
    let result = (|| {
        file.write_all(bytes)?;
        file.sync_all()?;
        fs::rename(temp, path)
    })();
    if result.is_err() {
        if let Err(e) = fs::remove_file(temp) {
            if e.kind() != std::io::ErrorKind::NotFound {
                tracing::warn!("Private temporary file cleanup failed");
            }
        }
    }
    result
        .and_then(|()| fs::File::open(parent)?.sync_all())
        .map_err(|_| IslandError::io("Private atomic save failed"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{ffi::CString, os::unix::ffi::OsStrExt, sync::mpsc, time::Duration};

    #[test]
    fn temp_collision_preserves_other_writer() {
        let dir = crate::services::scratch("private-collision");
        let target = dir.join("target");
        let temp = dir.join("other.tmp");
        fs::write(&target, b"original").unwrap();
        fs::write(&temp, b"another writer").unwrap();
        assert!(write_atomic(&target, &dir, &temp, b"new").is_err());
        assert_eq!(fs::read(&target).unwrap(), b"original");
        assert_eq!(
            fs::read(&temp).ok().as_deref(),
            Some(b"another writer".as_slice())
        );
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn private_read_rejects_fifo_without_waiting_for_a_writer() {
        assert_fifo_rejected("calendar-local.ics", |path| read(path, 100).is_err());
    }

    #[test]
    fn clipboard_startup_rejects_fifo_without_waiting_for_a_writer() {
        use crate::{contract::settings::Settings, integrations::clipboard::Clipboard};

        assert_fifo_rejected("clipboard.json", |path| {
            let settings = Settings {
                clipboard_persist: true,
                ..Default::default()
            };
            Clipboard::new(path.parent().unwrap().to_owned(), settings).is_err()
        });
    }

    fn assert_fifo_rejected(name: &str, rejected: impl FnOnce(&Path) -> bool + Send) {
        let dir = crate::services::scratch("private-fifo");
        let path = dir.join(name);
        let name = CString::new(path.as_os_str().as_bytes()).unwrap();
        // SAFETY: the NUL-terminated path names only our scratch fixture.
        assert_eq!(unsafe { libc::mkfifo(name.as_ptr(), 0o600) }, 0);
        let (tx, rx) = mpsc::channel();
        let result = std::thread::scope(|scope| {
            let reader = scope.spawn(|| tx.send(rejected(&path)).unwrap());
            let result = rx.recv_timeout(Duration::from_secs(2));
            if result.is_err() {
                // Release a regressed blocking open before joining the reader.
                let _peer = OpenOptions::new()
                    .read(true)
                    .write(true)
                    .open(&path)
                    .unwrap();
                reader.join().unwrap();
            }
            result
        });
        fs::remove_dir_all(dir).unwrap();
        assert!(result.expect("reader blocked opening FIFO"));
    }
}
