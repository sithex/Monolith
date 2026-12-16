//! AI usage + account connection adapters (port of island-rust `ai_usage` / `ai_connect`).

mod local;

use super::{hermes_launcher, process::run_bounded};
use crate::{
    contract::ai::{AiConnectResult, AiProvider, AiUsage, ProviderInfo},
    error::IslandError,
};
use serde_json::{json, Value};
use std::{
    ffi::OsString,
    os::unix::process::CommandExt,
    path::PathBuf,
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};

const CACHE_TTL: Duration = Duration::from_secs(60);
const POLL_TIMEOUT: Duration = Duration::from_secs(30);

/// Everything a refresh needs; cloneable so a background thread can own a copy.
#[derive(Clone)]
struct FetchConfig {
    home: PathBuf,
    local_profile: Option<OsString>,
    /// Used when the launcher file does not exist (`hermes` from PATH).
    fallback_hermes: PathBuf,
    /// Antigravity CLI (`agy`) used for `agy usage --json`.
    agy_program: PathBuf,
    /// Incremental per-file state of the native Codex CLI / Antigravity readers.
    native_cache: Arc<Mutex<local::NativeCache>>,
}

/// Shared mutable state, behind an `Arc` so background threads can outlive a call.
struct State {
    /// Serializes refreshes: concurrent callers wait, then find the fresh cache (coalescing).
    refresh: Mutex<()>,
    cache: Mutex<Option<(Instant, AiUsage)>>,
    /// A stale-while-revalidate refresh is in flight (single-flight flag).
    bg_running: AtomicBool,
    prewarmed: AtomicBool,
    ttl_ms: AtomicU64,
}

impl State {
    fn ttl(&self) -> Duration {
        Duration::from_millis(self.ttl_ms.load(Ordering::Relaxed))
    }

    fn entry(&self) -> Option<(Instant, AiUsage)> {
        self.cache.lock().ok()?.clone()
    }

    /// Take the refresh turn, then return cached data `accept` allows, else fetch and store.
    /// `since`: a forced call accepts only data stored at or after that instant.
    fn read(&self, cfg: &FetchConfig, since: Option<Instant>) -> Result<AiUsage, IslandError> {
        let _turn = self.refresh.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((when, usage)) = self.entry() {
            let ok = match since {
                Some(since) => when >= since,
                None => when.elapsed() < self.ttl(),
            };
            if ok {
                return Ok(usage);
            }
        }
        let usage = fetch(cfg);
        if let Ok(mut cache) = self.cache.lock() {
            *cache = Some((Instant::now(), usage.clone()));
        }
        Ok(usage)
    }
}

/// Clears the single-flight flag when the background thread ends, even by panic.
struct BgGuard(Arc<State>);

impl Drop for BgGuard {
    fn drop(&mut self) {
        self.0.bg_running.store(false, Ordering::Release);
    }
}

pub struct AiUsageService {
    cfg: FetchConfig,
    connect_program: PathBuf,
    state: Arc<State>,
}

fn json_object(bytes: &[u8]) -> Option<Value> {
    serde_json::from_slice::<Value>(bytes)
        .ok()
        .filter(Value::is_object)
}

fn antigravity_unavailable() -> Value {
    json!({"provider": "antigravity", "windows": [], "plan": null,
        "unavailable_reason": "Not connected"})
}

/// Map `agy usage --json` into the shared account shape. Any failure returns `None`.
fn antigravity_account(bytes: &[u8]) -> Option<Value> {
    let root = json_object(bytes)?;
    if root["status"].as_str() != Some("SUCCESS") {
        return None;
    }
    let groups = root["command"]["data"]["groups"].as_array()?;
    let mut windows = Vec::new();
    for group in groups {
        let detail = group["name"].as_str()?;
        for bucket in group["buckets"].as_array()? {
            let window = bucket["window"].as_str()?;
            let label = match window.to_lowercase().as_str() {
                "5h" => "Current session",
                "weekly" => "Current week",
                _ => bucket["name"].as_str()?,
            };
            let remaining = bucket["remaining_fraction"].as_f64()?;
            let resets_at = bucket["reset_time"].as_str()?;
            windows.push((
                window.eq_ignore_ascii_case("5h"),
                json!({
                    "label": label,
                    "used_percent": (1.0 - remaining) * 100.0,
                    "resets_at": resets_at,
                    "detail": detail,
                }),
            ));
        }
    }
    // Five-hour windows first, keeping the CLI's order within each group.
    windows.sort_by_key(|(is_5h, _)| !*is_5h);
    let windows: Vec<Value> = windows.into_iter().map(|(_, w)| w).collect();
    Some(json!({"provider": "antigravity", "windows": windows, "plan": null}))
}

/// `YYYY-MM-DDTHH:MM:SS.mmmZ` (UTC), 24 chars.
pub fn iso_now() -> String {
    use std::time::{SystemTime, UNIX_EPOCH};
    let time = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    let seconds = time.as_secs() as libc::time_t;
    // SAFETY: pointers refer to valid time_t/tm storage; gmtime_r fills tm on success.
    let tm = unsafe {
        let mut tm = std::mem::zeroed::<libc::tm>();
        if libc::gmtime_r(&seconds, &mut tm).is_null() {
            return String::new();
        }
        tm
    };
    format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}.{:03}Z",
        tm.tm_year + 1900,
        tm.tm_mon + 1,
        tm.tm_mday,
        tm.tm_hour,
        tm.tm_min,
        tm.tm_sec,
        time.subsec_millis()
    )
}

fn account_or_unavailable(account: std::thread::Result<Value>) -> Value {
    account.unwrap_or_else(|_| {
        json!({"provider":null,"source":null,"title":"Account limits","plan":null,"windows":[],"details":[],"unavailable_reason":"Hermes account usage is unavailable. Check sign-in and refresh."})
    })
}

/// One full read of both accounts plus the local database. Never fails: sources degrade.
fn fetch(cfg: &FetchConfig) -> AiUsage {
    let launcher = hermes_launcher(&cfg.home);
    let executable = if launcher.is_file() {
        launcher
    } else {
        cfg.fallback_hermes.clone()
    };
    let agy = cfg.agy_program.clone();
    // Query both accounts, not just whichever provider is selected in Hermes.
    // Only the public usage command is read; credentials never enter Ripple.
    let account = std::thread::spawn(move || {
        let hermes_workers: Vec<_> = ["anthropic", "openai-codex"]
            .into_iter()
            .map(|provider| {
                let executable = executable.clone();
                std::thread::spawn(move || {
                    let mut command = Command::new(executable);
                    command.args(["usage", "--provider", provider, "--json"]);
                    let mut value = run_bounded(command, POLL_TIMEOUT, 256 * 1024, true)
                        .ok()
                        .and_then(|bytes| json_object(&bytes))
                        .unwrap_or_else(|| {
                            json!({"windows":[], "plan":null,
                            "unavailable_reason":"Not connected"})
                        });
                    value["provider"] = json!(provider);
                    value
                })
            })
            .collect();
        let agy_worker = std::thread::spawn(move || {
            let mut command = Command::new(agy);
            command.args(["usage", "--json"]);
            run_bounded(command, POLL_TIMEOUT, 256 * 1024, true)
                .ok()
                .and_then(|bytes| antigravity_account(&bytes))
                .unwrap_or_else(antigravity_unavailable)
        });
        let mut accounts: Vec<Value> = hermes_workers
            .into_iter()
            .filter_map(|w| w.join().ok())
            .collect();
        if let Ok(account) = agy_worker.join() {
            accounts.push(account);
        }
        let mut primary = accounts
            .iter()
            .find(|a| a["provider"] == "openai-codex")
            .cloned()
            .unwrap_or_else(|| json!({"windows":[]}));
        primary["accounts"] = json!(accounts);
        primary
    });
    let local = local::read_bounded_cached(
        cfg.home.clone(),
        cfg.local_profile.clone(),
        POLL_TIMEOUT,
        Some(Arc::clone(&cfg.native_cache)),
    );
    let account = account_or_unavailable(account.join());
    AiUsage {
        account,
        local,
        providers: AiProvider::ALL
            .iter()
            .map(|p| ProviderInfo {
                id: p.id().to_owned(),
                label: p.label().to_owned(),
            })
            .collect(),
        fetched_at: iso_now(),
        stale: false,
    }
}

fn ledger_path(home: &std::path::Path, data_home: Option<OsString>) -> PathBuf {
    data_home
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| home.join(".local/share"))
        .join("monolith/ai-usage-ledger.json")
}

impl AiUsageService {
    pub fn new(_root: PathBuf, home: PathBuf) -> Self {
        // A host with a synthetic home must never inherit the desktop's data directory.
        let data_home = std::env::var_os("XDG_DATA_HOME")
            .filter(|_| std::env::var_os("HOME").as_deref() == Some(home.as_os_str()));
        let path = ledger_path(&home, data_home);
        Self {
            cfg: FetchConfig {
                home,
                local_profile: std::env::var_os("HERMES_HOME"),
                fallback_hermes: PathBuf::from("hermes"),
                agy_program: PathBuf::from("agy"),
                native_cache: Arc::new(Mutex::new(local::NativeCache::with_ledger(path))),
            },
            connect_program: PathBuf::from("konsole"),
            state: Arc::new(State {
                refresh: Mutex::new(()),
                cache: Mutex::new(None),
                bg_running: AtomicBool::new(false),
                prewarmed: AtomicBool::new(false),
                ttl_ms: AtomicU64::new(CACHE_TTL.as_millis() as u64),
            }),
        }
    }

    /// Override storage before the first refresh, e.g. for an isolated host.
    pub fn with_ledger_path(mut self, path: PathBuf) -> Self {
        self.cfg.native_cache = Arc::new(Mutex::new(local::NativeCache::with_ledger(path)));
        self
    }

    /// Trusted host/test configuration: the program `ai_connect` launches (default `konsole`).
    pub fn with_connect_program(mut self, program: PathBuf) -> Self {
        self.connect_program = program;
        self
    }

    /// Trusted host/test configuration: the executable used when the launcher is missing.
    pub fn with_fallback_hermes(mut self, program: PathBuf) -> Self {
        self.cfg.fallback_hermes = program;
        self
    }

    /// Trusted host/test configuration: the Antigravity CLI used for `agy usage --json`.
    pub fn with_agy_program(mut self, program: PathBuf) -> Self {
        self.cfg.agy_program = program;
        self
    }

    /// Cache lifetime before a read counts as stale (default 60 s).
    pub fn with_cache_ttl(self, ttl: Duration) -> Self {
        self.set_cache_ttl(ttl);
        self
    }

    fn set_cache_ttl(&self, ttl: Duration) {
        self.state
            .ttl_ms
            .store(ttl.as_millis() as u64, Ordering::Relaxed);
    }

    /// Warm the cache once, off the caller's thread and at low priority, so the first page open
    /// finds data. No timers: later refreshes are driven only by stale reads.
    pub fn prewarm(&self) {
        if self.state.prewarmed.swap(true, Ordering::AcqRel) {
            return;
        }
        let (state, cfg) = (self.state.clone(), self.cfg.clone());
        let spawned = std::thread::Builder::new()
            .name("ai-usage-prewarm".into())
            .spawn(move || {
                // SAFETY: plain syscall; who=0 with PRIO_PROCESS is the calling thread on Linux,
                // so the `hermes usage` children spawned from it inherit the niceness.
                unsafe {
                    libc::setpriority(libc::PRIO_PROCESS, 0, 10);
                }
                let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                    let _ = state.read(&cfg, None);
                }));
            });
        if let Err(error) = spawned {
            tracing::warn!(%error, "could not start the usage prewarm thread");
        }
    }

    /// Start at most one background refresh.
    fn revalidate(&self) {
        if self
            .state
            .bg_running
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return;
        }
        let guard = BgGuard(self.state.clone());
        let cfg = self.cfg.clone();
        let spawned = std::thread::Builder::new()
            .name("ai-usage-refresh".into())
            .spawn(move || {
                let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                    let _ = guard.0.read(&cfg, None);
                }));
                drop(guard);
            });
        if let Err(error) = spawned {
            // The closure (and its guard) was dropped, which cleared the flag.
            tracing::warn!(%error, "could not start the usage refresh thread");
        }
    }

    pub fn usage(&self) -> Result<AiUsage, IslandError> {
        self.usage_with(false)
    }

    /// Fresh cache: returned as is. Older than the TTL: the old value is returned at once with
    /// `stale: true` and one background refresh starts. No cache: block on a fetch (behind a
    /// running prewarm). `force` (the Refresh button) waits for fresh data; it takes its turn
    /// behind a running refresh and accepts what that refresh stored after this call began.
    pub fn usage_with(&self, force: bool) -> Result<AiUsage, IslandError> {
        let started = Instant::now();
        if !force {
            if let Some((when, mut usage)) = self.state.entry() {
                if when.elapsed() < self.state.ttl() {
                    return Ok(usage);
                }
                self.revalidate();
                usage.stale = true;
                return Ok(usage);
            }
        }
        self.state.read(&self.cfg, force.then_some(started))
    }

    /// Open an interactive sign-in (detached session). The provider is already an allow-listed
    /// enum, so no renderer-controlled string reaches argv.
    pub fn connect(&self, provider: AiProvider) -> AiConnectResult {
        let mut command = Command::new(&self.connect_program);
        command
            .args(provider.auth_args())
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        // SAFETY: setsid is async-signal-safe; the interactive terminal must outlive this app.
        unsafe {
            command.pre_exec(|| {
                if libc::setsid() < 0 {
                    Err(std::io::Error::last_os_error())
                } else {
                    Ok(())
                }
            });
        }
        match command.spawn() {
            Ok(mut child) => {
                std::thread::spawn(move || {
                    if let Err(error) = child.wait() {
                        tracing::debug!(%error, "sign-in terminal wait failed");
                    }
                });
                if let Ok(mut cache) = self.state.cache.lock() {
                    *cache = None;
                }
                AiConnectResult {
                    launched: true,
                    provider: Some(provider),
                    message: Some("Complete sign-in in Konsole, then Refresh. Launching does not confirm sign-in.".into()),
                    error: None,
                }
            }
            Err(error) => {
                tracing::warn!(%error, "could not launch the sign-in terminal");
                AiConnectResult {
                    launched: false,
                    provider: Some(provider),
                    message: None,
                    error: Some(
                        "Could not launch Konsole. Check that Konsole and Hermes are installed."
                            .into(),
                    ),
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::services::scratch;
    use std::{fs, os::unix::fs::PermissionsExt};

    fn fixture() -> PathBuf {
        let home = scratch("usage");
        let launcher = home.join(".hermes/hermes-agent/.hermes/bin/hermes");
        fs::create_dir_all(launcher.parent().unwrap()).unwrap();
        fs::write(
            &launcher,
            r#"#!/bin/sh
printf '%s\n' '{"provider":"openai-codex","windows":[],"details":[]}'
exit 1
"#,
        )
        .unwrap();
        fs::set_permissions(&launcher, fs::Permissions::from_mode(0o700)).unwrap();
        home
    }

    fn service(home: &std::path::Path) -> AiUsageService {
        let mut svc = AiUsageService::new(home.to_owned(), home.to_owned());
        svc.cfg.local_profile = None;
        // Tests never invoke the real `agy`; the default is a missing file.
        svc.with_ledger_path(home.join("test-ledger.json"))
            .with_agy_program(home.join("no-such-agy"))
    }

    #[test]
    fn ledger_path_uses_absolute_xdg_or_home_and_worker_override() {
        let home = fixture();
        let fallback = home.join(".local/share/monolith/ai-usage-ledger.json");
        assert_eq!(ledger_path(&home, None), fallback);
        assert_eq!(ledger_path(&home, Some("relative".into())), fallback);
        let data = home.join("xdg");
        assert_eq!(
            ledger_path(&home, Some(data.clone().into_os_string())),
            data.join("monolith/ai-usage-ledger.json")
        );
        let custom = home.join("private/custom.json");
        let svc = service(&home).with_ledger_path(custom.clone());
        let dir = home.join(".codex/sessions/2025/01/01");
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("rollout-test.jsonl"), concat!(r#"{"timestamp":"2025-01-01T00:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"output_tokens":5}}}}"#, "\n")).unwrap();
        let usage = svc.usage().unwrap();
        assert_eq!(usage.local["usage"]["daily"][0]["output"], 5);
        assert!(custom.is_file());
        assert!(!fallback.exists());
        assert!(!home.join("test-ledger.json").exists());
        fs::remove_dir_all(home).unwrap();
    }

    fn fake_agy(dir: &std::path::Path, body: &str) -> PathBuf {
        let program = dir.join("fake-agy");
        fs::write(&program, body).unwrap();
        fs::set_permissions(&program, fs::Permissions::from_mode(0o700)).unwrap();
        program
    }

    /// Launcher that logs each call; sleeps 1 s while a `slow` marker file exists.
    fn counting_launcher(dir: &std::path::Path) -> (PathBuf, impl Fn() -> usize) {
        let count = dir.join("calls");
        let slow = dir.join("slow");
        fs::write(
            hermes_launcher(dir),
            format!(
                "#!/bin/sh\necho x >> '{}'\n[ -e '{}' ] && sleep 1\nprintf '%s\\n' '{{\"windows\":[]}}'\n",
                count.display(),
                slow.display()
            ),
        )
        .unwrap();
        let calls = move || fs::read_to_string(&count).map_or(0, |t| t.lines().count());
        (slow, calls)
    }

    fn wait_for(what: &str, mut cond: impl FnMut() -> bool) {
        let deadline = Instant::now() + Duration::from_secs(10);
        while !cond() {
            assert!(Instant::now() < deadline, "timed out waiting for {what}");
            std::thread::sleep(Duration::from_millis(10));
        }
    }

    fn bg_idle(svc: &AiUsageService) -> bool {
        !svc.state.bg_running.load(Ordering::Acquire)
    }

    #[test]
    fn stale_read_returns_immediately_then_a_later_read_is_fresh() {
        let dir = fixture();
        let (slow, calls) = counting_launcher(&dir);
        let svc = service(&dir).with_cache_ttl(Duration::from_millis(50));
        let first = svc.usage().unwrap();
        assert!(!first.stale);
        assert_eq!(calls(), 2);
        wait_for("ttl expiry", || {
            svc.state
                .entry()
                .is_some_and(|(w, _)| w.elapsed() > svc.state.ttl())
        });
        fs::write(&slow, "").unwrap();
        let begun = Instant::now();
        let stale = svc.usage().unwrap();
        assert!(
            begun.elapsed() < Duration::from_millis(500),
            "stale read must not block"
        );
        assert!(stale.stale);
        assert_eq!(stale.fetched_at, first.fetched_at);
        assert_eq!(serde_json::to_value(&stale).unwrap()["stale"], true);
        wait_for("background refresh", || {
            bg_idle(&svc)
                && svc
                    .state
                    .entry()
                    .is_some_and(|(_, u)| u.fetched_at != first.fetched_at)
        });
        svc.set_cache_ttl(CACHE_TTL);
        let fresh = svc.usage().unwrap();
        assert!(!fresh.stale);
        assert_ne!(fresh.fetched_at, first.fetched_at);
        assert_eq!(calls(), 4);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn concurrent_stale_reads_start_exactly_one_refresh() {
        let dir = fixture();
        let (slow, calls) = counting_launcher(&dir);
        let svc = Arc::new(service(&dir).with_cache_ttl(Duration::from_millis(50)));
        let first = svc.usage().unwrap();
        wait_for("ttl expiry", || {
            svc.state
                .entry()
                .is_some_and(|(w, _)| w.elapsed() > svc.state.ttl())
        });
        fs::write(&slow, "").unwrap();
        let readers: Vec<_> = (0..8)
            .map(|_| {
                let svc = svc.clone();
                std::thread::spawn(move || svc.usage().unwrap())
            })
            .collect();
        for reader in readers {
            assert!(reader.join().unwrap().stale);
        }
        wait_for("background refresh", || {
            bg_idle(&svc)
                && svc
                    .state
                    .entry()
                    .is_some_and(|(_, u)| u.fetched_at != first.fetched_at)
        });
        assert_eq!(calls(), 4, "two launcher calls per refresh, one refresh");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn prewarm_fills_the_cache_once() {
        let dir = fixture();
        let (_slow, calls) = counting_launcher(&dir);
        let svc = service(&dir);
        svc.prewarm();
        svc.prewarm();
        wait_for("prewarm", || svc.state.entry().is_some());
        let first = svc.usage().unwrap();
        assert!(!first.stale);
        assert_eq!(
            calls(),
            2,
            "the first read after prewarm adds no launcher calls"
        );
        svc.prewarm();
        assert_eq!(svc.usage().unwrap(), first);
        assert_eq!(calls(), 2, "prewarm runs once");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn force_waits_for_fresh_data_even_when_stale() {
        let dir = fixture();
        let (slow, calls) = counting_launcher(&dir);
        let svc = service(&dir).with_cache_ttl(Duration::from_millis(50));
        let first = svc.usage().unwrap();
        wait_for("ttl expiry", || {
            svc.state
                .entry()
                .is_some_and(|(w, _)| w.elapsed() > svc.state.ttl())
        });
        fs::write(&slow, "").unwrap();
        assert!(svc.usage().unwrap().stale);
        svc.set_cache_ttl(CACHE_TTL);
        let begun = Instant::now();
        let forced = svc.usage_with(true).unwrap();
        assert!(
            begun.elapsed() >= Duration::from_millis(900),
            "force waits for the fetch"
        );
        assert!(!forced.stale);
        assert_ne!(forced.fetched_at, first.fetched_at);
        wait_for("background idle", || bg_idle(&svc));
        assert_eq!(
            calls(),
            4,
            "the forced read and the background refresh share one fetch"
        );
        fs::remove_dir_all(dir).unwrap();
    }

    /// The spawn-failure path relies on dropping the unspawned closure (and its guard) clearing
    /// the single-flight flag; a panicking refresh thread must clear it the same way.
    #[test]
    fn single_flight_flag_clears_when_the_guard_drops_even_by_panic() {
        let dir = fixture();
        let svc = service(&dir);
        svc.state.bg_running.store(true, Ordering::Release);
        drop(BgGuard(svc.state.clone()));
        assert!(
            bg_idle(&svc),
            "dropping an unspawned closure's guard frees the flag"
        );

        svc.state.bg_running.store(true, Ordering::Release);
        let guard = BgGuard(svc.state.clone());
        let joined = std::thread::spawn(move || {
            let _guard = guard;
            panic!("refresh worker died");
        })
        .join();
        assert!(joined.is_err());
        assert!(bg_idle(&svc), "a panicking worker frees the flag");
        // And a new refresh can start afterwards.
        svc.revalidate();
        wait_for("refresh after panic", || {
            bg_idle(&svc) && svc.state.entry().is_some()
        });
        fs::remove_dir_all(dir).unwrap();
    }

    /// A stale read never blocks on, and never double-starts, a refresh while one is in flight.
    #[test]
    fn stale_read_while_refresh_in_flight_starts_no_second_refresh() {
        let dir = fixture();
        let (slow, calls) = counting_launcher(&dir);
        let svc = service(&dir).with_cache_ttl(Duration::from_millis(30));
        svc.usage().unwrap();
        let base = calls();
        wait_for("ttl expiry", || {
            svc.state
                .entry()
                .is_some_and(|(w, _)| w.elapsed() > svc.state.ttl())
        });
        fs::write(&slow, "").unwrap();
        for _ in 0..5 {
            assert!(svc.usage().unwrap().stale);
        }
        wait_for("refresh done", || bg_idle(&svc));
        assert_eq!(
            calls() - base,
            2,
            "one refresh = one launcher + one reader call"
        );
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn cold_read_blocks_and_connect_clears_back_to_cold() {
        let dir = fixture();
        let (slow, calls) = counting_launcher(&dir);
        fs::write(&slow, "").unwrap();
        let svc = service(&dir);
        let begun = Instant::now();
        let usage = svc.usage().unwrap();
        assert!(
            begun.elapsed() >= Duration::from_millis(900),
            "cold read blocks"
        );
        assert!(!usage.stale);
        assert_eq!(usage.account["accounts"].as_array().unwrap().len(), 3);
        assert_eq!(calls(), 2);
        *svc.state.cache.lock().unwrap() = None;
        assert!(!svc.usage().unwrap().stale);
        assert_eq!(calls(), 4);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn usage_payload_shape_and_sixty_second_cache() {
        let dir = fixture();
        let svc = service(&dir);
        let usage = svc.usage().unwrap();
        assert_eq!(usage.account["provider"], "openai-codex");
        assert_eq!(usage.account["details"], json!([]));
        assert_eq!(usage.account["accounts"][0]["provider"], "anthropic");
        assert_eq!(usage.account["accounts"][1]["provider"], "openai-codex");
        assert_eq!(usage.local["periodBasis"], "session_started_at");
        assert_eq!(usage.providers.len(), 4);
        assert_eq!(usage.providers[0].id, "openai-codex");
        assert_eq!(usage.providers[0].label, "OpenAI Codex");
        assert!(usage.fetched_at.ends_with('Z'));
        assert_eq!(usage.fetched_at.len(), 24);
        // A refresh would lose the provider details after the launcher disappears.
        fs::remove_file(hermes_launcher(&dir)).unwrap();
        assert_eq!(svc.usage().unwrap(), usage);
        assert_eq!(svc.usage_with(false).unwrap(), usage);
        assert!(!usage.stale);
        // The wire shape is camelCase with exactly these five keys.
        let wire = serde_json::to_value(&usage).unwrap();
        let mut keys: Vec<_> = wire.as_object().unwrap().keys().cloned().collect();
        keys.sort();
        assert_eq!(
            keys,
            ["account", "fetchedAt", "local", "providers", "stale"]
        );
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn forced_usage_bypasses_the_sixty_second_cache() {
        let dir = fixture();
        let launcher = hermes_launcher(&dir);
        let count = dir.join("calls");
        fs::write(
            &launcher,
            format!(
                "#!/bin/sh\necho x >> '{}'\nprintf '%s\\n' '{{\"windows\":[]}}'\n",
                count.display()
            ),
        )
        .unwrap();
        let svc = service(&dir);
        let calls = || fs::read_to_string(&count).map_or(0, |t| t.lines().count());
        svc.usage().unwrap();
        let first = calls();
        assert_eq!(first, 2, "one `hermes usage` per provider");
        svc.usage().unwrap();
        svc.usage_with(false).unwrap();
        assert_eq!(calls(), first, "plain polls inside 60 s hit the cache");
        svc.usage_with(true).unwrap();
        assert_eq!(
            calls(),
            2 * first,
            "force re-reads even inside the cache window"
        );
        svc.usage().unwrap();
        assert_eq!(calls(), 2 * first, "a forced read refreshes the cache");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn unavailable_sources_degrade_to_documented_placeholders() {
        let dir = scratch("usage-missing");
        // The PATH fallback is pointed at a missing file: the real `hermes` must never run here.
        let svc = service(&dir).with_fallback_hermes(dir.join("no-such-hermes"));
        let usage = svc.usage().unwrap();
        assert_eq!(usage.local["available"], false);
        assert_eq!(
            usage.local["unavailableReason"],
            "Local usage database is missing, busy, unreadable, or has an unsupported schema."
        );
        assert_eq!(
            usage.account["accounts"],
            json!([
                {"provider": "anthropic", "windows": [], "plan": null, "unavailable_reason": "Not connected"},
                {"provider": "openai-codex", "windows": [], "plan": null, "unavailable_reason": "Not connected"},
                {"provider": "antigravity", "windows": [], "plan": null, "unavailable_reason": "Not connected"}
            ])
        );
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn antigravity_usage_maps_buckets_and_orders_five_hour_first() {
        let dir = fixture();
        let agy = fake_agy(
            &dir,
            r#"#!/bin/sh
printf '%s\n' '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.878,"reset_time":"2026-12-23T01:35:17Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.514,"reset_time":"2026-12-16T06:35:17Z"},{"id":"gemini-day","name":"Daily Limit","window":"daily","remaining_fraction":0.2,"reset_time":"2026-12-17T00:00:00Z"}]}]}}}'
"#,
        );
        let usage = service(&dir).with_agy_program(agy).usage().unwrap();
        let accounts = usage.account["accounts"].as_array().unwrap();
        assert_eq!(accounts.len(), 3);
        let ag = &accounts[2];
        assert_eq!(ag["provider"], "antigravity");
        assert!(ag["plan"].is_null());
        assert!(ag.get("unavailable_reason").is_none());
        let windows = ag["windows"].as_array().unwrap();
        assert_eq!(windows.len(), 3);
        assert_eq!(windows[0]["label"], "Current session");
        assert_eq!(windows[0]["detail"], "Gemini Models");
        assert_eq!(windows[0]["resets_at"], "2026-12-16T06:35:17Z");
        assert!((windows[0]["used_percent"].as_f64().unwrap() - 48.6).abs() < 1e-9);
        assert_eq!(windows[1]["label"], "Current week");
        assert!((windows[1]["used_percent"].as_f64().unwrap() - 12.2).abs() < 1e-9);
        assert_eq!(windows[2]["label"], "Daily Limit");
        assert!((windows[2]["used_percent"].as_f64().unwrap() - 80.0).abs() < 1e-9);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn antigravity_failures_degrade_to_not_connected() {
        let cases = [
            None,
            Some("#!/bin/sh\nprintf 'not json\\n'\n"),
            Some("#!/bin/sh\nprintf '%s\\n' '{\"status\":\"FAILURE\"}'\n"),
            Some("#!/bin/sh\nexit 1\n"),
        ];
        for (i, body) in cases.into_iter().enumerate() {
            let dir = fixture();
            let program = match body {
                Some(body) => fake_agy(&dir, body),
                None => dir.join("missing-agy"),
            };
            let usage = service(&dir).with_agy_program(program).usage().unwrap();
            let ag = &usage.account["accounts"][2];
            assert_eq!(
                ag,
                &json!({"provider": "antigravity", "windows": [], "plan": null,
                        "unavailable_reason": "Not connected"}),
                "case {i}"
            );
            fs::remove_dir_all(dir).unwrap();
        }
    }

    #[test]
    fn account_worker_failure_retains_the_account_placeholder() {
        assert_eq!(
            account_or_unavailable(Err(Box::new("account worker failed"))),
            json!({"provider": null, "source": null, "title": "Account limits", "plan": null,
                   "windows": [], "details": [],
                   "unavailable_reason": "Hermes account usage is unavailable. Check sign-in and refresh."})
        );
    }

    #[test]
    fn connect_uses_the_allow_listed_argv_and_never_the_real_konsole() {
        let dir = scratch("connect");
        let program = dir.join("fake-konsole");
        let log = dir.join("argv");
        fs::write(
            &program,
            format!("#!/bin/sh\nprintf '%s\\n' \"$@\" > {}\n", log.display()),
        )
        .unwrap();
        fs::set_permissions(&program, fs::Permissions::from_mode(0o700)).unwrap();
        let svc = AiUsageService::new(dir.clone(), dir.clone()).with_connect_program(program);
        let result = svc.connect(AiProvider::OpenaiCodex);
        assert!(result.launched);
        assert_eq!(result.provider, Some(AiProvider::OpenaiCodex));
        let deadline = Instant::now() + Duration::from_secs(3);
        while !log.exists() {
            assert!(Instant::now() < deadline, "fake terminal never ran");
            std::thread::sleep(Duration::from_millis(10));
        }
        std::thread::sleep(Duration::from_millis(50));
        let argv: Vec<String> = fs::read_to_string(&log)
            .unwrap()
            .lines()
            .map(String::from)
            .collect();
        assert_eq!(argv, AiProvider::OpenaiCodex.auth_args());
        // A missing terminal is a reported failure, not a panic.
        let missing = AiUsageService::new(dir.clone(), dir.clone())
            .with_connect_program(dir.join("does-not-exist"))
            .connect(AiProvider::Nous);
        assert!(!missing.launched);
        assert!(missing.error.is_some());
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn provider_allow_list_and_argv() {
        for bad in [";sh", "untrusted-provider", "OpenAI-Codex", ""] {
            assert!(
                serde_json::from_value::<AiProvider>(json!(bad)).is_err(),
                "{bad}"
            );
        }
        assert_eq!(
            AiProvider::OpenaiCodex.auth_args(),
            [
                "--separate",
                "-e",
                "hermes",
                "auth",
                "add",
                "openai-codex",
                "--type",
                "oauth",
                "--browser"
            ]
        );
        assert!(!AiProvider::Anthropic
            .auth_args()
            .contains(&"--browser".into()));
        for p in AiProvider::ALL {
            let round: AiProvider = serde_json::from_value(json!(p.id())).unwrap();
            assert_eq!(round, p);
            assert_eq!(serde_json::to_value(p).unwrap(), json!(p.id()));
        }
    }
}
