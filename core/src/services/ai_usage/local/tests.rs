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
    assert_eq!(u["days"].as_array().unwrap().len(), 91);
    assert_eq!(u["days"][0]["date"], "2026-08-04");
    assert_eq!(u["days"][90]["date"], "2026-11-02");
    let idx: Vec<_> = daily.iter().map(|r| r["b"].as_u64().unwrap()).collect();
    assert_eq!(idx, vec![0, 1, 90]);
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
        ("e", "subagent", "gemini-4-hydrogen", "antigravity"),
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
    let got: Vec<(String, String, String)> = rows(&u, "daily")
        .iter()
        .map(|r| {
            (
                r["env"].as_str().unwrap().into(),
                r["provider"].as_str().unwrap().into(),
                r["model"].as_str().unwrap().into(),
            )
        })
        .collect();
    for want in [
        ("cli", "claude", "claude-opus-5-5"),
        ("desktop", "codex", "gpt-6.1-sol"),
        ("hermes", "other", "gemini-3"),
        ("hermes", "other", "mercury-3"),
        ("hermes", "antigravity", "gemini-4-hydrogen"),
    ] {
        assert!(
            got.contains(&(want.0.into(), want.1.into(), want.2.into())),
            "{want:?} not in {got:?}"
        );
    }
    assert!(rows(&u, "daily").iter().all(|r| r["source"] == "hermes"));
    assert!(rows(&u, "sessions").iter().all(|s| s["source"] == "hermes"));
}

#[test]
fn usage_openrouter_is_its_own_provider_with_recorded_cost() {
    let f = Fixture::new();
    f.add(
        "or-claude",
        Some(7.0),
        "model='anthropic/claude-opus-5-5', billing_provider='openrouter', actual_cost_usd=1.25, cache_read_tokens=1000000",
    );
    f.add(
        "or-deepseek",
        Some(2.5),
        "model='deepseek/deepseek-chat', billing_provider='OpenRouter'",
    );
    f.add(
        "direct",
        Some(3.0),
        "model='claude-opus-5-5', billing_provider='anthropic'",
    );
    let u = f.usage();
    let daily = rows(&u, "daily");
    let by = |m: &str| daily.iter().find(|r| r["model"] == m).unwrap();
    assert_eq!(by("anthropic/claude-opus-5-5")["provider"], "openrouter");
    assert_eq!(by("deepseek/deepseek-chat")["provider"], "openrouter");
    assert_eq!(by("claude-opus-5-5")["provider"], "claude");
    // Recorded actual cost wins over Hermes's estimate; the built-in list table is never applied.
    assert_eq!(by("anthropic/claude-opus-5-5")["costUsd"], 1.25);
    assert_eq!(by("deepseek/deepseek-chat")["costUsd"], 2.5);
    // No direct-price cache savings for gateway-priced OpenRouter rows.
    assert!(by("anthropic/claude-opus-5-5")["cacheSavingsUsd"].is_null());
    assert_eq!(by("claude-opus-5-5")["costUsd"], 3);
    let today = &f.dashboard()["periods"]["today"];
    assert_eq!(today["byProvider"]["openrouter"]["tokens"], 240.0);
    assert_eq!(today["byProvider"]["claude"]["tokens"], 120.0);
}

#[test]
fn usage_openrouter_never_falls_back_to_the_price_table() {
    let f = Fixture::new();
    f.add(
        "or-unpriced",
        None,
        "model='claude-opus-5-5', billing_provider='openrouter'",
    );
    let u = f.usage();
    let row = rows(&u, "daily")
        .iter()
        .find(|r| r["model"] == "claude-opus-5-5")
        .unwrap();
    assert_eq!(row["provider"], "openrouter");
    assert!(row["costUsd"].is_null(), "no table estimate for OpenRouter");
    assert!(row["cacheSavingsUsd"].is_null());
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
                "UPDATE sessions SET model=?2, started_at=?3, title=?4, cwd=?2 WHERE id=?1",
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
    assert_eq!(u["projectRowsTruncated"], true);
    assert!(rows(u, "daily").len() <= 3000);
    assert!(rows(u, "hourly").len() <= 3000);
    assert!(rows(u, "projects").len() <= 3000);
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
    assert_eq!(days[1]["date"], "2026-11-01");
    assert_eq!(days[2]["date"], "2026-11-02");
    assert_eq!(
        days[2]["startS"].as_f64().unwrap() - days[1]["startS"].as_f64().unwrap(),
        90_000.0
    );
    let daily = rows(&u, "daily");
    let mut b_idx: Vec<_> = daily.iter().map(|r| r["b"].as_u64().unwrap()).collect();
    b_idx.sort();
    assert_eq!(b_idx, vec![0, 1]);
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
    // Project rows also carry per-model pricing coverage so partial mixed-price
    // sessions are visible on project aggregates.
    let proj_sum = |key: &str| {
        rows(&u, "projects")
            .iter()
            .map(|r| r[key].as_u64().unwrap())
            .sum::<u64>()
    };
    assert_eq!(proj_sum("modelSessions"), 4);
    assert_eq!(proj_sum("modelPriced"), 2);
    assert_eq!(proj_sum("modelIncluded"), 0);
}

#[test]
fn usage_hermes_workload_and_model_details_follow_distinct_session_owner() {
    let f = Fixture::new();
    f.conn
        .execute_batch(
            "ALTER TABLE sessions ADD COLUMN parent_session_id TEXT;
             ALTER TABLE sessions ADD COLUMN message_count INTEGER;
             ALTER TABLE sessions ADD COLUMN tool_call_count INTEGER",
        )
        .unwrap();
    f.add(
        "s",
        Some(2.0),
        "parent_session_id='parent', message_count=12, tool_call_count=4",
    );
    f.add("t", None, "message_count=0, tool_call_count=0");
    f.add("u", None, "message_count=8, tool_call_count=NULL");
    f.add("anonymous", None, "id=NULL, cwd=NULL, title=NULL");
    add_usage(&f, "claude-opus-5-5", "anthropic", Some(2.0));
    add_usage(&f, "gpt-6.1-sol", "openai-codex", None);
    f.conn
        .execute_batch(
            "UPDATE session_model_usage SET reasoning_tokens=7, cache_read_tokens=90
             WHERE model='claude-opus-5-5';
             UPDATE session_model_usage SET output_tokens=120
             WHERE model='gpt-6.1-sol'",
        )
        .unwrap();
    let u = f.usage();
    let sessions = rows(&u, "sessions");
    let s = sessions.iter().find(|r| r["id"] == "s").unwrap();
    assert_eq!(s["subagent"], true);
    assert_eq!(s["messages"], 12);
    assert_eq!(s["tools"], 4);
    assert_eq!(s["reasoning"], 7);
    assert_eq!(s["cacheSavingsUsd"], 0.000342);
    assert_eq!(
        s["models"],
        json!([
            {"model":"gpt-6.1-sol","provider":"codex","calls":2,"tokens":130,"costUsd":null},
            {"model":"claude-opus-5-5","provider":"claude","calls":2,"tokens":105,"costUsd":2},
        ])
    );
    let t = sessions.iter().find(|r| r["id"] == "t").unwrap();
    assert_eq!(t["subagent"], false);
    assert_eq!(t["messages"], 0);
    assert_eq!(t["tools"], 0);
    let partial = sessions.iter().find(|r| r["id"] == "u").unwrap();
    assert_eq!(partial["messages"], 8);
    assert_eq!(partial["tools"], Value::Null);
    assert!(sessions.iter().any(|r| r["id"].is_null()));
    for key in ["daily", "hourly", "projects", "hourlyProjects"] {
        let all = rows(&u, key);
        let sum = |field: &str| all.iter().map(|r| r[field].as_u64().unwrap()).sum::<u64>();
        assert_eq!(sum("sessions"), 4, "{key}");
        assert_eq!(sum("subagents"), 1, "{key}");
        assert_eq!(sum("messages"), 12, "{key}");
        assert_eq!(sum("tools"), 4, "{key}");
        assert_eq!(sum("workSessions"), 2, "{key}");
        let owner = all.iter().find(|r| r["subagents"] == 1).unwrap();
        assert_eq!(owner["provider"], "claude");
        assert_eq!(owner["sessions"], 1);
    }
    assert!(rows(&u, "projects").iter().any(|r| r["project"] == ""));
}

// ---- Round 2: Codex CLI & Antigravity native readers ----

impl Fixture {
    fn read_native(&self, cache: &mut NativeCache) -> Value {
        read_with_native(
            Some(&self.path()),
            &TimeZone::UTC,
            || self.now,
            deadline(),
            Some(&self.home),
            Some(cache),
        )
        .unwrap()
    }

    fn usage_native(&self, cache: &mut NativeCache) -> Value {
        self.read_native(cache)["usage"].clone()
    }
}

fn write_codex_rollout(home: &Path, date_dir: &str, name: &str, lines: &[String]) -> PathBuf {
    let dir = home.join(".codex/sessions").join(date_dir);
    fs::create_dir_all(&dir).unwrap();
    let path = dir.join(name);
    let mut body = lines.join("\n");
    if !body.is_empty() {
        body.push('\n');
    }
    fs::write(&path, body).unwrap();
    path
}

fn token_count_line(
    ts: &str,
    tot: (u64, u64, u64, u64, u64),
    last: (u64, u64, u64, u64, u64),
) -> String {
    json!({
        "timestamp": ts,
        "type": "event_msg",
        "payload": {
            "type": "token_count",
            "info": {
                "total_token_usage": {
                    "input_tokens": tot.0,
                    "cached_input_tokens": tot.1,
                    "cache_write_input_tokens": tot.2,
                    "output_tokens": tot.3,
                    "reasoning_output_tokens": tot.4,
                    "total_tokens": tot.0 + tot.3
                },
                "last_token_usage": {
                    "input_tokens": last.0,
                    "cached_input_tokens": last.1,
                    "cache_write_input_tokens": last.2,
                    "output_tokens": last.3,
                    "reasoning_output_tokens": last.4,
                    "total_tokens": last.0 + last.3
                }
            }
        }
    })
    .to_string()
}

fn pb_varint(out: &mut Vec<u8>, mut v: u64) {
    loop {
        let mut b = (v & 0x7f) as u8;
        v >>= 7;
        if v != 0 {
            b |= 0x80;
        }
        out.push(b);
        if v == 0 {
            break;
        }
    }
}

fn pb_f_varint(out: &mut Vec<u8>, field: u32, v: u64) {
    pb_varint(out, u64::from(field) << 3);
    pb_varint(out, v);
}

fn pb_f_bytes(out: &mut Vec<u8>, field: u32, data: &[u8]) {
    pb_varint(out, (u64::from(field) << 3) | 2);
    pb_varint(out, data.len() as u64);
    out.extend_from_slice(data);
}

fn pb_timestamp(secs: u64, nanos: u64) -> Vec<u8> {
    let mut b = Vec::new();
    pb_f_varint(&mut b, 1, secs);
    if nanos > 0 {
        pb_f_varint(&mut b, 2, nanos);
    }
    b
}

fn pb_usage(
    model_enum: u64,
    input: u64,
    output: u64,
    cache_read: u64,
    reasoning: u64,
    rid: &str,
) -> Vec<u8> {
    let mut u = Vec::new();
    pb_f_varint(&mut u, 1, model_enum);
    pb_f_varint(&mut u, 2, input);
    pb_f_varint(&mut u, 3, output);
    if cache_read > 0 {
        pb_f_varint(&mut u, 5, cache_read);
    }
    pb_f_bytes(&mut u, 7, rid.as_bytes());
    if reasoning > 0 {
        pb_f_varint(&mut u, 9, reasoning);
    }
    pb_f_varint(&mut u, 10, output.saturating_sub(reasoning));
    u
}

fn pb_kv(k: &str, v: &str) -> Vec<u8> {
    let mut b = Vec::new();
    pb_f_bytes(&mut b, 1, k.as_bytes());
    pb_f_bytes(&mut b, 2, v.as_bytes());
    b
}

struct AgyGen<'a> {
    m_enum: u64,
    model: &'a str,
    traj_src: &'a str,
    input: u64,
    output: u64,
    cache_read: u64,
    reasoning: u64,
    rid: &'a str,
}

struct AgyStep<'a> {
    step_type: i64,
    m_enum: u64,
    input: u64,
    output: u64,
    cache_read: u64,
    reasoning: u64,
    rid: &'a str,
}

struct AgySpec<'a> {
    cid: &'a str,
    started_s: u64,
    last_s: u64,
    workspace_uri: &'a str,
    source_enum: i64,
    generations: &'a [AgyGen<'a>],
    extra_steps: &'a [AgyStep<'a>],
}

fn create_synthetic_agy_db(profile_dir: &Path, spec: &AgySpec<'_>) -> PathBuf {
    let conv_dir = profile_dir.join("conversations");
    fs::create_dir_all(&conv_dir).unwrap();
    let db_path = conv_dir.join(format!("{}.db", spec.cid));
    let conn = Connection::open(&db_path).unwrap();
    conn.execute_batch(
        "CREATE TABLE trajectory_meta (trajectory_id TEXT PRIMARY KEY, cascade_id TEXT, trajectory_type INTEGER, source INTEGER);
         CREATE TABLE trajectory_metadata_blob (id TEXT PRIMARY KEY, data BLOB);
         CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB, size INTEGER DEFAULT 0);
         CREATE TABLE steps (idx INTEGER PRIMARY KEY, step_type INTEGER NOT NULL, status INTEGER NOT NULL DEFAULT 3, metadata BLOB);",
    )
    .unwrap();
    conn.execute(
        "INSERT INTO trajectory_meta (trajectory_id, cascade_id, trajectory_type, source) VALUES (?1, ?1, 4, ?2)",
        params![spec.cid, spec.source_enum],
    )
    .unwrap();

    let mut tblob = Vec::new();
    let mut ws_msg = Vec::new();
    pb_f_bytes(&mut ws_msg, 1, spec.workspace_uri.as_bytes());
    pb_f_bytes(&mut tblob, 1, &ws_msg);
    pb_f_bytes(&mut tblob, 2, &pb_timestamp(spec.started_s, 0));
    pb_f_bytes(&mut tblob, 7, spec.workspace_uri.as_bytes());
    conn.execute(
        "INSERT INTO trajectory_metadata_blob (id, data) VALUES ('main', ?1)",
        params![tblob],
    )
    .unwrap();

    for (idx, g) in spec.generations.iter().enumerate() {
        let mut inner = Vec::new();
        pb_f_bytes(
            &mut inner,
            4,
            &pb_usage(
                g.m_enum,
                g.input,
                g.output,
                g.cache_read,
                g.reasoning,
                g.rid,
            ),
        );
        pb_f_bytes(&mut inner, 19, g.model.as_bytes());
        pb_f_bytes(&mut inner, 20, &pb_kv("trajectory_source", g.traj_src));
        let mut outer = Vec::new();
        pb_f_bytes(&mut outer, 1, &inner);
        conn.execute(
            "INSERT INTO gen_metadata (idx, data) VALUES (?1, ?2)",
            params![idx as i64, outer],
        )
        .unwrap();
    }

    for (idx, s) in spec.extra_steps.iter().enumerate() {
        let mut smeta = Vec::new();
        pb_f_bytes(&mut smeta, 1, &pb_timestamp(spec.started_s + idx as u64, 0));
        pb_f_bytes(&mut smeta, 8, &pb_timestamp(spec.last_s, 0));
        pb_f_bytes(
            &mut smeta,
            9,
            &pb_usage(
                s.m_enum,
                s.input,
                s.output,
                s.cache_read,
                s.reasoning,
                s.rid,
            ),
        );
        pb_f_varint(&mut smeta, 11, s.m_enum);
        conn.execute(
            "INSERT INTO steps (idx, step_type, metadata) VALUES (?1, ?2, ?3)",
            params![idx as i64, s.step_type, smeta],
        )
        .unwrap();
    }
    db_path
}

#[test]
fn codex_cumulative_cached_norm_model_env_project_and_unknown_price() {
    let f = Fixture::new();
    // Session 1: CLI exec, duplicate token_count snapshot, model switch, cached-input normalization.
    write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-2026-11-02T14-00-00-aaa.jsonl",
        &[
            json!({
                "timestamp": "2026-11-02T14:00:00Z",
                "type": "session_meta",
                "payload": {
                    "timestamp": "2026-11-02T14:00:00Z",
                    "cwd": "/tmp/workspace/alpha-proj",
                    "originator": "codex_exec",
                    "source": "exec"
                }
            })
            .to_string(),
            json!({
                "timestamp": "2026-11-02T14:00:01Z",
                "type": "turn_context",
                "payload": {"model": "gpt-6.2-sol"}
            })
            .to_string(),
            token_count_line(
                "2026-11-02T14:00:05Z",
                (1000, 600, 0, 200, 50),
                (1000, 600, 0, 200, 50),
            ),
            // Duplicate snapshot (rate-limit update) must NOT be double counted!
            token_count_line(
                "2026-11-02T14:00:06Z",
                (1000, 600, 0, 200, 50),
                (1000, 600, 0, 200, 50),
            ),
            // Model switch to gpt-6.3-astra: delta is (500 total in, 200 cached, 0, 100 out, 40 reason).
            json!({
                "timestamp": "2026-11-02T14:00:10Z",
                "type": "turn_context",
                "payload": {"model": "gpt-6.3-astra"}
            })
            .to_string(),
            token_count_line(
                "2026-11-02T14:01:00Z",
                (1500, 800, 0, 300, 90),
                (500, 200, 0, 100, 40),
            ),
        ],
    );
    // Session 2: VS Code originator/source, unknown model -> costUsd null.
    write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-2026-11-02T14-10-00-bbb.jsonl",
        &[
            json!({
                "timestamp": "2026-11-02T14:10:00Z",
                "type": "session_meta",
                "payload": {
                    "timestamp": "2026-11-02T14:10:00Z",
                    "cwd": "/tmp/workspace/beta-proj",
                    "originator": "codex-tui",
                    "source": "vscode"
                }
            })
            .to_string(),
            json!({
                "timestamp": "2026-11-02T14:10:01Z",
                "type": "turn_context",
                "payload": {"model": "gpt-experimental-99"}
            })
            .to_string(),
            token_count_line(
                "2026-11-02T14:10:15Z",
                (500, 100, 0, 50, 10),
                (500, 100, 0, 50, 10),
            ),
        ],
    );

    let mut cache = NativeCache::default();
    let u = f.usage_native(&mut cache);
    assert_eq!(u["sessionCount"], 2);
    assert_eq!(u["emptySessions"], 0);
    let daily = rows(&u, "daily");
    assert_eq!(daily.len(), 3);

    let sol = daily.iter().find(|r| r["model"] == "gpt-6.2-sol").unwrap();
    assert_eq!(sol["env"], "cli");
    assert_eq!(sol["provider"], "codex");
    assert_eq!(sol["source"], "codex-cli");
    assert_eq!(sol["sessions"], 1);
    assert_eq!(sol["calls"], 1);
    assert_eq!(sol["input"], 400); // 1000 - 600 cached
    assert_eq!(sol["cacheRead"], 600);
    assert_eq!(sol["output"], 200);
    assert_eq!(sol["reasoning"], 50);
    // (400 * 2.0 + 600 * 0.1 + 200 * 10.0) / 1e6 = 0.00286
    assert!((sol["costUsd"].as_f64().unwrap() - 0.00286).abs() < 1e-9);
    // cacheSavingsUsd: 600 * (2.0 - 0.1) / 1e6 = 0.00114
    assert!((sol["cacheSavingsUsd"].as_f64().unwrap() - 0.00114).abs() < 1e-9);

    let astra = daily
        .iter()
        .find(|r| r["model"] == "gpt-6.3-astra")
        .unwrap();
    assert_eq!(astra["sessions"], 0); // second model of same session
    assert_eq!(astra["modelSessions"], 1);
    assert_eq!(astra["calls"], 1);
    assert_eq!(astra["input"], 300); // 500 - 200 cached
    assert_eq!(astra["cacheRead"], 200);
    assert_eq!(astra["output"], 100);
    assert_eq!(astra["reasoning"], 40);
    // (300 * 8.0 + 200 * 0.4 + 100 * 40.0) / 1e6 = 0.00648
    assert!((astra["costUsd"].as_f64().unwrap() - 0.00648).abs() < 1e-9);

    let exp = daily
        .iter()
        .find(|r| r["model"] == "gpt-experimental-99")
        .unwrap();
    assert_eq!(exp["env"], "vscode");
    assert_eq!(exp["provider"], "codex");
    assert_eq!(exp["source"], "codex-cli");
    assert!(exp["costUsd"].is_null());
    assert!(exp["cacheSavingsUsd"].is_null());
    assert_eq!(exp["priced"], 0);
    assert_eq!(exp["included"], 0);
    assert_eq!(exp["input"], 400);
    assert_eq!(exp["cacheRead"], 100);

    let sessions = rows(&u, "sessions");
    assert_eq!(sessions.len(), 2);
    let s1 = sessions
        .iter()
        .find(|s| s["project"] == "alpha-proj")
        .unwrap();
    assert_eq!(s1["durationS"], 60);
    assert_eq!(s1["source"], "codex-cli");
    let s2 = sessions
        .iter()
        .find(|s| s["project"] == "beta-proj")
        .unwrap();
    assert_eq!(s2["env"], "vscode");
    assert!(s2["costUsd"].is_null());
    assert!(s1["id"].is_null(), "a fallback file key is not a resume ID");
}

#[test]
fn codex_all_history_includes_older_rollouts_and_skips_malformed_lines() {
    let f = Fixture::new();
    // Older than the former 90-day window.
    write_codex_rollout(
        &f.home,
        "2026/08/01",
        "rollout-2026-08-01T10-00-00-old.jsonl",
        &[
            json!({
                "timestamp": "2026-08-01T10:00:00Z",
                "type": "session_meta",
                "payload": {"timestamp": "2026-08-01T10:00:00Z", "cwd": "/tmp/old", "originator": "codex_exec"}
            })
            .to_string(),
            json!({"timestamp": "2026-08-01T10:00:01Z", "type": "turn_context", "payload": {"model": "gpt-6.2-sol"}}).to_string(),
            token_count_line("2026-08-01T10:00:05Z", (1000, 0, 0, 100, 0), (1000, 0, 0, 100, 0)),
        ],
    );
    // Recent rollout with malformed JSON, null info, and valid line.
    write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-2026-11-02T12-00-00-cur.jsonl",
        &[
            "{not valid json".to_owned(),
            json!({
                "timestamp": "2026-11-02T12:00:00Z",
                "type": "session_meta",
                "payload": {"timestamp": "2026-11-02T12:00:00Z", "cwd": "/tmp/cur", "originator": "codex_exec"}
            })
            .to_string(),
            json!({"timestamp": "2026-11-02T12:00:01Z", "type": "turn_context", "payload": {"model": "gpt-6.2-sol"}}).to_string(),
            json!({"timestamp": "2026-11-02T12:00:02Z", "type": "event_msg", "payload": {"type": "token_count", "info": null}}).to_string(),
            "\"token_count\" truncated line".to_owned(),
            token_count_line("2026-11-02T12:00:05Z", (200, 50, 0, 20, 0), (200, 50, 0, 20, 0)),
        ],
    );

    let mut cache = NativeCache::default();
    let u = f.usage_native(&mut cache);
    assert_eq!(u["sessionCount"], 2);
    assert_eq!(
        u["coverage"]["codex"],
        json!({"firstDay":"2026-08-01","lastDay":"2026-11-02","note":null})
    );
    let daily = rows(&u, "daily");
    assert_eq!(daily.len(), 2);
    assert_eq!(daily[0]["input"], 1000);
    assert_eq!(daily[1]["input"], 150);
    assert_eq!(daily[1]["cacheRead"], 50);
    assert_eq!(daily[1]["output"], 20);
}

#[test]
fn codex_incremental_append_parses_only_new_lines() {
    let f = Fixture::new();
    let path = write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-2026-11-02T13-00-00-inc.jsonl",
        &[
            json!({
                "timestamp": "2026-11-02T13:00:00Z",
                "type": "session_meta",
                "payload": {"timestamp": "2026-11-02T13:00:00Z", "cwd": "/tmp/inc", "originator": "codex_exec"}
            })
            .to_string(),
            json!({"timestamp": "2026-11-02T13:00:01Z", "type": "turn_context", "payload": {"model": "gpt-6.2-sol"}}).to_string(),
            token_count_line("2026-11-02T13:00:05Z", (1000, 200, 0, 50, 0), (1000, 200, 0, 50, 0)),
        ],
    );

    let mut cache = NativeCache::default();
    let u1 = f.usage_native(&mut cache);
    assert_eq!(cache.codex.full_parses, 1);
    assert_eq!(cache.codex.incremental_appends, 0);
    assert_eq!(rows(&u1, "daily")[0]["calls"], 1);
    assert_eq!(rows(&u1, "daily")[0]["input"], 800);

    // Warm re-read with unchanged file: pure cache hit, zero reads/parses.
    cache.codex.reset_stats();
    let u2 = f.usage_native(&mut cache);
    assert_eq!(cache.codex.full_parses, 0);
    assert_eq!(cache.codex.incremental_appends, 0);
    assert_eq!(cache.codex.cache_hits, 1);
    assert_eq!(rows(&u2, "daily")[0]["input"], 800);

    // Append one new token_count line: incremental append only!
    cache.codex.reset_stats();
    let extra = token_count_line(
        "2026-11-02T13:01:00Z",
        (1600, 500, 0, 150, 10),
        (600, 300, 0, 100, 10),
    );
    let mut file = fs::OpenOptions::new().append(true).open(&path).unwrap();
    use std::io::Write;
    writeln!(file, "{extra}").unwrap();
    drop(file);

    let u3 = f.usage_native(&mut cache);
    assert_eq!(cache.codex.full_parses, 0);
    assert_eq!(cache.codex.incremental_appends, 1);
    assert_eq!(cache.codex.cache_hits, 0);
    let r = &rows(&u3, "daily")[0];
    assert_eq!(r["calls"], 2);
    assert_eq!(r["input"], 1100); // (1000-200) + (600-300)
    assert_eq!(r["cacheRead"], 500);
    assert_eq!(r["output"], 150);
    assert_eq!(r["reasoning"], 10);
}

#[test]
fn antigravity_reader_protobuf_dedup_envs_and_caching() {
    let f = Fixture::new();
    let agy_cli = f.home.join(".gemini/antigravity-cli");
    let agy_hub = f.home.join(".gemini/antigravity");
    let agy_ide = f.home.join(".gemini/antigravity-ide");
    let started = f.now as u64 - 120 * 86400;
    let ended = started + 300;

    // CLI conversation with 1 gen_metadata call + 1 step_type=23 compaction call + duplicate step_type=15.
    let cid1 = "11111111-1111-1111-1111-111111111111";
    create_synthetic_agy_db(
        &agy_cli,
        &AgySpec {
            cid: cid1,
            started_s: started,
            last_s: ended,
            workspace_uri: "file:///tmp/workspace/monolith-cli",
            source_enum: 17,
            generations: &[AgyGen {
                m_enum: 1525,
                model: "gemini-4-hydrogen",
                traj_src: "CORTEX_TRAJECTORY_SOURCE_CLI",
                input: 1000,
                output: 250,
                cache_read: 400,
                reasoning: 100,
                rid: "rid-1",
            }],
            extra_steps: &[
                // Same rid-1 as gen_metadata -> must NOT be double counted!
                AgyStep {
                    step_type: 15,
                    m_enum: 1525,
                    input: 1000,
                    output: 250,
                    cache_read: 400,
                    reasoning: 100,
                    rid: "rid-1",
                },
                // Compaction step absent from gen_metadata -> MUST be counted!
                AgyStep {
                    step_type: 23,
                    m_enum: 1525,
                    input: 200,
                    output: 50,
                    cache_read: 800,
                    reasoning: 10,
                    rid: "rid-comp",
                },
            ],
        },
    );
    // Same UUID duplicated under ~/.gemini/antigravity/ -> deduplicated!
    create_synthetic_agy_db(
        &agy_hub,
        &AgySpec {
            cid: cid1,
            started_s: started,
            last_s: ended,
            workspace_uri: "file:///tmp/workspace/monolith-cli",
            source_enum: 17,
            generations: &[AgyGen {
                m_enum: 1525,
                model: "gemini-4-hydrogen",
                traj_src: "CORTEX_TRAJECTORY_SOURCE_CLI",
                input: 1000,
                output: 250,
                cache_read: 400,
                reasoning: 100,
                rid: "rid-1",
            }],
            extra_steps: &[],
        },
    );
    // IDE conversation using Claude inside Antigravity -> env = "desktop", provider = "antigravity".
    // Also put this DB in WAL mode and close cleanly (no -wal/-shm) to verify immutable RO open.
    let cid2 = "22222222-2222-2222-2222-222222222222";
    let db2 = create_synthetic_agy_db(
        &agy_ide,
        &AgySpec {
            cid: cid2,
            started_s: started,
            last_s: ended,
            workspace_uri: "file:///tmp/workspace/monolith-ide",
            source_enum: 1,
            generations: &[AgyGen {
                m_enum: 1026,
                model: "claude-opus-4-6-thinking",
                traj_src: "CORTEX_TRAJECTORY_SOURCE_IDE",
                input: 2000,
                output: 100,
                cache_read: 1000,
                reasoning: 0,
                rid: "rid-2",
            }],
            extra_steps: &[AgyStep {
                step_type: 15,
                m_enum: 1026,
                input: 2000,
                output: 100,
                cache_read: 1000,
                reasoning: 0,
                rid: "rid-2",
            }],
        },
    );
    {
        let c = Connection::open(&db2).unwrap();
        c.execute_batch("PRAGMA journal_mode=WAL; PRAGMA wal_checkpoint(TRUNCATE);")
            .unwrap();
    }
    assert!(!agy_ide
        .join(format!("conversations/{cid2}.db-shm"))
        .exists());

    let mut cache = NativeCache::default();
    let u = f.usage_native(&mut cache);
    assert!(!agy_ide
        .join(format!("conversations/{cid2}.db-shm"))
        .exists());
    assert!(!agy_ide
        .join(format!("conversations/{cid2}.db-wal"))
        .exists());
    assert_eq!(cache.antigravity.db_opens, 2);
    assert_eq!(u["coverage"]["antigravity"]["firstDay"], "2026-07-05");
    assert_eq!(u["sessionCount"], 2);
    let daily = rows(&u, "daily");
    assert_eq!(daily.len(), 2);

    let cli_row = daily
        .iter()
        .find(|r| r["model"] == "gemini-4-hydrogen")
        .unwrap();
    assert_eq!(cli_row["env"], "cli");
    assert_eq!(cli_row["provider"], "antigravity");
    assert_eq!(cli_row["source"], "antigravity");
    assert_eq!(cli_row["sessions"], 1);
    assert_eq!(cli_row["calls"], 2); // rid-1 + rid-comp
    assert_eq!(cli_row["input"], 1200);
    assert_eq!(cli_row["cacheRead"], 1200);
    assert_eq!(cli_row["output"], 300);
    assert_eq!(cli_row["reasoning"], 110);
    // (1200 * 1.50 + 1200 * 0.075 + 300 * 7.50) / 1e6 = 0.00414
    assert!((cli_row["costUsd"].as_f64().unwrap() - 0.00414).abs() < 1e-9);

    let ide_row = daily
        .iter()
        .find(|r| r["model"] == "claude-opus-4-6-thinking")
        .unwrap();
    assert_eq!(ide_row["env"], "desktop");
    assert_eq!(ide_row["provider"], "antigravity");
    assert_eq!(ide_row["source"], "antigravity");
    assert_eq!(ide_row["sessions"], 1);
    // (2000 * 5.0 + 1000 * 0.5 + 100 * 25.0) / 1e6 = 0.013
    assert!((ide_row["costUsd"].as_f64().unwrap() - 0.013).abs() < 1e-9);

    // Warm re-read hits AntigravityCache with 0 SQLite opens.
    cache.antigravity.reset_stats();
    let _u2 = f.usage_native(&mut cache);
    assert_eq!(cache.antigravity.db_opens, 0);
    assert_eq!(cache.antigravity.cache_hits, 2);
}

#[test]
fn dedup_hermes_codex_and_antigravity_stay_disjoint() {
    let f = Fixture::new();
    f.extend();
    // Hermes session using openai-codex OAuth with source='cli' and model='gpt-6.2-sol'.
    f.add("hermes-codex", Some(0.0), "source='cli', cost_status='included', model='gpt-6.2-sol', billing_provider='openai-codex'");
    // Native Codex CLI session with the exact same (env='cli', provider='codex', model='gpt-6.2-sol').
    write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-2026-11-02T14-30-00-native.jsonl",
        &[
            json!({
                "timestamp": "2026-11-02T14:30:00Z",
                "type": "session_meta",
                "payload": {"timestamp": "2026-11-02T14:30:00Z", "cwd": "/tmp/proj", "originator": "codex_exec"}
            })
            .to_string(),
            json!({"timestamp": "2026-11-02T14:30:01Z", "type": "turn_context", "payload": {"model": "gpt-6.2-sol"}}).to_string(),
            token_count_line("2026-11-02T14:30:05Z", (300, 100, 0, 25, 0), (300, 100, 0, 25, 0)),
        ],
    );
    // Native Antigravity session.
    create_synthetic_agy_db(
        &f.home.join(".gemini/antigravity-cli"),
        &AgySpec {
            cid: "33333333-3333-3333-3333-333333333333",
            started_s: f.now as u64 - 120,
            last_s: f.now as u64 - 60,
            workspace_uri: "file:///tmp/proj",
            source_enum: 17,
            generations: &[AgyGen {
                m_enum: 1525,
                model: "gemini-4-hydrogen",
                traj_src: "CORTEX_TRAJECTORY_SOURCE_CLI",
                input: 400,
                output: 30,
                cache_read: 100,
                reasoning: 5,
                rid: "rid-ag",
            }],
            extra_steps: &[],
        },
    );

    let mut cache = NativeCache::default();
    let u = f.usage_native(&mut cache);
    assert_eq!(u["sessionCount"], 3);
    let daily = rows(&u, "daily");
    // Hermes gpt-6.2-sol and Codex CLI gpt-6.2-sol MUST remain separate rows via `source`.
    assert_eq!(daily.len(), 3);
    let total_sessions: u64 = daily.iter().map(|r| r["sessions"].as_u64().unwrap()).sum();
    assert_eq!(total_sessions, 3);
    let hermes_row = daily.iter().find(|r| r["source"] == "hermes").unwrap();
    assert_eq!(hermes_row["included"], 1);
    assert!(hermes_row["costUsd"].is_null());
    let codex_row = daily.iter().find(|r| r["source"] == "codex-cli").unwrap();
    assert_eq!(codex_row["input"], 200);
    assert_eq!(codex_row["priced"], 1);
    let agy_row = daily.iter().find(|r| r["source"] == "antigravity").unwrap();
    assert_eq!(agy_row["input"], 400);
    assert_eq!(agy_row["priced"], 1);
}

#[test]
#[ignore = "manual timing & real-data sample; requires MONOLITH_AI_USAGE_DB and MONOLITH_AI_USAGE_HOME"]
fn measure_real_data_cold_warm_and_sample() {
    let db_path = PathBuf::from(std::env::var_os("MONOLITH_AI_USAGE_DB").unwrap());
    let home_path = PathBuf::from(std::env::var_os("MONOLITH_AI_USAGE_HOME").unwrap());
    let mut cache = std::env::var_os("MONOLITH_AI_USAGE_LEDGER_COPY")
        .map(PathBuf::from)
        .map_or_else(NativeCache::default, NativeCache::with_ledger);

    let t0 = Instant::now();
    let cold = read_with_native(
        Some(&db_path),
        &TimeZone::system(),
        unix_now,
        Instant::now() + Duration::from_secs(30),
        Some(&home_path),
        Some(&mut cache),
    )
    .unwrap();
    let cold_ms = t0.elapsed().as_secs_f64() * 1000.0;

    let t1 = Instant::now();
    let warm = read_with_native(
        Some(&db_path),
        &TimeZone::system(),
        unix_now,
        Instant::now() + Duration::from_secs(30),
        Some(&home_path),
        Some(&mut cache),
    )
    .unwrap();
    let warm_ms = t1.elapsed().as_secs_f64() * 1000.0;

    let usage = &warm["usage"];
    let total_bytes = python_json_len(&warm);
    let usage_bytes = python_json_len(usage);
    println!(
        "TIMING cold_ms={cold_ms:.2} warm_ms={warm_ms:.2} total_bytes={total_bytes} usage_bytes={usage_bytes} daily_rows={} hourly_rows={} sessions={}",
        usage["daily"].as_array().map_or(0, Vec::len),
        usage["hourly"].as_array().map_or(0, Vec::len),
        usage["sessions"].as_array().map_or(0, Vec::len),
    );
    assert_eq!(cold["usage"]["sessionCount"], warm["usage"]["sessionCount"]);

    if let Some(out_path) = std::env::var_os("MONOLITH_SAMPLE_OUT") {
        let pretty = serde_json::to_string_pretty(usage).unwrap();
        fs::write(out_path, pretty).unwrap();
    }
}

fn claude_entry(id: &str, request: &str, model: &str) -> Value {
    json!({"type":"assistant", "timestamp":"2026-11-02T10:01:00Z", "sessionId":"parent",
    "requestId":request, "cwd":"/work/Example", "message":{
        "id":id, "model":model, "stop_reason":"end_turn", "content":"private-sentinel",
        "usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":200,
            "cache_creation_input_tokens":70,
            "cache_creation":{"ephemeral_5m_input_tokens":40,"ephemeral_1h_input_tokens":30}}
    }})
}

fn write_claude(home: &Path, name: &str, lines: &[Value]) -> PathBuf {
    let path = home.join(".claude/projects/example").join(name);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(
        &path,
        lines.iter().map(|v| format!("{v}\n")).collect::<String>(),
    )
    .unwrap();
    path
}

#[test]
fn claude_code_deduplicates_resumes_streams_and_sidechains() {
    let f = Fixture::new();
    let model = "claude-opus-5-5";
    let mut partial = claude_entry("m", "r", model);
    partial["message"]["stop_reason"] = Value::Null;
    partial["message"]["usage"]["output_tokens"] = json!(1);
    let final_block = claude_entry("m", "r", model);
    let mut copied = final_block.clone();
    copied["sessionId"] = json!("resumed");
    let mut side = claude_entry("m2", "r", model);
    side["isSidechain"] = json!(true);
    let user = json!({"type":"user","sessionId":"parent","timestamp":"2026-11-02T10:00:00Z"});
    write_claude(
        &f.home,
        "a.jsonl",
        &[user, partial, final_block, side.clone()],
    );
    write_claude(&f.home, "b.jsonl", &[copied]);
    write_claude(
        &f.home,
        "parent/subagents/agent.jsonl",
        &[side, claude_entry("m", "r2", model)],
    );
    let u = f.usage_native(&mut NativeCache::default());
    assert_eq!(u["sessionCount"], 1);
    assert_eq!(rows(&u, "daily").len(), 1);
    let row = &u["daily"][0];
    assert_eq!(row["calls"], 3);
    assert_eq!(row["output"], 150);
    assert_eq!(row["sessions"], 1);
    assert_eq!(row["input"], 300);
    assert_eq!(row["source"], "claude-code");
    assert_eq!(row["env"], "cli");
    assert_eq!(row["provider"], "claude");
    assert_eq!(u["hourly"][0]["calls"], 3);
    assert_eq!(u["sessions"][0]["project"], "Example");
    assert_eq!(u["sessions"][0]["durationS"], 60);
    assert!(!u.to_string().contains("private-sentinel"));
}

#[test]
fn claude_code_prices_both_cache_tiers_and_preserves_unknowns() {
    let f = Fixture::new();
    let known = claude_entry("a", "r", "claude-opus-5-5");
    let mut unknown = claude_entry("b", "s", "claude-opus-5-99");
    unknown["sessionId"] = json!("unpriced");
    let mut short = claude_entry("c", "t", "claude-sonnet-5-5");
    short["message"]["usage"]
        .as_object_mut()
        .unwrap()
        .remove("cache_creation");
    write_claude(&f.home, "pricing.jsonl", &[known, unknown, short]);
    let u = f.usage_native(&mut NativeCache::default());
    let by = |m: &str| rows(&u, "daily").iter().find(|r| r["model"] == m).unwrap();
    let opus = by("claude-opus-5-5");
    assert_eq!(opus["cacheWrite"], 70);
    assert_eq!(opus["cacheRead"], 200);
    // USD per million: 100*4 + 50*20 + 200*0.2 + 40*5 + 30*8
    assert_eq!(opus["costUsd"], 0.00188);
    assert_eq!(opus["cacheSavingsUsd"], 0.00076);
    assert_eq!(opus["modelPriced"], 1);
    assert_eq!(by("claude-sonnet-5-5")["costUsd"], 0.000895);
    let unpriced = by("claude-opus-5-99");
    assert!(unpriced["costUsd"].is_null());
    assert!(unpriced["cacheSavingsUsd"].is_null());
    assert_eq!(unpriced["modelPriced"], 0);
    assert_eq!(unpriced["modelIncluded"], 0);
    assert_eq!(unpriced["output"], 50);
}

#[test]
fn claude_code_cursor_appends_only_complete_new_lines() {
    use std::io::Write;
    let f = Fixture::new();
    let mut cache = NativeCache::default();
    let mut zero = claude_entry("zero", "z", "claude-opus-5-5");
    zero["message"]["usage"] = json!({"input_tokens":0,"output_tokens":0});
    let path = write_claude(
        &f.home,
        "main.jsonl",
        &[
            zero,
            claude_entry("fake", "s", "<synthetic>"),
            claude_entry("a", "r", "claude-opus-5-5"),
        ],
    );
    let mut file = fs::OpenOptions::new().append(true).open(&path).unwrap();
    let next = claude_entry("b", "r2", "claude-opus-5-5").to_string();
    write!(file, "malformed\n{}", &next[..20]).unwrap();
    assert_eq!(f.usage_native(&mut cache)["daily"][0]["calls"], 1);
    assert_eq!(cache.claude_code.lines_read, 4);
    f.usage_native(&mut cache);
    assert_eq!(cache.claude_code.lines_read, 4);
    writeln!(file, "{}", &next[20..]).unwrap();
    assert_eq!(f.usage_native(&mut cache)["daily"][0]["calls"], 2);
    assert_eq!(cache.claude_code.lines_read, 5);
    fs::write(&path, b"{}\n").unwrap();
    assert!(rows(&f.usage_native(&mut cache), "daily").is_empty());
    assert_eq!(cache.claude_code.lines_read, 6);
}

#[test]
fn usage_all_time_coverage_uses_active_local_days_before_session_cap() {
    let f = Fixture::new();
    let missing = json!({"firstDay":null,"lastDay":null,"note":"not found"});
    let empty = f.usage();
    assert_eq!(empty["coverage"].as_object().unwrap().len(), 5);
    for source in ["hermes", "codex", "antigravity", "claude-code"] {
        assert_eq!(empty["coverage"][source], missing);
    }
    f.add("empty", None, "started_at=:now-900*86400, api_call_count=0");
    f.add(
        "old",
        Some(0.01),
        "started_at=:now-365*86400, cwd='/tmp/historic'",
    );
    for i in 0..505 {
        f.add(&format!("recent-{i}"), Some(1.0), "");
    }
    let mut old = claude_entry("m", "r", "claude-opus-5-5");
    old["timestamp"] = json!("2025-01-10T01:00:00Z");
    write_claude(&f.home, "old.jsonl", &[old]);
    let tz = TimeZone::get("America/New_York").unwrap();
    let u = &read_with_native(
        Some(&f.path()),
        &tz,
        || f.now,
        deadline(),
        Some(&f.home),
        None,
    )
    .unwrap()["usage"];
    assert_eq!(u["days"][0]["date"], "2025-01-09");
    assert_eq!(
        u["coverage"]["hermes"],
        json!({"firstDay":"2025-11-02","lastDay":"2026-11-02","note":null})
    );
    assert_eq!(
        u["coverage"]["claude-code"],
        json!({"firstDay":"2025-01-09","lastDay":"2025-01-09","note":null})
    );
    assert_eq!(u["coverage"]["codex"], missing);
    assert_eq!(rows(u, "daily").len(), 3);
    assert_eq!(rows(u, "hours").len(), 24);
    assert_eq!(rows(u, "hourly").len(), 1);
    assert_eq!(rows(u, "sessions").len(), 500);
    assert_eq!(u["sessionsTruncated"], true);
    assert_eq!(u["projectRowsTruncated"], false);
    assert!(!rows(u, "sessions").iter().any(|r| r["id"] == "old"));
    let projects = rows(u, "projects");
    let historic = projects
        .iter()
        .find(|r| r["project"] == "historic")
        .unwrap();
    assert_eq!(
        u["days"][historic["b"].as_u64().unwrap() as usize]["date"],
        "2025-11-02"
    );
    assert_eq!(historic["costUsd"], 0.01);
    assert_eq!(historic["sessions"], 1);
    assert_eq!(historic["calls"], 1);
    assert_eq!(historic["reasoning"], 5);
    let recent = projects.iter().find(|r| r["project"] == "project").unwrap();
    assert_eq!(recent["sessions"], 505);
    assert_eq!(recent["costUsd"], 505);
    assert_eq!(rows(u, "hourlyProjects").len(), 1);
    assert_eq!(u["hourlyProjects"][0]["sessions"], 505);
}

#[test]
fn claude_code_rotation_deletion_and_symlinks_do_not_leave_phantom_calls() {
    use std::os::unix::fs::symlink;
    let f = Fixture::new();
    let mut cache = NativeCache::default();
    let one = claude_entry("one", "request", "claude-opus-5-5");
    let two = claude_entry("two", "request", "claude-opus-5-5");
    let original = write_claude(&f.home, "parent.jsonl", &[one.clone(), two.clone()]);
    let side = write_claude(&f.home, "subagents/side.jsonl", &[one]);
    let outside = f.home.join("outside.jsonl");
    fs::write(
        &outside,
        format!("{}\n", claude_entry("skip", "r", "claude-opus-5-5")),
    )
    .unwrap();
    symlink(&outside, original.with_file_name("link.jsonl")).unwrap();
    symlink(original.parent().unwrap(), original.with_file_name("cycle")).unwrap();
    assert_eq!(f.usage_native(&mut cache)["daily"][0]["calls"], 2);
    fs::remove_file(original).unwrap();
    assert_eq!(f.usage_native(&mut cache)["daily"][0]["calls"], 1);
    let replacement = write_claude(&f.home, "replacement.jsonl", &[two]);
    fs::rename(replacement, &side).unwrap();
    assert_eq!(f.usage_native(&mut cache)["daily"][0]["calls"], 1);
    assert_eq!(cache.claude_code.lines_read, 4);
    fs::remove_file(side).unwrap();
    assert_eq!(
        f.usage_native(&mut cache)["coverage"]["claude-code"]["note"],
        "not found"
    );
}

#[test]
fn codex_archive_prefers_plain_sibling_and_flags_invalid_compressed_history() {
    let f = Fixture::new();
    let mut cache = NativeCache::default();
    let line = token_count_line(
        "2026-01-03T01:02:03Z",
        (100, 20, 0, 5, 0),
        (100, 20, 0, 5, 0),
    );
    let plain = write_codex_rollout(&f.home, "2026/01/03", "rollout-test.jsonl", &[line]);
    let archive = plain.with_extension("jsonl.zst");
    fs::write(&archive, b"invalid").unwrap();
    let u = f.usage_native(&mut cache);
    assert_eq!(u["daily"][0]["calls"], 1);
    assert!(u["coverage"]["codex"]["note"].is_null());
    let extra = plain.with_file_name("rollout-extra.jsonl.zst");
    fs::rename(&archive, &extra).unwrap();
    assert!(f.usage_native(&mut cache)["coverage"]["codex"]["note"]
        .as_str()
        .unwrap()
        .contains("compressed"));
    if !Path::new("/usr/bin/zstd").is_file() {
        return;
    }
    let encoded = std::process::Command::new("/usr/bin/zstd")
        .args(["-cq"])
        .arg(&plain)
        .output()
        .unwrap();
    assert!(encoded.status.success());
    fs::write(&archive, encoded.stdout).unwrap();
    fs::remove_file(extra).unwrap();
    fs::remove_file(plain).unwrap();
    let restored = f.usage_native(&mut cache);
    assert_eq!(restored["daily"], u["daily"]);
    assert_eq!(restored["coverage"], u["coverage"]);
    cache.codex.reset_stats();
    f.usage_native(&mut cache);
    assert_eq!(cache.codex.cache_hits, 1);
}

impl Fixture {
    fn ledger_path(&self) -> PathBuf {
        self.home.join("ai-usage-ledger.json")
    }

    // Fresh cache on every invocation so replay must come from disk.
    fn retained(&self) -> Value {
        self.usage_native(&mut NativeCache::with_ledger(self.ledger_path()))
    }
}

#[test]
fn ledger_replays_all_four_sources_with_colliding_ids_and_no_prompts() {
    let f = Fixture::new();
    f.extend();
    f.add(
        "parent",
        Some(0.25),
        "billing_provider='openrouter', cost_status='actual', started_at=:now-600",
    );
    f.add("plan", None, "cost_status='included', started_at=:now-400");
    f.add("empty", None, "api_call_count=0");
    f.add("s", Some(1.0), "started_at=:now-123");
    add_usage(&f, "claude-opus-5-5", "anthropic", Some(1.5));
    add_usage(&f, "unknown", "custom", None);
    let transcript = write_claude(
        &f.home,
        "parent.jsonl",
        &[claude_entry("m", "r", "claude-opus-5-5")],
    );
    let ts = "2026-11-02T14:30:00Z";
    let rollout = write_codex_rollout(&f.home, "2026/11/02", "rollout-test.jsonl", &[
        json!({"timestamp":ts,"type":"session_meta","payload":{"id":"parent","cwd":"/private/example"}}).to_string(),
        json!({"timestamp":ts,"type":"turn_context","payload":{"model":"gpt-6.2-sol"}}).to_string(),
        token_count_line(ts,(300,100,0,25,2),(300,100,0,25,2)),
    ]);
    let agy = f.home.join(".gemini/antigravity-cli");
    let conversation = create_synthetic_agy_db(
        &agy,
        &AgySpec {
            cid: "parent",
            started_s: f.now as u64 - 120,
            last_s: f.now as u64 - 60,
            workspace_uri: "file:///tmp/proj",
            source_enum: 17,
            generations: &[AgyGen {
                m_enum: 1525,
                model: "gemini-4-hydrogen",
                traj_src: "CORTEX_TRAJECTORY_SOURCE_CLI",
                input: 400,
                output: 30,
                cache_read: 100,
                reasoning: 5,
                rid: "rid-ag",
            }],
            extra_steps: &[],
        },
    );
    Connection::open(agy.join("conversation_summaries.db")).unwrap().execute_batch(
        "CREATE TABLE conversation_summaries (conversation_id TEXT, title TEXT, preview TEXT, workspace_uris TEXT, source TEXT, raw_summary BLOB);
         INSERT INTO conversation_summaries VALUES ('parent','','preview-sentinel','[]','CLI',NULL)").unwrap();

    let mut live = f.retained();
    assert_eq!(live["sessionCount"], 7);
    assert_eq!(live["emptySessions"], 1);
    assert!(rows(&live, "sessions")
        .iter()
        .any(|s| s["costPartial"] == true));
    assert!(rows(&live, "daily")
        .iter()
        .any(|r| r["provider"] == "openrouter" && r["costUsd"] == 0.25));
    for (source, reasoning) in [
        ("hermes", 5),
        ("codex-cli", 2),
        ("antigravity", 5),
        ("claude-code", 0),
    ] {
        let session = rows(&live, "sessions")
            .iter()
            .find(|s| s["id"] == "parent" && s["source"] == source)
            .unwrap();
        assert_eq!(session["reasoning"], reasoning, "{source}");
        assert_eq!(session["subagent"], false, "{source}");
        assert_eq!(session["messages"], Value::Null, "{source}");
        assert_eq!(session["tools"], Value::Null, "{source}");
        let model = &rows(session, "models")[0];
        assert_eq!(model["calls"], session["calls"], "{source}");
        assert_eq!(model["costUsd"], session["costUsd"], "{source}");
        assert_eq!(model["provider"], session["provider"], "{source}");
    }
    let text = fs::read_to_string(f.ledger_path()).unwrap();
    for forbidden in [
        "private-sentinel",
        "preview-sentinel",
        "/private/",
        "requestId",
        "content",
    ] {
        assert!(!text.contains(forbidden));
    }
    let file: Value = serde_json::from_str(&text).unwrap();
    assert_eq!(file["version"], 1);
    assert_eq!(
        rows(&file, "entries")
            .iter()
            .filter(|e| e["sessionId"] == "parent")
            .count(),
        4
    );
    let agy = live["sessions"]
        .as_array_mut()
        .unwrap()
        .iter_mut()
        .find(|s| s["source"] == "antigravity")
        .unwrap();
    assert_eq!(agy["title"], "preview-sentinel");
    agy["title"] = json!("");
    fs::remove_file(transcript).unwrap();
    fs::remove_file(rollout).unwrap();
    fs::remove_file(conversation).unwrap();
    f.conn
        .execute_batch("DELETE FROM sessions; DELETE FROM session_model_usage")
        .unwrap();
    assert_eq!(f.retained(), live);
    let replay = read_with_native(
        None,
        &TimeZone::UTC,
        || f.now,
        deadline(),
        None,
        Some(&mut NativeCache::with_ledger(f.ledger_path())),
    )
    .unwrap();
    assert_eq!(replay["available"], true);
    assert_eq!(replay["usage"], live);
}

#[test]
fn ledger_babc157_format_loads_without_quarantine() {
    let f = Fixture::new();
    // Version 1 written before the workload fields were added. The string encoding
    // for the day, timestamps and cost matches the writer at babc157.
    let old = br#"{"version":1,"firstDay":"2026-11-01","entries":[
        {"source":"hermes","sessionId":"retained","day":"2026-11-01",
         "start":"1793548800","last":"1793548860","env":"hermes","provider":"claude",
         "model":"claude-opus-5-5","title":"Synthetic session","project":"retained-project",
         "parts":[{"model":"claude-opus-5-5","provider":"claude","billing":"priced","cost":"1.25",
                   "calls":2,"input":100,"cacheRead":90,"cacheWrite":0,"output":20,"reasoning":5}]}]}"#;
    fs::write(f.ledger_path(), old).unwrap();
    let u = f.retained();
    assert_eq!(u["sessionCount"], 1);
    let session = &u["sessions"][0];
    assert_eq!(session["id"], "retained");
    assert_eq!(session["subagent"], false);
    assert_eq!(session["messages"], Value::Null);
    assert_eq!(session["tools"], Value::Null);
    assert_eq!(session["costUsd"], 1.25);
    assert_eq!(u["daily"][0]["workSessions"], 0);
    assert_eq!(u["projects"][0]["project"], "retained-project");
    assert_eq!(u["projects"][0]["sessions"], 1);
    assert_eq!(fs::read(f.ledger_path()).unwrap(), old);
    assert!(fs::read_dir(&f.home).unwrap().all(|entry| !entry
        .unwrap()
        .file_name()
        .to_string_lossy()
        .contains(".bad-")));
}

#[test]
fn ledger_live_wins_partial_refresh_and_changed_cohort_replace_all_parts() {
    let f = Fixture::new();
    f.add("s", Some(0.25), "started_at=:now-3600");
    assert_eq!(f.retained()["daily"][0]["calls"], 1);
    f.conn
        .execute_batch(
            "UPDATE sessions SET api_call_count=4, input_tokens=800, estimated_cost_usd=0.75",
        )
        .unwrap();
    let update = f.retained();
    assert_eq!(update["sessionCount"], 1);
    assert_eq!(update["daily"][0]["calls"], 4);
    assert_eq!(update["daily"][0]["input"], 800);
    assert_eq!(update["hourly"][0]["costUsd"], 0.75);
    assert_eq!(update["sessions"][0]["calls"], 4);
    // A correction can lower totals, move day and replace the model set.
    f.conn.execute_batch("UPDATE sessions SET started_at=started_at-86400, api_call_count=2, model='corrected', estimated_cost_usd=NULL").unwrap();
    let corrected = f.retained();
    assert_eq!(rows(&corrected, "daily").len(), 1);
    assert_eq!(corrected["daily"][0]["calls"], 2);
    assert_eq!(corrected["daily"][0]["model"], "corrected");
    assert!(corrected["daily"][0]["costUsd"].is_null());
    assert!(rows(&corrected, "hourly").is_empty());
    f.conn.execute_batch("DELETE FROM sessions").unwrap();
    assert_eq!(f.retained(), corrected);
}

#[test]
fn ledger_coverage_dates_first_import_and_includes_pruned_history() {
    let mut f = Fixture::new();
    f.add("old", None, "started_at=:now-365*86400");
    let first = f.retained();
    let since = json!({"firstDay":"2026-11-02","note":"Monolith keeps all history from here on"});
    assert_eq!(first["coverage"]["monolith"], since);
    f.conn.execute_batch("DELETE FROM sessions").unwrap();
    f.now += DAY;
    f.add("recent", Some(1.0), "");
    let second = f.retained();
    assert_eq!(second["coverage"]["monolith"], since);
    assert_eq!(
        second["coverage"]["hermes"],
        json!({"firstDay":"2025-11-02","lastDay":"2026-11-03","note":null})
    );
    assert_eq!(second["sessionCount"], 2);
    assert_eq!(second["days"][0]["date"], "2025-11-02");
}

#[test]
fn ledger_unchanged_preserves_inode_mtime_and_private_permissions() {
    use std::os::unix::fs::MetadataExt;
    let f = Fixture::new();
    f.add("s", Some(0.12345678912345678), "started_at=:now-0.123456");
    let stamp = || {
        let m = fs::metadata(f.ledger_path()).unwrap();
        assert_eq!(m.mode() & 0o777, 0o600);
        (m.ino(), m.modified().unwrap())
    };
    let original = f.retained();
    let before = stamp();
    assert_eq!(f.retained(), original);
    assert_eq!(stamp(), before);
    f.conn.execute_batch("DELETE FROM sessions").unwrap();
    assert_eq!(f.retained(), original);
    assert_eq!(stamp(), before);
}

#[test]
fn ledger_atomic_failure_keeps_previous_file_and_serves_live_changes() {
    let f = Fixture::new();
    f.add("s", None, "");
    f.retained();
    let original = fs::read(f.ledger_path()).unwrap();
    // The destination is legal, but adding the atomic writer's .pid-seq.new
    // suffix exceeds NAME_MAX. A truncating in-place writer would succeed.
    let path = f.home.join("x".repeat(255));
    fs::rename(f.ledger_path(), &path).unwrap();
    f.conn
        .execute_batch("UPDATE sessions SET api_call_count=7")
        .unwrap();
    let live = f.usage_native(&mut NativeCache::with_ledger(path.clone()));
    assert_eq!(live["daily"][0]["calls"], 7);
    assert_eq!(fs::read(path).unwrap(), original);
}

fn assert_recovered(bytes: &[u8]) {
    let f = Fixture::new();
    f.add("s", None, "");
    fs::write(f.ledger_path(), bytes).unwrap();
    assert_eq!(f.retained()["sessionCount"], 1);
    let backups: Vec<_> = fs::read_dir(&f.home)
        .unwrap()
        .flatten()
        .filter(|e| {
            e.file_name()
                .to_string_lossy()
                .starts_with("ai-usage-ledger.json.bad-")
        })
        .collect();
    assert_eq!(backups.len(), 1);
    assert_eq!(fs::read(backups[0].path()).unwrap(), bytes);
    let fresh: Value = serde_json::from_slice(&fs::read(f.ledger_path()).unwrap()).unwrap();
    assert_eq!(fresh["version"], 1);
    assert_eq!(fresh["entries"][0]["sessionId"], "s");
}

#[test]
fn ledger_corrupt_bytes_are_preserved_before_recovery() {
    assert_recovered(b"invalid json");
}

#[test]
fn ledger_unknown_version_is_preserved_before_recovery() {
    assert_recovered(br#"{"version":99,"firstDay":"2026-10-01","entries":[]}"#);
}

#[test]
fn ledger_read_error_does_not_replace_unreadable_data_or_hide_live_usage() {
    let f = Fixture::new();
    f.add("s", None, "");
    std::os::unix::fs::symlink(f.path(), f.ledger_path()).unwrap();
    let live = f.retained();
    assert_eq!(live["daily"][0]["calls"], 1);
    assert!(live["coverage"]["monolith"]["firstDay"].is_null());
    assert_eq!(fs::read_link(f.ledger_path()).unwrap(), f.path());
}

#[test]
fn ledger_codex_archive_replaces_plain_rollout_and_survives_pruning() {
    if !Path::new("/usr/bin/zstd").is_file() {
        return;
    }
    let f = Fixture::new();
    let totals = (120, 20, 0, 8, 0);
    let plain = write_codex_rollout(
        &f.home,
        "2026/01/03",
        "rollout-test.jsonl",
        &[token_count_line("2026-01-03T01:02:03Z", totals, totals)],
    );
    let first = f.retained();
    let encoded = std::process::Command::new("/usr/bin/zstd")
        .args(["-cq"])
        .arg(&plain)
        .output()
        .unwrap();
    assert!(encoded.status.success());
    let archive = plain.with_extension("jsonl.zst");
    fs::write(&archive, encoded.stdout).unwrap();
    fs::remove_file(plain).unwrap();
    assert_eq!(f.retained(), first);
    fs::remove_file(archive).unwrap();
    assert_eq!(f.retained(), first);
}

#[test]
fn usage_prices_only_recognized_model_ids() {
    let f = Fixture::new();
    f.add(
        "custom",
        Some(0.5),
        "model='claude-opus-5-99', billing_provider='anthropic'",
    );
    let ts = "2026-11-02T10:00:00Z";
    let counts = (100, 50, 0, 20, 5);
    for model in ["gpt-5.99", "gpt-5-mini-2026-11-01", "custom-gpt-5-mini"] {
        write_codex_rollout(
            &f.home,
            "2026/11/02",
            &format!("rollout-{model}.jsonl"),
            &[
                json!({"timestamp":ts,"type":"turn_context","payload":{"model":model}}).to_string(),
                token_count_line(ts, counts, counts),
            ],
        );
    }
    let u = f.usage_native(&mut NativeCache::default());
    let by = |m: &str| rows(&u, "daily").iter().find(|r| r["model"] == m).unwrap();
    for unknown in ["gpt-5.99", "custom-gpt-5-mini"] {
        assert_eq!(by(unknown)["costUsd"], Value::Null, "{unknown}");
        assert_eq!(by(unknown)["cacheSavingsUsd"], Value::Null);
    }
    assert_eq!(by("gpt-5-mini-2026-11-01")["costUsd"], 0.000054);
    assert_eq!(by("claude-opus-5-99")["costUsd"], 0.5);
    assert_eq!(by("claude-opus-5-99")["cacheSavingsUsd"], Value::Null);
}

#[test]
fn usage_missing_recorded_price_is_not_measured_zero() {
    let f = Fixture::new();
    f.extend();
    f.add(
        "missing",
        None,
        "cost_status='estimated', billing_provider='openrouter'",
    );
    f.add("zero", Some(0.0), "cost_status='estimated'");
    let u = f.usage();
    let by = |id: &str| rows(&u, "sessions").iter().find(|s| s["id"] == id).unwrap();
    assert_eq!(by("missing")["costUsd"], Value::Null);
    assert_eq!(by("zero")["costUsd"], 0);
    let routed = rows(&u, "daily")
        .iter()
        .find(|r| r["provider"] == "openrouter")
        .unwrap();
    assert_eq!(routed["priced"], 0);
    assert_eq!(routed["costUsd"], Value::Null);
}

#[test]
fn usage_claude_environment_follows_the_session_entrypoint() {
    let f = Fixture::new();
    for (id, ep) in [
        ("a", "claude-desktop"),
        ("b", "claude-vscode"),
        ("c", "cli"),
    ] {
        let mut row = claude_entry(id, "r", "claude-opus-5-5");
        row["sessionId"] = json!(id);
        row["entrypoint"] = json!(ep);
        write_claude(&f.home, &format!("{id}.jsonl"), &[row]);
    }
    let later = json!({"type":"user","sessionId":"a","timestamp":"2026-11-02T10:02:00Z","entrypoint":"cli"});
    write_claude(&f.home, "resumed.jsonl", &[later]);
    let u = f.usage_native(&mut NativeCache::default());
    for (id, env) in [("a", "desktop"), ("b", "vscode"), ("c", "cli")] {
        let session = rows(&u, "sessions").iter().find(|s| s["id"] == id).unwrap();
        assert_eq!(session["env"], env);
        for group in ["daily", "hourly", "projects", "hourlyProjects"] {
            assert_eq!(
                rows(&u, group).iter().filter(|r| r["env"] == env).count(),
                1
            );
        }
    }
}

#[test]
fn usage_retained_session_tracks_local_day_after_timezone_change() {
    let f = Fixture::new();
    f.add("saved", Some(1.0), "started_at=:now-14*3600");
    assert_eq!(f.retained()["days"][0]["date"], "2026-11-02");
    f.conn.execute("DELETE FROM sessions", []).unwrap();
    let tz = TimeZone::get("America/New_York").unwrap();
    let v = read_with_native(
        Some(&f.path()),
        &tz,
        || f.now,
        deadline(),
        Some(&f.home),
        Some(&mut NativeCache::with_ledger(f.ledger_path())),
    )
    .unwrap();
    let u = &v["usage"];
    assert_eq!(u["days"][0]["date"], "2026-11-01");
    assert_eq!(u["coverage"]["hermes"]["firstDay"], "2026-11-01");
    assert_eq!(
        u["days"][1]["startS"].as_f64().unwrap() - u["days"][0]["startS"].as_f64().unwrap(),
        25.0 * 3600.0
    );
    assert_eq!(u["daily"][0]["b"], 0);
    assert_eq!(u["projects"][0]["b"], 0);
    assert_eq!(u["hourly"][0]["b"], 10);
}

#[test]
fn usage_codex_bad_counters_do_not_reset_or_inflate_the_baseline() {
    let f = Fixture::new();
    let ts = "2026-11-02T10:00:00Z";
    let counts = (100, 60, 0, 15, 5);
    let good = token_count_line(ts, counts, counts);
    let path = write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-partial.jsonl",
        std::slice::from_ref(&good),
    );
    let mut cache = NativeCache::default();
    assert_eq!(f.usage_native(&mut cache)["daily"][0]["input"], 40);
    let mut lines = String::new();
    for bad in [
        json!({}),
        json!({"input_tokens": "broken","output_tokens": 20}),
        json!({"input_tokens": 5, "cached_input_tokens": 10, "output_tokens": 2}),
        json!({"input_tokens": 101, "cached_input_tokens": 61, "output_tokens": 18, "reasoning_output_tokens": -1}),
    ] {
        let mut row: Value = serde_json::from_str(&good).unwrap();
        row["payload"]["info"]["total_token_usage"] = bad;
        lines.push_str(&format!("{row}\n"));
    }
    lines.push_str(&format!("{good}\n"));
    lines.push_str(&token_count_line(ts, (200, 120, 0, 30, 10), counts));
    use std::io::Write;
    let mut file = fs::OpenOptions::new().append(true).open(&path).unwrap();
    file.write_all(lines.as_bytes()).unwrap();
    assert_eq!(f.usage_native(&mut cache)["daily"][0]["calls"], 1);
    file.write_all(b"\n").unwrap();
    let u = f.usage_native(&mut cache);
    let row = &u["daily"][0];
    assert_eq!(row["calls"], 2);
    assert_eq!(row["input"], 80);
    assert_eq!(row["cacheRead"], 120);
    assert_eq!(row["output"], 30);
    assert_eq!(row["reasoning"], 10);
}

#[test]
fn usage_retained_future_sessions_wait_for_their_start_without_being_lost() {
    let mut f = Fixture::new();
    f.add("saved", Some(2.0), "");
    assert_eq!(f.retained()["sessionCount"], 1);
    f.conn.execute("DELETE FROM sessions", []).unwrap();
    f.now -= DAY;
    let before = f.retained();
    assert_eq!(before["sessionCount"], 0);
    assert!(rows(&before, "sessions").is_empty());
    assert!(rows(&before, "daily").is_empty());
    assert!(rows(&before, "projects").is_empty());
    assert_eq!(before["days"][0]["date"], "2026-11-01");
    f.now += DAY;
    let replay = f.retained();
    assert_eq!(replay["daily"][0]["costUsd"], 2);
    assert_eq!(replay["sessions"][0]["id"], "saved");
}

#[test]
fn usage_rewritten_longer_jsonl_files_do_not_keep_pre_rotation_totals() {
    let f = Fixture::new();
    let mut cache = NativeCache::default();
    let ts = "2026-11-02T13:00:05Z";
    let old = (100, 50, 0, 10, 0);
    let new = (120, 60, 0, 30, 0);
    let codex = write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-rewrite.jsonl",
        &[token_count_line(ts, old, old)],
    );
    let claude = write_claude(
        &f.home,
        "main.jsonl",
        &[claude_entry("m", "r", "claude-opus-5-5")],
    );
    assert_eq!(f.usage_native(&mut cache)["sessionCount"], 2);

    // Truncate in place, then outgrow the old length before the next poll.
    fs::write(codex, format!("\n{}\n", token_count_line(ts, new, new))).unwrap();
    let mut replacement = claude_entry("different", "request", "claude-opus-5-5");
    replacement["message"]["usage"]["output_tokens"] = json!(20);
    fs::write(claude, format!("{replacement}\n")).unwrap();
    let refreshed = f.usage_native(&mut cache);
    let fresh = f.usage_native(&mut NativeCache::default());
    for (source, expected) in [("codex-cli", 30), ("claude-code", 20)] {
        let row = rows(&refreshed, "daily")
            .iter()
            .find(|r| r["source"] == source)
            .unwrap();
        assert_eq!(row["output"], expected, "{source}");
        assert_eq!(row["calls"], 1);
    }
    assert_eq!(refreshed, fresh);
}

#[test]
fn claude_resume_copy_does_not_double_count_after_original_is_pruned() {
    let f = Fixture::new();
    let model = "claude-opus-5-5";
    let user_a = json!({"type":"user","sessionId":"orig","timestamp":"2026-11-02T10:00:00Z"});
    let r1 = claude_entry("m1", "req1", model);
    let mut r1_copy = r1.clone();
    r1_copy["sessionId"] = json!("resumed");
    let mut r2 = claude_entry("m2", "req2", model);
    r2["sessionId"] = json!("resumed");
    r2["timestamp"] = json!("2026-11-02T10:02:00Z");

    let mut r1_copy2 = r1.clone();
    r1_copy2["sessionId"] = json!("resumed-twice");
    let mut r2_copy2 = r2.clone();
    r2_copy2["sessionId"] = json!("resumed-twice");
    let mut r3 = claude_entry("m3", "req3", model);
    r3["sessionId"] = json!("resumed-twice");
    r3["timestamp"] = json!("2026-11-02T10:03:00Z");

    let mut orig_entry = r1;
    orig_entry["sessionId"] = json!("orig");
    let orig_path = write_claude(&f.home, "orig.jsonl", &[user_a, orig_entry]);
    let resumed_path = write_claude(&f.home, "resumed.jsonl", &[r1_copy, r2]);
    let first = f.retained();
    assert_eq!(first["daily"][0]["calls"], 2);
    assert_eq!(first["daily"][0]["output"], 100);
    assert_eq!(first["sessionCount"], 2);

    // Prune original transcript while resumed copy survives; add a second resume.
    fs::remove_file(orig_path).unwrap();
    let _twice_path = write_claude(&f.home, "twice.jsonl", &[r1_copy2, r2_copy2, r3]);
    let second = f.retained();
    assert_eq!(second["daily"][0]["calls"], 3);
    assert_eq!(second["daily"][0]["output"], 150);
    assert_eq!(second["sessionCount"], 3);

    // Prune intermediate resumed transcript too; only the third copy remains.
    fs::remove_file(resumed_path).unwrap();
    let third = f.retained();
    assert_eq!(third["daily"][0]["calls"], 3);
    assert_eq!(third["daily"][0]["output"], 150);
    assert_eq!(third["sessionCount"], 3);

    // Sidecar index stores hashed keys only (no message/request IDs) with 0600 mode,
    // and unchanged refreshes preserve its inode and mtime.
    use std::os::unix::fs::MetadataExt;
    let index_path = f.home.join("ai-usage-ledger.json.claude-index.json");
    let raw = fs::read_to_string(&index_path).unwrap();
    for secret in ["m1", "req1", "m2", "req2", "m3", "req3"] {
        assert!(!raw.contains(secret), "index leaked {secret}");
    }
    let meta = fs::metadata(&index_path).unwrap();
    assert_eq!(meta.mode() & 0o777, 0o600);
    let stamp = (meta.ino(), meta.modified().unwrap());
    assert_eq!(f.retained(), third);
    let after = fs::metadata(&index_path).unwrap();
    assert_eq!((after.ino(), after.modified().unwrap()), stamp);
}

#[test]
fn claude_resume_copy_claims_response_if_original_stays_live_without_it() {
    let f = Fixture::new();
    let model = "claude-opus-5-5";
    let mut r1 = claude_entry("m1", "req1", model);
    r1["sessionId"] = json!("orig");
    let mut r1_copy = r1.clone();
    r1_copy["sessionId"] = json!("resumed");
    let mut r_new = claude_entry("m-new", "req-new", model);
    r_new["sessionId"] = json!("orig");
    r_new["timestamp"] = json!("2026-11-02T10:04:00Z");

    let orig_path = write_claude(&f.home, "orig.jsonl", &[r1]);
    let _resumed_path = write_claude(&f.home, "resumed.jsonl", &[r1_copy]);
    assert_eq!(f.retained()["daily"][0]["calls"], 1);

    // Rewriting orig so it remains live with a different response releases m1/req1.
    fs::write(&orig_path, format!("{r_new}\n")).unwrap();
    let refreshed = f.retained();
    assert_eq!(refreshed["daily"][0]["calls"], 2);
    assert_eq!(refreshed["sessionCount"], 2);
}

#[test]
fn usage_truncated_payload_keeps_exact_range_totals_and_high_cost_rows() {
    let f = Fixture::new();
    f.extend();
    f.conn.execute_batch("BEGIN").unwrap();
    // 3,005 low-cost high-output rows so the 3,000-row cap overflows.
    for i in 0..3005 {
        f.add(&format!("bulk-{i}"), Some(0.001), "");
        f.conn
            .execute(
                "UPDATE sessions SET model=?2, billing_provider='anthropic', started_at=?3, output_tokens=5000, cache_read_tokens=100 WHERE id=?1",
                params![format!("bulk-{i}"), format!("m-{i}"), f.now - f64::from(i % 20) * 86400.0 - 60.0],
            )
            .unwrap();
    }
    // One older low-output, high-cache, expensive OpenRouter session that an output-only
    // truncation would drop completely.
    f.add("whale", Some(42.0), "");
    f.conn
        .execute(
            "UPDATE sessions SET model='expensive-low-out', billing_provider='openrouter', started_at=?1, output_tokens=1, cache_read_tokens=500000, cost_status='actual' WHERE id='whale'",
            params![f.now - 45.0 * 86400.0],
        )
        .unwrap();
    f.conn.execute_batch("COMMIT").unwrap();

    let u = f.usage();
    assert_eq!(u["rowsTruncated"], true);
    let expected_cost = 3005.0 * 0.001 + 42.0;
    let expected_cache = 3005.0 * 100.0 + 500_000.0;
    let range_all = u["rangeTotals"]["all"]
        .as_array()
        .expect("truncated payload must include exact rangeTotals");
    let sum_f = |k: &str| range_all.iter().filter_map(|r| r[k].as_f64()).sum::<f64>();
    assert!(
        (sum_f("costUsd") - expected_cost).abs() < 1e-4,
        "cost={}",
        sum_f("costUsd")
    );
    assert_eq!(sum_f("cacheRead") as i64, expected_cache as i64);
    assert_eq!(sum_f("sessions") as i64, 3006);
    assert!(range_all
        .iter()
        .any(|r| r["provider"] == "openrouter" && r["costUsd"] == 42.0));
    assert!(
        rows(&u, "daily")
            .iter()
            .any(|r| r["model"] == "expensive-low-out"),
        "expensive low-output row should not be evicted by output-only truncation"
    );
}

#[test]
fn usage_epoch_zero_session_does_not_overflow_date_axis() {
    let f = Fixture::new();
    f.add("epoch", Some(1.0), "started_at=0");
    f.add("now", Some(2.0), "");
    let r = f.read();
    assert_eq!(
        r["available"], true,
        "epoch-zero session must not fail payload size bound: {r}"
    );
    assert!(python_json_len(&r) < OUTPUT_LIMIT);
}

#[test]
fn usage_redacts_credentials_and_home_paths_from_free_text() {
    let f = Fixture::new();
    f.extend();
    let tok_prefix = concat!("sk", "-ant-api03");
    let tok_secret = "SECRET1234567890";
    let linux_home = format!("/{}/alice", "home");
    let mac_home = format!("/{}/bob", "Users");
    let jwt = "eyJhbGciOiJIUzI1NiJ9.abc.def";
    let api_val = "MYSECRETKEY999";

    f.add("hermes-leak", Some(1.0), "cwd=NULL");
    f.conn
        .execute(
            "UPDATE sessions SET title=?1 WHERE id='hermes-leak'",
            params![format!(
                "curl --token {tok_prefix}-{tok_secret} {linux_home}/private/key.pem"
            )],
        )
        .unwrap();
    f.add("hermes-clean", Some(1.0), "cwd='/work/repo'");
    f.conn
        .execute(
            "UPDATE sessions SET title='Implement Monolith AI Stats overhaul' WHERE id='hermes-clean'",
            [],
        )
        .unwrap();
    let ts = "2026-11-02T14:30:00Z";
    write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-redact.jsonl",
        &[
            json!({"timestamp":ts,"type":"session_meta","payload":{"id":"codex-leak","title":format!("Debug Bearer {jwt} in {linux_home}/work")}}).to_string(),
            token_count_line(ts, (100, 0, 0, 10, 0), (100, 0, 0, 10, 0)),
        ],
    );
    let agy = f.home.join(".gemini/antigravity-cli");
    create_synthetic_agy_db(
        &agy,
        &AgySpec {
            cid: "agy-leak",
            started_s: f.now as u64 - 120,
            last_s: f.now as u64 - 60,
            workspace_uri: "file:///tmp/proj",
            source_enum: 17,
            generations: &[AgyGen {
                m_enum: 1525,
                model: "gemini-4-hydrogen",
                traj_src: "CORTEX_TRAJECTORY_SOURCE_CLI",
                input: 100,
                output: 10,
                cache_read: 0,
                reasoning: 0,
                rid: "rid-redact",
            }],
            extra_steps: &[],
        },
    );
    let agy_conn = Connection::open(agy.join("conversation_summaries.db")).unwrap();
    agy_conn
        .execute_batch("CREATE TABLE conversation_summaries (conversation_id TEXT, title TEXT, preview TEXT, workspace_uris TEXT, source TEXT, raw_summary BLOB);")
        .unwrap();
    agy_conn
        .execute(
            "INSERT INTO conversation_summaries VALUES ('agy-leak','',?1,'[]','CLI',NULL)",
            params![format!("Use api_key={api_val} from {mac_home}/creds")],
        )
        .unwrap();

    let u = f.retained();
    let ipc = u.to_string();
    let ledger = fs::read_to_string(f.ledger_path()).unwrap();
    for secret in [
        tok_prefix,
        tok_secret,
        linux_home.as_str(),
        "eyJhbGciOiJIUzI1NiJ9",
        api_val,
        mac_home.as_str(),
    ] {
        assert!(!ipc.contains(secret), "IPC leaked {secret}: {ipc}");
        assert!(!ledger.contains(secret), "ledger leaked {secret}: {ledger}");
    }
    let clean = rows(&u, "sessions")
        .iter()
        .find(|s| s["id"] == "hermes-clean")
        .unwrap();
    assert_eq!(clean["title"], "Implement Monolith AI Stats overhaul");
}

#[test]
fn usage_codex_omitted_or_decreasing_optional_counter_does_not_reset_baseline() {
    let f = Fixture::new();
    let ts = "2026-11-02T14:30:00Z";
    let ev1 = json!({
        "timestamp": ts,
        "type": "event_msg",
        "payload": {
            "type": "token_count",
            "info": {
                "total_token_usage": {
                    "input_tokens": 1000,
                    "cached_input_tokens": 800,
                    "output_tokens": 100,
                    "reasoning_output_tokens": 50
                }
            }
        }
    })
    .to_string();
    // Optional counters omitted on event 2 while primary counters advance monotonically.
    let ev2 = json!({
        "timestamp": ts,
        "type": "event_msg",
        "payload": {
            "type": "token_count",
            "info": {
                "total_token_usage": {
                    "input_tokens": 1100,
                    "output_tokens": 120
                }
            }
        }
    })
    .to_string();
    // Optional counters return on event 3.
    let ev3 = json!({
        "timestamp": ts,
        "type": "event_msg",
        "payload": {
            "type": "token_count",
            "info": {
                "total_token_usage": {
                    "input_tokens": 1200,
                    "cached_input_tokens": 900,
                    "output_tokens": 150,
                    "reasoning_output_tokens": 70
                }
            }
        }
    })
    .to_string();
    // Extreme near-u64::MAX values across a reset must saturate instead of panicking or wrapping.
    let big1 = json!({
        "timestamp": ts,
        "type": "event_msg",
        "payload": {
            "type": "token_count",
            "info": {
                "total_token_usage": {
                    "input_tokens": u64::MAX - 10,
                    "cached_input_tokens": 0,
                    "output_tokens": u64::MAX - 5
                }
            }
        }
    })
    .to_string();
    let big2 = json!({
        "timestamp": ts,
        "type": "event_msg",
        "payload": {
            "type": "token_count",
            "info": {
                "total_token_usage": {
                    "input_tokens": 100,
                    "cached_input_tokens": 0,
                    "output_tokens": 50
                }
            }
        }
    })
    .to_string();

    write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-opt.jsonl",
        &[
            json!({"timestamp":ts,"type":"session_meta","payload":{"id":"opt-test"}}).to_string(),
            json!({"timestamp":ts,"type":"turn_context","payload":{"model":"gpt-6.2-sol"}})
                .to_string(),
            ev1,
            ev2,
            ev3,
        ],
    );
    write_codex_rollout(
        &f.home,
        "2026/11/02",
        "rollout-big.jsonl",
        &[
            json!({"timestamp":ts,"type":"session_meta","payload":{"id":"big-test"}}).to_string(),
            json!({"timestamp":ts,"type":"turn_context","payload":{"model":"gpt-6.1-sol"}})
                .to_string(),
            big1,
            big2,
        ],
    );
    let u = f.usage_native(&mut NativeCache::default());
    let opt = rows(&u, "daily")
        .iter()
        .find(|r| r["model"] == "gpt-6.2-sol")
        .unwrap();
    assert_eq!(opt["input"], 300);
    assert_eq!(opt["cacheRead"], 900);
    assert_eq!(opt["output"], 150);
    assert_eq!(opt["reasoning"], 70);
    let big = rows(&u, "daily")
        .iter()
        .find(|r| r["model"] == "gpt-6.1-sol")
        .unwrap();
    assert_eq!(big["calls"], 2);
}
