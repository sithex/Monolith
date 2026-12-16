use super::*;
use crate::services::scratch;
use rusqlite::{named_params, params};
use std::fs;

struct Fixture {
    home: PathBuf,
    conn: Connection,
    now: f64,
}

impl Fixture {
    fn new() -> Self {
        let home = scratch("ai-local");
        let conn = Connection::open(home.join("state.db")).unwrap();
        let fields = FIELDS.map(|(field, _)| format!("{field} REAL")).join(", ");
        conn.execute_batch(&format!("CREATE TABLE sessions (id TEXT, model TEXT, billing_provider TEXT,
            started_at REAL, ended_at REAL, last_activity_at REAL, cwd TEXT, title TEXT, {fields});
            CREATE TABLE session_model_usage (session_id TEXT, model TEXT, billing_provider TEXT, {fields})")).unwrap();
        Self {
            home,
            conn,
            now: at("2026-11-02T15:00:00", &TimeZone::UTC),
        }
    }

    fn add(&self, id: &str, cost: Option<f64>, changes: &str) {
        self.conn.execute("INSERT INTO sessions (id, model, billing_provider, started_at, ended_at,
            last_activity_at, cwd, title, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens,
            reasoning_tokens, api_call_count, estimated_cost_usd, actual_cost_usd)
            VALUES (?1, 'gpt-6.1-sol', 'openai-codex', ?2, NULL, ?2-30, '/private/project', 'Session title',
                    100, 20, 90, 0, 5, 1, ?3, NULL)", params![id, self.now, cost]).unwrap();
        if !changes.is_empty() {
            let query = format!("UPDATE sessions SET {changes} WHERE id=:id");
            let mut stmt = self.conn.prepare(&query).unwrap();
            if stmt.parameter_index(":now").unwrap().is_some() {
                stmt.execute(named_params! {":id": id, ":now": self.now})
                    .unwrap();
            } else {
                stmt.execute(named_params! {":id": id}).unwrap();
            }
        }
    }

    fn path(&self) -> PathBuf {
        self.home.join("state.db")
    }

    fn read(&self) -> Value {
        read(&self.path(), &TimeZone::UTC, || self.now, deadline()).unwrap()
    }

    fn dashboard(&self) -> Value {
        self.read()["dashboard"].clone()
    }

    fn insights(&self) -> Value {
        self.read()["insights"]["periods"].clone()
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.home).unwrap();
    }
}

fn at(date: &str, tz: &TimeZone) -> f64 {
    date.parse::<jiff::civil::DateTime>()
        .unwrap()
        .to_zoned(tz.clone())
        .unwrap()
        .timestamp()
        .as_second() as f64
}

fn deadline() -> Instant {
    Instant::now() + Duration::from_secs(30)
}

#[test]
fn hours_days_and_provider_split_are_session_start_cohorts() {
    let f = Fixture::new();
    f.add("s", Some(10.0), "");
    f.add(
        "claude",
        Some(5.0),
        "model='claude-opus-4-6', billing_provider='anthropic'",
    );
    let d = f.dashboard();
    let hours = d["hours"].as_array().unwrap();
    assert_eq!(hours.len(), 24);
    assert_eq!(d["days"].as_array().unwrap().len(), 91);
    assert_eq!(d["periodBasis"], BASIS);
    let p = &d["periods"]["today"];
    assert_eq!(p["estimatedCostUsd"], 15.0);
    assert_eq!(p["byProvider"]["claude"]["costUsd"], 5.0);
    assert_eq!(p["byProvider"]["codex"]["costUsd"], 10.0);
    assert_eq!(
        hours
            .iter()
            .filter_map(|h| h["estimatedCostUsd"].as_f64())
            .sum::<f64>(),
        15.0
    );
    assert!(d["note"].as_str().unwrap().contains("not per-call"));
}

#[test]
fn cache_read_is_a_breakdown_not_extra_tokens() {
    let f = Fixture::new();
    f.add("s", Some(10.0), "");
    let d = f.dashboard();
    let p = &d["periods"]["today"];
    assert_eq!(p["totalTokens"], 120.0);
    assert_eq!(p["cacheReadShare"], 90.0 / 190.0);
}

#[test]
fn unknown_cost_remains_null_and_partial() {
    let f = Fixture::new();
    f.add("s", None, "");
    let d = f.dashboard();
    let p = &d["periods"]["today"];
    assert!(p["estimatedCostUsd"].is_null());
    assert_eq!(p["partialCost"], true);
    f.add("known", Some(3.0), "");
    let d = f.dashboard();
    assert_eq!(d["periods"]["today"]["estimatedCostUsd"], 3.0);
    assert_eq!(d["periods"]["today"]["partialCost"], true);
}

#[test]
fn detailed_model_attribution_replaces_session_model_rows() {
    let f = Fixture::new();
    f.add("s", Some(99.0), "");
    f.conn.execute_batch("INSERT INTO session_model_usage (session_id, model, billing_provider,
        input_tokens, output_tokens, estimated_cost_usd) VALUES ('s','claude-sonnet','anthropic',10,5,2)").unwrap();
    let result = f.read();
    let p = &result["dashboard"]["periods"]["today"];
    assert_eq!(p["estimatedCostUsd"], 2.0);
    assert_eq!(p["models"][0]["name"], "claude-sonnet");
    assert_eq!(p["byProvider"]["claude"]["costUsd"], 2.0);
    assert_eq!(result["models"][0]["estimatedCostUsd"], 2.0);
    assert_eq!(result["totals"]["estimatedCostUsd"], 99.0);
    assert_eq!(result["insights"]["periods"]["today"]["costUsd"], 99.0);
}

#[test]
fn recency_fences_orphans_ended_and_future_sessions() {
    let f = Fixture::new();
    f.add("active", Some(10.0), "");
    f.add("orphan", Some(10.0), "last_activity_at=:now-181");
    f.add("ended", Some(10.0), "ended_at=:now-1");
    f.add("future", Some(10.0), "last_activity_at=:now+1");
    let d = f.dashboard();
    let ids: Vec<_> = d["active"]
        .as_array()
        .unwrap()
        .iter()
        .map(|s| s["sessionId"].as_str().unwrap())
        .collect();
    assert_eq!(ids, ["active"]);
}

#[test]
fn long_lived_recent_session_is_active_but_outside_spend_cohort() {
    let f = Fixture::new();
    f.add("s", Some(10.0), "started_at=started_at-120*86400");
    let d = f.dashboard();
    assert_eq!(d["active"].as_array().unwrap().len(), 1);
    assert!(d["activity"]["estimatedCostUsd"].is_null());
}

#[test]
fn project_is_cwd_basename_then_title_never_full_path() {
    let f = Fixture::new();
    f.add("s", Some(10.0), "");
    f.add("title", Some(10.0), "cwd=NULL");
    let d = f.dashboard();
    let projects: Vec<_> = d["periods"]["today"]["projects"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| p["name"].as_str().unwrap())
        .collect();
    assert_eq!(projects, ["Session title", "project"]);
    assert!(!d.to_string().contains("/private"));
    assert_eq!(d["projectBasis"], "cwd_basename_then_title");
}

#[test]
fn periods_streak_busiest_and_91_day_cutoff() {
    let f = Fixture::new();
    f.add("today", Some(2.0), "");
    f.add("yesterday", Some(9.0), "started_at=started_at-86400");
    f.add("week", Some(4.0), "started_at=started_at-6*86400");
    f.add("month", Some(5.0), "started_at=started_at-29*86400");
    f.add("old", Some(1.0), "started_at=started_at-90*86400");
    f.add("outside", Some(100.0), "started_at=started_at-91*86400");
    let d = f.dashboard();
    assert_eq!(d["activity"]["streak"], 2);
    assert_eq!(d["activity"]["activeDays"], 5);
    assert_eq!(d["activity"]["estimatedCostUsd"], 21.0);
    assert_eq!(d["activity"]["busiestDay"]["costUsd"], 9.0);
    assert_eq!(d["periods"]["week"]["estimatedCostUsd"], 15.0);
    assert_eq!(d["periods"]["month"]["estimatedCostUsd"], 20.0);
}

#[test]
fn empty_database_never_invents_a_price() {
    let d = Fixture::new().dashboard();
    assert!(d["periods"]["today"]["estimatedCostUsd"].is_null());
    assert_eq!(d["activity"]["activeDays"], 0);
    assert!(d["activity"]["busiestDay"].is_null());
    assert_eq!(d["active"], json!([]));
}

#[test]
fn read_only_full_projection_preserves_legacy_totals() {
    let f = Fixture::new();
    f.add("s", Some(10.0), "");
    let before = fs::read(f.path()).unwrap();
    let result = f.read();
    assert_eq!(result["available"], true);
    assert_eq!(result["totals"]["estimatedCostUsd"], 10.0);
    assert_eq!(result["models"][0]["estimatedCostUsd"], 10.0);
    assert_eq!(
        result["dashboard"]["periods"]["today"]["estimatedCostUsd"],
        10.0
    );
    assert_eq!(before, fs::read(f.path()).unwrap());
    assert_eq!(result["insights"]["periods"]["today"]["costUsd"], 10.0);
    assert!(!f.home.join("state.db-wal").exists());
    assert!(!f.home.join("state.db-shm").exists());
}

#[test]
fn insights_per_session_cost_ignores_empty_and_included_sessions() {
    let f = Fixture::new();
    f.add("a", Some(2.0), "");
    f.add("b", Some(6.0), "title='Big one'");
    f.add("c", Some(4.0), "");
    f.add("empty", Some(0.0), "api_call_count=0");
    f.add("codex", Some(0.0), "");
    let insights = f.insights();
    let p = &insights["today"];
    assert_eq!(p["sessions"], 5);
    assert_eq!(p["usedSessions"], 4);
    assert_eq!(p["emptySessions"], 1);
    assert_eq!(p["pricedSessions"], 3);
    assert_eq!(p["unpricedSessions"], 1);
    assert_eq!(p["avgCostUsd"], 4.0);
    assert_eq!(p["medianCostUsd"], 4.0);
    assert_eq!(p["maxCostUsd"], 6.0);
    assert_eq!(p["topSessions"][0]["title"], "Big one");
    assert_eq!(p["costPerCallUsd"], 4.0);
}

#[test]
fn insights_cache_rate_uses_whole_prompt() {
    let f = Fixture::new();
    f.add("s", Some(10.0), "cache_write_tokens=10");
    let insights = f.insights();
    let p = &insights["today"];
    assert_eq!(p["promptTokens"], 200.0);
    assert_eq!(p["cacheHitRate"], 90.0 / 200.0);
}

#[test]
fn insights_duration_uses_last_activity_and_periods_nest() {
    let f = Fixture::new();
    f.add("now", Some(10.0), "last_activity_at=:now");
    f.add(
        "old",
        Some(10.0),
        "started_at=:now-5*86400, last_activity_at=:now-5*86400+600",
    );
    let p = f.insights();
    assert_eq!(p["today"]["sessions"], 1);
    assert_eq!(p["week"]["sessions"], 2);
    assert_eq!(p["week"]["totalDurationS"], 600.0);
}

#[test]
fn insights_empty_database_has_no_invented_numbers() {
    let insights = Fixture::new().insights();
    let p = &insights["month"];
    assert_eq!(p["sessions"], 0);
    for key in [
        "costUsd",
        "avgCostUsd",
        "medianCostUsd",
        "cacheHitRate",
        "avgDurationS",
        "costPerCallUsd",
    ] {
        assert!(p[key].is_null(), "{key}");
    }
    assert_eq!(p["topSessions"], json!([]));
}

#[test]
fn missing_database_is_unavailable_without_creating_it() {
    let f = Fixture::new();
    let missing = f.home.join("missing/state.db");
    let err = read(&missing, &TimeZone::UTC, || f.now, deadline()).unwrap_err();
    assert_eq!(
        unavailable(err),
        json!({"available":false,"periodDays":30,"periodBasis":BASIS,
        "totals":null,"models":[],"unavailableReason":"Local usage database is missing, busy, unreadable, or has an unsupported schema."})
    );
    assert!(!missing.parent().unwrap().exists());
}

#[test]
fn dst_days_have_real_23_and_25_hour_buckets() {
    let f = Fixture::new();
    let tz = TimeZone::get("America/New_York").unwrap();
    for (date, count) in [("2026-03-08T15:00:00", 23), ("2026-11-01T15:00:00", 25)] {
        let result = read(&f.path(), &tz, || at(date, &tz), deadline()).unwrap();
        assert_eq!(
            result["dashboard"]["hours"].as_array().unwrap().len(),
            count
        );
    }
}

#[test]
fn missing_optional_columns_and_model_table_keep_legacy_rows() {
    let f = Fixture::new();
    f.add(
        "s",
        Some(10.0),
        "cwd=NULL, title=NULL, last_activity_at=NULL, ended_at=NULL",
    );
    f.conn
        .execute_batch(
            "DROP TABLE session_model_usage; ALTER TABLE sessions DROP COLUMN cwd;
        ALTER TABLE sessions DROP COLUMN title; ALTER TABLE sessions DROP COLUMN last_activity_at;
        ALTER TABLE sessions DROP COLUMN ended_at",
        )
        .unwrap();
    let result = f.read();
    assert_eq!(result["models"][0]["model"], "gpt-6.1-sol");
    assert_eq!(
        result["dashboard"]["periods"]["today"]["projects"][0]["name"],
        "Unknown project"
    );
    assert_eq!(
        result["insights"]["periods"]["today"]["topSessions"][0]["source"],
        "unknown"
    );
}

#[test]
fn profile_override_and_tilde_follow_the_hermes_profile() {
    let f = Fixture::new();
    let default = f.home.join(".hermes");
    fs::create_dir(&default).unwrap();
    std::os::unix::fs::symlink(&f.home, default.join("linked profile")).unwrap();
    assert_eq!(
        database_path(Some(OsStr::new("")), &f.home).unwrap(),
        default.join("state.db")
    );
    assert_eq!(
        database_path(Some(OsStr::new("~/.hermes/linked profile")), &f.home).unwrap(),
        f.path()
    );
    assert_eq!(
        database_path(Some(f.home.as_os_str()), &default).unwrap(),
        f.path()
    );
}

#[test]
fn insights_include_optional_status_counts_and_keep_source_ties_stable() {
    let f = Fixture::new();
    f.conn
        .execute_batch(
            "ALTER TABLE sessions ADD COLUMN source TEXT;
        ALTER TABLE sessions ADD COLUMN cost_status TEXT;
        ALTER TABLE sessions ADD COLUMN parent_session_id TEXT;
        ALTER TABLE sessions ADD COLUMN message_count INTEGER;
        ALTER TABLE sessions ADD COLUMN tool_call_count INTEGER",
        )
        .unwrap();
    f.add(
        "included",
        Some(0.0),
        "cost_status='included', source='zeta', message_count=3, tool_call_count=2",
    );
    f.add(
        "unpriced",
        None,
        "source='alpha', parent_session_id='', message_count=4",
    );
    let insights = f.insights();
    let p = &insights["today"];
    assert_eq!(p["includedSessions"], 1);
    assert_eq!(p["unpricedSessions"], 1);
    assert_eq!(p["subagentSessions"], 1);
    assert_eq!(p["messages"], 7);
    assert_eq!(p["toolCalls"], 2);
    assert_eq!(
        p["sources"],
        json!([
            {"name": "zeta", "sessions": 1, "costUsd": null},
            {"name": "alpha", "sessions": 1, "costUsd": null},
        ])
    );
}

#[test]
fn expired_poll_and_oversized_payload_keep_the_generic_fallback() {
    let f = Fixture::new();
    let expected = json!({"available":false,"periodDays":30,"periodBasis":BASIS,"totals":null,
        "models":[],"unavailableReason":"Local usage could not be read."});
    assert_eq!(read_bounded(f.home.clone(), None, Duration::ZERO), expected);
    f.add(
        "big",
        Some(1.0),
        "model=replace(hex(zeroblob(70000)), '00', '🎛')",
    );
    let err = read(&f.path(), &TimeZone::UTC, || f.now, deadline()).unwrap_err();
    assert_eq!(unavailable(err), expected);
}

#[test]
fn unsupported_schema_returns_database_fallback() {
    let f = Fixture::new();
    f.conn
        .execute_batch("ALTER TABLE sessions DROP COLUMN input_tokens")
        .unwrap();
    assert!(matches!(
        read(&f.path(), &TimeZone::UTC, || f.now, deadline()),
        Err(Unavailable::Database)
    ));
}

#[test]
#[ignore = "manual read-only JSON comparison; requires an explicit database path"]
fn print_local_usage_json() {
    let path = PathBuf::from(std::env::var_os("MONOLITH_AI_USAGE_DB").unwrap());
    let fixed_now = std::env::var("MONOLITH_AI_USAGE_NOW")
        .ok()
        .map(|s| s.parse::<f64>().unwrap());
    let value = read(
        &path,
        &TimeZone::system(),
        || fixed_now.unwrap_or_else(unix_now),
        deadline(),
    )
    .unwrap_or_else(unavailable);
    println!("LOCAL_JSON={value}");
}

#[test]
fn mixed_numeric_sums_match_python_transition_to_float() {
    let nums = [
        Some(Number::Int(1_i128 << 44)),
        Some(Number::Real(0.001)),
        Some(Number::Real(0.001)),
    ];
    assert_eq!(total(nums).unwrap().real(), (1_u64 << 44) as f64);
    let nums = [
        Some(Number::Real((1_u64 << 44) as f64)),
        Some(Number::Real(0.001)),
        Some(Number::Real(0.001)),
    ];
    assert_eq!(total(nums).unwrap().real(), (1_u64 << 44) as f64 + 0.004);
}

#[test]
fn nonfinite_projection_preserves_the_generic_fallback() {
    let f = Fixture::new();
    for id in ["a", "b"] {
        f.add(id, Some(1e308), "started_at=started_at-45*86400");
    }
    assert!(matches!(
        read(&f.path(), &TimeZone::UTC, || f.now, deadline()),
        Err(Unavailable::Read)
    ));
}

#[test]
fn rolling_totals_include_the_exact_thirty_day_boundary() {
    let f = Fixture::new();
    f.add("inside", Some(2.0), "started_at=:now-30*86400+1");
    f.add("boundary", Some(3.0), "started_at=:now-30*86400");
    f.add("outside", Some(100.0), "started_at=:now-30*86400-1");

    let result = f.read();
    for totals in [&result["totals"], &result["models"][0]] {
        assert_eq!(totals["sessions"], 2);
        assert_eq!(totals["estimatedCostUsd"], 5.0);
    }
}

#[test]
fn insight_sources_with_equal_cost_sort_by_descending_session_count() {
    let f = Fixture::new();
    f.conn
        .execute_batch("ALTER TABLE sessions ADD COLUMN source TEXT")
        .unwrap();
    f.add("fewer", Some(6.0), "source='fewer'");
    f.add("more-a", Some(2.0), "source='more'");
    f.add("more-b", Some(4.0), "source='more'");

    assert_eq!(
        f.insights()["today"]["sources"],
        json!([
            {"name": "more", "sessions": 2, "costUsd": 6.0},
            {"name": "fewer", "sessions": 1, "costUsd": 6.0},
        ])
    );
}

#[test]
fn insight_sources_keep_the_highest_eight_by_cost() {
    let f = Fixture::new();
    f.conn
        .execute_batch("ALTER TABLE sessions ADD COLUMN source TEXT")
        .unwrap();
    for rank in 1..=9 {
        let name = format!("source-{rank}");
        f.add(&name, Some(f64::from(rank)), &format!("source='{name}'"));
    }

    let insights = f.insights();
    let sources = insights["today"]["sources"].as_array().unwrap();
    let names: Vec<_> = sources
        .iter()
        .map(|source| source["name"].as_str().unwrap())
        .collect();
    assert_eq!(
        names,
        [
            "source-9", "source-8", "source-7", "source-6", "source-5", "source-4", "source-3",
            "source-2"
        ]
    );
}

#[test]
fn dashboard_rounds_submicrosecond_session_start_into_the_next_day() {
    let f = Fixture::new();
    // Python datetime rounds this final fractional microsecond up to midnight.
    f.add(
        "near midnight",
        Some(2.0),
        "started_at=:now-15*3600-0.00000025",
    );

    assert_eq!(f.dashboard()["periods"]["today"]["sessions"], 1);
}

// ---- local.usage ----

impl Fixture {
    fn extend(&self) {
        self.conn
            .execute_batch(
                "ALTER TABLE sessions ADD COLUMN source TEXT;
                 ALTER TABLE sessions ADD COLUMN cost_status TEXT;
                 ALTER TABLE session_model_usage ADD COLUMN cost_status TEXT",
            )
            .unwrap();
    }

    fn usage(&self) -> Value {
        self.read()["usage"].clone()
    }
}

fn rows<'a>(usage: &'a Value, key: &str) -> &'a Vec<Value> {
    usage[key].as_array().unwrap()
}

#[test]
fn usage_daily_range_edges_are_local_midnights() {
    let f = Fixture::new();
    let first = at("2026-08-05T00:00:00", &TimeZone::UTC);
    f.add("in", Some(1.0), "");
    f.add("out", Some(1.0), "");
    f.add("today", Some(1.0), "");
    f.conn
        .execute(
            "UPDATE sessions SET started_at=?2 WHERE id=?1",
            params!["in", first],
        )
        .unwrap();
    f.conn
        .execute(
            "UPDATE sessions SET started_at=?2 WHERE id=?1",
            params!["out", first - 1.0],
        )
        .unwrap();
    let u = f.usage();
    let daily = rows(&u, "daily");
    assert_eq!(u["days"].as_array().unwrap().len(), 90);
    assert_eq!(u["days"][0]["date"], "2026-08-05");
    assert_eq!(u["days"][89]["date"], "2026-11-02");
    let idx: Vec<_> = daily.iter().map(|r| r["b"].as_u64().unwrap()).collect();
    assert_eq!(idx, vec![0, 89]);
}

#[test]
fn usage_hourly_window_is_exact_rolling_24h() {
    let f = Fixture::new();
    f.add("edge", Some(1.0), "");
    f.add("before", Some(1.0), "");
    f.add("last", Some(1.0), "");
    let from = f.now - 86_400.0;
    for (id, t) in [("edge", from), ("before", from - 1.0), ("last", f.now)] {
        f.conn
            .execute(
                "UPDATE sessions SET started_at=?2 WHERE id=?1",
                params![id, t],
            )
            .unwrap();
    }
    let u = f.usage();
    let hourly = rows(&u, "hourly");
    let idx: Vec<_> = hourly.iter().map(|r| r["b"].as_u64().unwrap()).collect();
    assert_eq!(idx, vec![0, 23]);
    assert_eq!(u["hours"].as_array().unwrap().len(), 24);
    assert_eq!(u["hours"][0], from);
}

#[test]
fn usage_maps_environment_and_provider() {
    let f = Fixture::new();
    f.extend();
    for (id, source, model, billing) in [
        ("a", "tui", "claude-opus-5-5", "anthropic"),
        ("b", "gui", "gpt-6.1-sol", "openai-codex"),
        ("c", "subagent", "gemini-3", "google"),
        ("d", "cron", "mercury-3", "custom"),
    ] {
        f.add(id, Some(1.0), "");
        f.conn
            .execute(
                "UPDATE sessions SET source=?2, model=?3, billing_provider=?4 WHERE id=?1",
                params![id, source, model, billing],
            )
            .unwrap();
    }
    let u = f.usage();
    let got: Vec<(String, String)> = rows(&u, "daily")
        .iter()
        .map(|r| {
            (
                r["env"].as_str().unwrap().into(),
                r["provider"].as_str().unwrap().into(),
            )
        })
        .collect();
    for want in [
        ("cli", "claude"),
        ("desktop", "codex"),
        ("hermes", "antigravity"),
        ("hermes", "other"),
    ] {
        assert!(got.contains(&(want.0.into(), want.1.into())), "{want:?}");
    }
}

#[test]
fn usage_cache_savings_null_when_unpriced() {
    let f = Fixture::new();
    f.add(
        "opus",
        Some(1.0),
        "model='claude-opus-5-5', billing_provider='anthropic'",
    );
    f.add(
        "new",
        Some(1.0),
        "model='claude-haiku-5-5', billing_provider='anthropic'",
    );
    f.add(
        "son",
        Some(1.0),
        "model='claude-sonnet-5-5', billing_provider='anthropic'",
    );
    f.add(
        "old",
        Some(1.0),
        "model='claude-opus-4-6', billing_provider='anthropic'",
    );
    let u = f.usage();
    let by = |m: &str| {
        rows(&u, "daily")
            .iter()
            .find(|r| r["model"] == m)
            .unwrap()
            .clone()
    };
    let close = |m: &str, want: f64| {
        let got = by(m)["cacheSavingsUsd"].as_f64().unwrap();
        assert!((got - want).abs() < 1e-12, "{m}: {got} != {want}");
    };
    // 90 cache-read tokens at (input - cache read) USD per million; longer ids win.
    close("claude-opus-5-5", 90.0 * 3.8 / 1e6);
    close("claude-sonnet-5-5", 90.0 * 1.9 / 1e6);
    close("claude-opus-4-6", 90.0 * 4.5 / 1e6);
    assert!(by("claude-haiku-5-5")["cacheSavingsUsd"].is_null());
    assert_eq!(by("claude-haiku-5-5")["cacheRead"], 90);
}

#[test]
fn usage_excludes_empty_sessions_and_unpriced_cost_is_null() {
    let f = Fixture::new();
    f.extend();
    f.add("busy", Some(2.0), "cost_status='estimated'");
    f.add("empty", Some(5.0), "api_call_count=0");
    f.add(
        "incl",
        Some(0.0),
        "cost_status='included', model='gpt-6-luna'",
    );
    f.add(
        "unk",
        Some(0.0),
        "cost_status='unknown', model='mercury-3', billing_provider='custom'",
    );
    let u = f.usage();
    assert_eq!(u["emptySessions"], 1);
    assert_eq!(u["sessionCount"], 4);
    assert_eq!(rows(&u, "sessions").len(), 3);
    let daily = rows(&u, "daily");
    let find = |m: &str| daily.iter().find(|r| r["model"] == m).unwrap();
    assert_eq!(find("gpt-6.1-sol")["costUsd"], 2);
    assert_eq!(find("gpt-6.1-sol")["calls"], 1);
    assert!(find("gpt-6-luna")["costUsd"].is_null());
    assert_eq!(find("gpt-6-luna")["included"], 1);
    assert!(find("mercury-3")["costUsd"].is_null());
    assert_eq!(find("mercury-3")["included"], 0);
}

#[test]
fn usage_uses_model_detail_rows_and_works_without_optional_columns() {
    let f = Fixture::new();
    f.add("s", Some(3.0), "");
    for (m, b) in [
        ("claude-opus-5-5", "anthropic"),
        ("gpt-6.1-sol", "openai-codex"),
    ] {
        f.conn
            .execute(
                "INSERT INTO session_model_usage (session_id, model, billing_provider, input_tokens,
                 output_tokens, cache_read_tokens, cache_write_tokens, reasoning_tokens,
                 api_call_count, estimated_cost_usd) VALUES ('s', ?1, ?2, 10, 5, 0, 0, 0, 2, 1.5)",
                params![m, b],
            )
            .unwrap();
    }
    let u = f.usage();
    let daily = rows(&u, "daily");
    assert_eq!(daily.len(), 2);
    assert!(daily.iter().all(|r| r["env"] == "hermes"));
    assert_eq!(daily[0]["input"], 10);
}

#[test]
fn usage_output_is_bounded() {
    let f = Fixture::new();
    f.conn.execute_batch("BEGIN").unwrap();
    for i in 0..4000 {
        f.add(&format!("s{i}"), Some(1.0), "");
        f.conn
            .execute(
                "UPDATE sessions SET model=?2, started_at=?3, title=?4 WHERE id=?1",
                params![
                    format!("s{i}"),
                    format!("model-{i}"),
                    f.now - f64::from(i) * 1800.0,
                    "t".repeat(500)
                ],
            )
            .unwrap();
    }
    f.conn.execute_batch("COMMIT").unwrap();
    let r = f.read();
    let u = &r["usage"];
    assert_eq!(u["rowsTruncated"], true);
    assert!(rows(u, "daily").len() <= 3000);
    assert!(rows(u, "hourly").len() <= 3000);
    assert!(rows(u, "sessions").len() <= 500);
    assert_eq!(u["sessionsTruncated"], true);
    assert!(rows(u, "sessions")[0]["title"].as_str().unwrap().len() <= 80);
    assert!(python_json_len(&r) < OUTPUT_LIMIT);
}

#[test]
fn usage_non_utc_dst_day_boundaries() {
    // 2026-11-01 is US fall-back (25-hour local day) in America/New_York.
    let tz = TimeZone::get("America/New_York").unwrap();
    let f = Fixture::new();
    let now = at("2026-11-02T12:00:00", &tz);
    let fall_back_start = at("2026-11-01T00:00:00", &tz);
    let oct_31_last = fall_back_start - 1.0;
    f.add("nov1", Some(1.0), "");
    f.add("oct31", Some(1.0), "");
    f.conn
        .execute(
            "UPDATE sessions SET started_at=?2 WHERE id=?1",
            params!["nov1", fall_back_start],
        )
        .unwrap();
    f.conn
        .execute(
            "UPDATE sessions SET started_at=?2 WHERE id=?1",
            params!["oct31", oct_31_last],
        )
        .unwrap();
    let u = read(&f.path(), &tz, || now, deadline()).unwrap()["usage"].clone();
    let days = u["days"].as_array().unwrap();
    assert_eq!(days[88]["date"], "2026-11-01");
    assert_eq!(days[89]["date"], "2026-11-02");
    assert_eq!(
        days[89]["startS"].as_f64().unwrap() - days[88]["startS"].as_f64().unwrap(),
        90_000.0
    );
    let daily = rows(&u, "daily");
    let mut b_idx: Vec<_> = daily.iter().map(|r| r["b"].as_u64().unwrap()).collect();
    b_idx.sort();
    assert_eq!(b_idx, vec![87, 88]);
}

#[test]
fn usage_multi_model_session_counts_once_across_rows() {
    // `sessions` is distinct (carried by a session's first model row), so sums never inflate;
    // `modelSessions` keeps the per-model count for the model rows.
    let f = Fixture::new();
    f.add("s", Some(3.0), "");
    for (m, b) in [
        ("claude-opus-5-5", "anthropic"),
        ("gpt-6.1-sol", "openai-codex"),
    ] {
        f.conn
            .execute(
                "INSERT INTO session_model_usage (session_id, model, billing_provider, input_tokens,
                 output_tokens, cache_read_tokens, cache_write_tokens, reasoning_tokens,
                 api_call_count, estimated_cost_usd) VALUES ('s', ?1, ?2, 10, 5, 0, 0, 0, 2, 1.5)",
                params![m, b],
            )
            .unwrap();
    }
    let u = f.usage();
    let sum_sessions: u64 = rows(&u, "daily")
        .iter()
        .map(|r| r["sessions"].as_u64().unwrap())
        .sum();
    assert_eq!(
        sum_sessions, 1,
        "1 real session must not sum to {sum_sessions} sessions across daily rows"
    );
}

#[test]
#[ignore = "manual read-only sample; requires MONOLITH_AI_USAGE_DB"]
fn print_usage_sample() {
    let path = PathBuf::from(std::env::var_os("MONOLITH_AI_USAGE_DB").unwrap());
    let v = read(&path, &TimeZone::system(), unix_now, deadline()).unwrap_or_else(unavailable);
    println!("USAGE_BYTES={}", python_json_len(&v["usage"]));
    println!("TOTAL_BYTES={}", python_json_len(&v));
    println!("USAGE_JSON={}", v["usage"]);
}

fn add_usage(f: &Fixture, model: &str, billing: &str, cost: Option<f64>) {
    f.conn
        .execute(
            "INSERT INTO session_model_usage (session_id, model, billing_provider, input_tokens,
             output_tokens, cache_read_tokens, cache_write_tokens, reasoning_tokens,
             api_call_count, estimated_cost_usd) VALUES ('s', ?1, ?2, 10, 5, 0, 0, 0, 2, ?3)",
            params![model, billing, cost],
        )
        .unwrap();
}

#[test]
fn usage_distinct_session_counts_per_bucket_env_provider() {
    let f = Fixture::new();
    f.add("s", Some(3.0), "");
    f.add("t", Some(3.0), "");
    // Session s: three models over two providers; priced opus + unpriced custom + codex.
    add_usage(&f, "claude-opus-5-5", "anthropic", Some(1.5));
    add_usage(&f, "claude-haiku-5-5", "anthropic", None);
    add_usage(&f, "gpt-6.1-sol", "openai-codex", None);
    let u = f.usage();
    let daily = rows(&u, "daily");
    let sum = |key: &str| daily.iter().map(|r| r[key].as_u64().unwrap()).sum::<u64>();
    // s counts once in total (its first part owns it); t has no model rows and counts once.
    assert_eq!(sum("sessions"), 2);
    assert_eq!(
        sum("priced"),
        2,
        "s is priced because one of its parts is; t is priced"
    );
    assert_eq!(sum("included"), 0);
    // Model rows keep one session per model the session used.
    assert_eq!(sum("modelSessions"), 4);
    let per_model: Vec<_> = daily
        .iter()
        .filter(|r| r["model"] == "claude-haiku-5-5")
        .map(|r| {
            (
                r["modelSessions"].as_u64().unwrap(),
                r["modelPriced"].as_u64().unwrap(),
            )
        })
        .collect();
    assert_eq!(per_model, vec![(1, 0)]);
    // The session list says whether a cost is partial (F6): s has an unpriced part, t does not.
    let sessions = u["sessions"].as_array().unwrap();
    assert_eq!(
        sessions.iter().filter(|s| s["costPartial"] == true).count(),
        1
    );
    assert!(sessions.iter().all(|s| s["included"] == false));
    // Hourly rows follow the same rule.
    let hourly: u64 = rows(&u, "hourly")
        .iter()
        .map(|r| r["sessions"].as_u64().unwrap())
        .sum();
    assert_eq!(hourly, 2);
}
