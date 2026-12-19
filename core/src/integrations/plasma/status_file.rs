//! Atomic status snapshots as a REGULAR 0600 file (SPEC §8 Phase 3, revised after review).
//!
//! Legacy readers, rollback tools and crash recovery all expect `status.json` to be a regular
//! file. Ownership is the two singleton locks (`island.lock` + `instance.lock`, held by the
//! `InstanceGuard` that owns this writer), not the file's name: each update writes a temp file
//! IN THE SAME DIRECTORY and `rename`s it over `status.json`. On top of that contract the writer
//! stays fail-closed: it refuses to publish over anything that is not what it last wrote, and
//! it only ever removes the exact file it published.
use anyhow::{ensure, Context, Result};
use serde_json::Value;
use std::{
    ffi::CString,
    fs::{self, OpenOptions},
    io::{Read, Write},
    os::unix::{
        ffi::OsStrExt,
        fs::{MetadataExt, OpenOptionsExt, PermissionsExt},
    },
    path::{Path, PathBuf},
    sync::atomic::{AtomicU64, Ordering},
};

static NEXT: AtomicU64 = AtomicU64::new(0);

/// The one status error that must stop the writer: someone else now owns `status.json`.
/// Everything else (a transient IO or main-thread hiccup) is retried on the next update.
#[derive(Debug)]
pub struct OwnershipLost;
impl std::fmt::Display for OwnershipLost {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Status ownership was replaced")
    }
}
impl std::error::Error for OwnershipLost {}
const LIMIT: usize = 1024 * 1024;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Identity(pub u64, pub u64);
impl Identity {
    pub(crate) fn at(path: &Path) -> Result<Self> {
        let m = fs::symlink_metadata(path)?;
        Ok(Self(m.dev(), m.ino()))
    }
    pub(crate) fn matches(self, path: &Path) -> bool {
        Self::at(path).is_ok_and(|current| current == self)
    }
}

fn rename_with(from: &Path, to: &Path, flags: libc::c_uint) -> Result<()> {
    let from = CString::new(from.as_os_str().as_bytes())?;
    let to = CString::new(to.as_os_str().as_bytes())?;
    // SAFETY: both paths are NUL-terminated and live for the syscall.
    let result = unsafe {
        libc::renameat2(
            libc::AT_FDCWD,
            from.as_ptr(),
            libc::AT_FDCWD,
            to.as_ptr(),
            flags,
        )
    };
    if result != 0 {
        return Err(std::io::Error::last_os_error().into());
    }
    Ok(())
}

struct Published {
    identity: Identity,
    bytes: Vec<u8>,
}

/// Keep this writer inside the instance guard, after acquiring both singleton locks.
/// No status path is claimed until `update` publishes its first complete snapshot.
pub struct StatusFile {
    data: PathBuf,
    path: PathBuf,
    published: Option<Published>,
    closed: bool,
}
impl StatusFile {
    pub fn new(data: &Path) -> Result<Self> {
        let meta = fs::symlink_metadata(data)?;
        // SAFETY: geteuid has no preconditions.
        ensure!(
            meta.is_dir()
                && meta.uid() == unsafe { libc::geteuid() }
                && meta.permissions().mode() & 0o077 == 0,
            "Status directory is not private"
        );
        Ok(Self {
            data: data.to_owned(),
            path: data.join("status.json"),
            published: None,
            closed: false,
        })
    }
    pub fn path(&self) -> &Path {
        &self.path
    }
    /// Is `status.json` still exactly the file this writer published?
    fn still_ours(&self) -> bool {
        self.matches_published(&self.path)
    }

    fn matches_published(&self, path: &Path) -> bool {
        let Some(published) = &self.published else {
            return false;
        };
        if !published.identity.matches(path) {
            return false;
        }
        let Ok(file) = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC | libc::O_NONBLOCK)
            .open(path)
        else {
            return false;
        };
        let Ok(meta) = file.metadata() else {
            return false;
        };
        if Identity(meta.dev(), meta.ino()) != published.identity {
            return false;
        }
        let mut bytes = Vec::with_capacity(published.bytes.len() + 1);
        file.take(published.bytes.len() as u64 + 1)
            .read_to_end(&mut bytes)
            .is_ok()
            && bytes == published.bytes
    }
    pub fn update(&mut self, snapshot: &Value) -> Result<()> {
        ensure!(!self.closed, "Status writer is closed");
        ensure!(
            snapshot.is_object() && snapshot["pid"].as_u64() == Some(u64::from(std::process::id())),
            "Status snapshot must name this process"
        );
        if self.published.is_some() {
            if !self.still_ours() {
                return Err(OwnershipLost.into());
            }
        } else {
            match fs::symlink_metadata(&self.path) {
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
                _ => anyhow::bail!("Refusing to overwrite an existing status"),
            }
        }
        let bytes = serde_json::to_vec(snapshot)?;
        ensure!(bytes.len() <= LIMIT, "Status snapshot exceeds limit");
        // Same directory as the destination, so `rename` is atomic on one filesystem.
        let temp = self.data.join(format!(
            ".status.json.{}.{}.tmp",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let identity = self.publish(&temp, &bytes)?;
        self.published = Some(Published { identity, bytes });
        Ok(())
    }

    fn publish(&self, temp: &Path, bytes: &[u8]) -> Result<Identity> {
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC)
            .open(temp)
            .context("Creating pending status")?;
        let meta = file.metadata()?;
        let pending = Identity(meta.dev(), meta.ino());
        let result = (|| -> Result<Identity> {
            file.write_all(bytes)?;
            // No fsync for ephemeral heartbeats. Keep readers on a complete
            // snapshot and validate the actual displaced inode before unlinking.
            if self.published.is_none() {
                rename_with(temp, &self.path, libc::RENAME_NOREPLACE)
                    .context("Publishing initial status")?;
            } else {
                rename_with(temp, &self.path, libc::RENAME_EXCHANGE)
                    .context("Exchanging status")?;
                if !self.matches_published(temp) {
                    // A second replacement during recovery must not cause us
                    // to unlink either foreign file.
                    if pending.matches(&self.path) {
                        if let Err(error) = rename_with(temp, &self.path, libc::RENAME_EXCHANGE) {
                            self.preserve_displaced(temp)?;
                            return Err(error.context(OwnershipLost));
                        }
                    }
                    if !pending.matches(temp) {
                        self.preserve_displaced(temp)?;
                    }
                    return Err(OwnershipLost.into());
                }
                if let Err(error) = fs::remove_file(temp) {
                    tracing::warn!(%error, "Cannot remove previous status snapshot");
                }
            }
            Ok(pending)
        })();
        if result.is_err() && pending.matches(temp) {
            if let Err(error) = fs::remove_file(temp) {
                tracing::warn!(%error, "Cannot remove own pending status snapshot");
            }
        }
        result
    }

    // Keep unowned files outside the namespace reclaimed as stale .tmp files.
    fn recovery_path(&self) -> PathBuf {
        self.data.join(format!(
            ".status.json.{}.{}.recovery",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ))
    }

    fn preserve_displaced(&self, temp: &Path) -> Result<()> {
        let recovery = self.recovery_path();
        rename_with(temp, &recovery, libc::RENAME_NOREPLACE).context(OwnershipLost)?;
        tracing::warn!(?recovery, "Preserved displaced status during recovery");
        Ok(())
    }

    fn retire(&self) -> Result<()> {
        let retired = self.recovery_path();
        rename_with(&self.path, &retired, libc::RENAME_NOREPLACE).context("Retiring status")?;
        if self.matches_published(&retired) {
            fs::remove_file(&retired).context("Removing owned status file")
        } else {
            rename_with(&retired, &self.path, libc::RENAME_NOREPLACE).with_context(|| {
                format!("Cannot restore displaced status from {}", retired.display())
            })
        }
    }

    /// Explicit shutdown reports errors; Drop also attempts cleanup and logs failures.
    /// Removes `status.json` only when it is byte-for-byte and inode-for-inode what this writer
    /// last published: a replacement (even one naming our PID) is never deleted.
    pub fn shutdown(&mut self) -> Result<()> {
        if self.closed {
            return Ok(());
        }
        if self.still_ours() {
            self.retire()?;
        }
        self.closed = true;
        Ok(())
    }
}
impl Drop for StatusFile {
    fn drop(&mut self) {
        if let Err(error) = self.shutdown() {
            tracing::warn!(%error, "Status cleanup failed");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::singleton::tests::Fixture;
    use serde_json::json;
    use std::os::unix::fs::symlink;

    // Inject a non-cooperating rename after the ownership check in update
    // or shutdown. Even byte-for-byte copies belong to the other writer.
    fn replace_after_check(writer: &StatusFile, bytes: &[u8]) -> Identity {
        if writer.published.is_some() {
            assert!(writer.still_ours());
        } else {
            assert!(!writer.path().exists());
        }
        let other = writer.data.join("other");
        fs::write(&other, bytes).unwrap();
        let identity = Identity::at(&other).unwrap();
        fs::rename(other, writer.path()).unwrap();
        identity
    }

    #[test]
    fn late_replacement_survives_first_publication() {
        let fixture = Fixture::new();
        let writer = StatusFile::new(&fixture.0).unwrap();
        let foreign = replace_after_check(&writer, b"foreign");
        let result = writer.publish(&fixture.0.join("pending"), b"first");
        assert!(foreign.matches(writer.path()));
        assert!(result.is_err());
    }

    #[test]
    fn late_replacement_survives_update() {
        let fixture = Fixture::new();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        let snapshot = json!({"pid":std::process::id()});
        writer.update(&snapshot).unwrap();
        let foreign = replace_after_check(&writer, &serde_json::to_vec(&snapshot).unwrap());
        let pending = fixture.0.join("pending");
        let result = writer.publish(&pending, b"next");
        assert!(foreign.matches(writer.path()));
        assert!(!pending.exists());
        assert!(result.unwrap_err().is::<OwnershipLost>());
    }

    #[test]
    fn late_replacement_survives_shutdown() {
        let fixture = Fixture::new();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        writer.update(&json!({"pid":std::process::id()})).unwrap();
        let foreign = replace_after_check(&writer, b"foreign");
        writer.retire().unwrap();
        assert!(foreign.matches(writer.path()));
        assert_eq!(fs::read(writer.path()).unwrap(), b"foreign");
    }

    #[test]
    fn status_temp_collision_preserves_existing_snapshot() {
        let fixture = Fixture::new();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        let snapshot = json!({"pid":std::process::id(),"mode":"idle"});
        writer.update(&snapshot).unwrap();
        let temp = fixture.0.join("pending.tmp");
        fs::write(&temp, b"pending").unwrap();
        assert!(writer.publish(&temp, b"replacement").is_err());
        assert_eq!(
            fs::read(writer.path()).unwrap(),
            serde_json::to_vec(&snapshot).unwrap()
        );
        assert_eq!(fs::read(&temp).ok().as_deref(), Some(b"pending".as_slice()));
    }

    #[test]
    fn status_is_a_regular_private_file_updated_by_same_directory_rename() {
        let fixture = Fixture::new();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        let mut inodes = Vec::new();
        for mode in ["idle", "preview", "pinned"] {
            let snapshot = json!({"pid":std::process::id(),"mode":mode,"updated":1});
            writer.update(&snapshot).unwrap();
            let meta = fs::symlink_metadata(writer.path()).unwrap();
            assert!(meta.is_file(), "status.json must be a regular file");
            assert_eq!(meta.permissions().mode() & 0o777, 0o600);
            assert_eq!(meta.nlink(), 1);
            assert_eq!(
                serde_json::from_slice::<Value>(&fs::read(writer.path()).unwrap()).unwrap(),
                snapshot
            );
            inodes.push(meta.ino());
        }
        // Rename-based publication: every update is a NEW inode (atomic replace), and no
        // temp file survives in the directory.
        assert!(
            inodes[0] != inodes[1] && inodes[1] != inodes[2],
            "{inodes:?}"
        );
        let leftovers: Vec<_> = fs::read_dir(&fixture.0)
            .unwrap()
            .map(|e| e.unwrap().file_name().to_string_lossy().into_owned())
            .filter(|n| n.contains(".tmp"))
            .collect();
        assert!(leftovers.is_empty(), "{leftovers:?}");
        writer.shutdown().unwrap();
        assert!(fs::symlink_metadata(writer.path()).is_err());
    }

    #[test]
    fn a_reader_never_observes_a_partial_snapshot() {
        let fixture = Fixture::new();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        let path = writer.path().to_owned();
        let stop = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let flag = stop.clone();
        let reader = std::thread::spawn(move || {
            let mut seen = 0u32;
            while !flag.load(Ordering::Relaxed) {
                if let Ok(bytes) = fs::read(&path) {
                    let value: Value = serde_json::from_slice(&bytes).unwrap();
                    assert_eq!(value["pad"].as_str().unwrap().len(), 4096);
                    seen += 1;
                }
            }
            seen
        });
        for i in 0..200 {
            writer
                .update(&json!({"pid":std::process::id(),"i":i,"pad":"x".repeat(4096)}))
                .unwrap();
        }
        stop.store(true, Ordering::Relaxed);
        assert!(reader.join().unwrap() > 0);
    }

    #[test]
    fn atomic_status_updates_preserve_foreign_replacements_even_with_same_pid() {
        let fixture = Fixture::new();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        writer
            .update(&json!({"pid":std::process::id(),"mode":"idle"}))
            .unwrap();
        fs::remove_file(writer.path()).unwrap();
        let foreign = json!({"pid":std::process::id(),"foreign":true}).to_string();
        fs::write(writer.path(), &foreign).unwrap();
        let error = writer
            .update(&json!({"pid":std::process::id()}))
            .unwrap_err();
        assert!(error.downcast_ref::<OwnershipLost>().is_some(), "{error}");
        writer.shutdown().unwrap();
        assert_eq!(fs::read_to_string(writer.path()).unwrap(), foreign);
    }

    #[test]
    fn in_place_overwrite_of_our_inode_is_also_detected_and_preserved() {
        let fixture = Fixture::new();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        writer
            .update(&json!({"pid":std::process::id(),"mode":"idle"}))
            .unwrap();
        let foreign = json!({"pid":std::process::id(),"mode":"HIJACK"}).to_string();
        fs::write(writer.path(), &foreign).unwrap(); // same inode, different bytes
        assert!(writer.update(&json!({"pid":std::process::id()})).is_err());
        writer.shutdown().unwrap();
        assert_eq!(fs::read_to_string(writer.path()).unwrap(), foreign);
    }

    #[test]
    fn status_initial_publication_never_overwrites_existing_file_or_symlink() {
        let fixture = Fixture::new();
        fs::write(fixture.0.join("target"), "foreign").unwrap();
        symlink("target", fixture.0.join("status.json")).unwrap();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        assert!(writer.update(&json!({"pid":std::process::id()})).is_err());
        writer.shutdown().unwrap();
        assert_eq!(
            fs::read_to_string(fixture.0.join("status.json")).unwrap(),
            "foreign"
        );
        // a regular pre-existing file is refused too, and left untouched
        fs::remove_file(fixture.0.join("status.json")).unwrap();
        fs::write(fixture.0.join("status.json"), "regular").unwrap();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        assert!(writer.update(&json!({"pid":std::process::id()})).is_err());
        assert_eq!(
            fs::read_to_string(fixture.0.join("status.json")).unwrap(),
            "regular"
        );
    }

    #[test]
    fn snapshot_must_name_this_process_and_respect_the_size_limit() {
        let fixture = Fixture::new();
        let mut writer = StatusFile::new(&fixture.0).unwrap();
        assert!(writer.update(&json!({"pid":1})).is_err());
        assert!(writer.update(&json!([1])).is_err());
        let huge = json!({"pid":std::process::id(),"pad":"x".repeat(LIMIT)});
        assert!(writer.update(&huge).is_err());
        assert!(fs::symlink_metadata(writer.path()).is_err());
    }
}
