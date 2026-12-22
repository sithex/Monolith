//! The KWin declarative-script lifecycle shared by the game mode and companion scripts.
//!
//! Both scripts are private per-user files that KWin loads from a path and starts over
//! D-Bus: `unloadScript` (only ever this process's own name), `loadDeclarativeScript` and
//! `start`. Everything runs in-process on the caller's zbus connection, so no `qdbus` binary
//! is spawned; every call is bounded by [`dbus_util::CALL_TIMEOUT`].
//!
//! `start` runs every loaded script that is not running yet and leaves running ones alone. The
//! per-script `run` on `/Scripting/Script<id>` is not usable: KWin numbers a script by how many
//! are loaded, so after an unload a new script can get a number another one still holds, and
//! `run` then silently reaches that other script.
use crate::integrations::dbus_util;
use anyhow::{Context, Result};
use std::{
    fs,
    os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt, PermissionsExt},
    path::{Path, PathBuf},
    sync::atomic::{AtomicU64, Ordering},
};
use zbus::Connection;

pub const KWIN: &str = "org.kde.KWin";

/// A private per-user copy of the script (KWin loads scripts from a file path).
fn write_script(dir: &Path, file_name: &str, script: &str) -> Result<PathBuf> {
    if !dir.exists() {
        // Recursive: the game-mode script lives in `<runtime>/monolith-gamemode-focus/gamemode`, and
        // its parent is created by nobody else.
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(dir)?;
    }
    let meta = fs::symlink_metadata(dir)?;
    // SAFETY: geteuid has no preconditions.
    if !meta.is_dir()
        || meta.uid() != unsafe { libc::geteuid() }
        || meta.permissions().mode() & 0o077 != 0
    {
        anyhow::bail!("KWin script directory must be private");
    }
    static SCRIPT_SERIAL: AtomicU64 = AtomicU64::new(0);
    let stem = file_name.strip_suffix(".qml").unwrap_or(file_name);
    let path = dir.join(file_name);
    let temp = dir.join(format!(
        ".{stem}-{}-{}.qml",
        std::process::id(),
        SCRIPT_SERIAL.fetch_add(1, Ordering::Relaxed)
    ));
    let result = (|| -> std::io::Result<()> {
        use std::io::Write;
        let mut file = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC)
            .open(&temp)?;
        file.write_all(script.as_bytes())?;
        file.sync_all()?;
        drop(file);
        fs::rename(&temp, &path)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result?;
    Ok(path)
}

/// Unloads `name` from KWin's scripting engine; harmless when it is not loaded.
pub async fn unload_script(conn: &Connection, name: &str) -> Result<()> {
    let _: bool = dbus_util::call(
        conn,
        KWIN,
        "/Scripting",
        "org.kde.kwin.Scripting",
        "unloadScript",
        &(name,),
    )
    .await?;
    Ok(())
}

/// Writes `script` into `dir`/`file_name`, (re)loads it under `name` and starts it.
///
/// `dir` should be an OWN subdirectory: KWin's QML loader caches directory listings, so a
/// file added to a directory it already listed (another script's) fails with "File name case
/// mismatch". The directory is only ever seen by KWin with the script already in it.
pub async fn load_script(
    conn: &Connection,
    dir: &Path,
    file_name: &str,
    name: &str,
    script: &str,
) -> Result<()> {
    let path = write_script(dir, file_name, script)?;
    let path = path.to_str().context("KWin script path must be UTF-8")?;
    unload_script(conn, name).await?;
    let id: i32 = dbus_util::call(
        conn,
        KWIN,
        "/Scripting",
        "org.kde.kwin.Scripting",
        "loadDeclarativeScript",
        &(path, name),
    )
    .await?;
    if id < 0 {
        anyhow::bail!("KWin refused the KWin script {name}");
    }
    let () = dbus_util::call(
        conn,
        KWIN,
        "/Scripting",
        "org.kde.kwin.Scripting",
        "start",
        &(),
    )
    .await?;
    Ok(())
}
