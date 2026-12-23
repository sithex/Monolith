//! When an event counts as soon (`integrations::calendar::soon`), with the time passed in.
#![allow(clippy::unwrap_used)]
use monolith_core::{
    contract::apps::{AgendaRow, CalendarSource},
    integrations::calendar::soon::{Plan, Soon, WallTimer, LEAD_S},
    runtime::block_on,
};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const NOON: f64 = 1_800_000_000.0;
const QUIET: Plan = Plan {
    due: false,
    next: None,
};

fn event(uid: &str, start_s: f64) -> AgendaRow {
    AgendaRow {
        uid: uid.into(),
        summary: String::new(),
        location: None,
        start_s,
        end_s: start_s + 3600.0,
        all_day: false,
        source: CalendarSource::Local,
        read_only: false,
    }
}

#[test]
fn waits_for_five_minutes_before_the_start_and_is_due_once() {
    let agenda = [event("later", NOON + 7200.0), event("first", NOON)];
    let mut soon = Soon::default();
    let wait = soon.plan(&agenda, NOON - 3600.0);
    assert_eq!(
        wait,
        Plan {
            due: false,
            next: Some(NOON - LEAD_S)
        }
    );
    // Woken early by an agenda change: still not due, same deadline.
    assert_eq!(soon.plan(&agenda, NOON - LEAD_S - 0.001), wait);
    let second = NOON + 7200.0 - LEAD_S;
    let next = Some(second);
    assert_eq!(soon.plan(&agenda, NOON - LEAD_S), Plan { due: true, next });
    assert_eq!(soon.plan(&agenda, NOON - 10.0), Plan { due: false, next });
    assert_eq!(
        soon.plan(&agenda, second),
        Plan {
            due: true,
            next: None
        }
    );
    assert_eq!(soon.plan(&agenda, NOON + 7199.0), QUIET);
}

#[test]
fn an_event_already_inside_the_window_is_due_at_once() {
    let mut soon = Soon::default();
    let agenda = [event("a", NOON), event("b", NOON + 60.0)];
    let plan = soon.plan(&agenda, NOON - 60.0);
    assert_eq!(
        plan,
        Plan {
            due: true,
            next: None
        },
        "two events, one cue"
    );
    assert_eq!(soon.plan(&agenda, NOON - 59.0), QUIET);
}

#[test]
fn all_day_and_started_events_are_never_due() {
    let mut whole_day = event("holiday", NOON);
    whole_day.all_day = true;
    let agenda = [
        whole_day,
        event("running", NOON - 60.0),
        event("now", NOON - 1.0),
    ];
    let mut soon = Soon::default();
    for now in [NOON - 1.0, NOON, NOON + 60.0] {
        assert_eq!(soon.plan(&agenda, now), QUIET);
    }
}

#[test]
fn each_occurrence_and_each_new_start_time_is_due_once() {
    let day = 86_400.0;
    let mut soon = Soon::default();
    let series = [event("standup", NOON), event("standup", NOON + day)];
    assert!(soon.plan(&series, NOON - 200.0).due);
    assert!(!soon.plan(&series, NOON + day - LEAD_S - 1.0).due);
    assert!(soon.plan(&series, NOON + day - LEAD_S).due);

    // Moved to later: announced again for the new time. Removed (cancelled): no deadline left.
    let moved = [event("standup", NOON + day + 1800.0)];
    let plan = soon.plan(&moved, NOON + day - 100.0);
    assert_eq!(plan.next, Some(NOON + day + 1800.0 - LEAD_S));
    assert_eq!(soon.plan(&[], NOON + day - 99.0), QUIET);
}

#[test]
fn a_suspend_or_a_changed_clock_neither_repeats_nor_invents_an_event() {
    let agenda = [event("a", NOON), event("b", NOON + 7200.0)];
    let mut soon = Soon::default();
    // Asleep from an hour before until after the start: too late for `a`.
    assert!(!soon.plan(&agenda, NOON - 3600.0).due);
    assert!(!soon.plan(&agenda, NOON + 5.0).due);
    // Resumed inside the window of `b`: due at once.
    assert!(soon.plan(&agenda, NOON + 7000.0).due);
    // Clock set back two minutes, then an hour: `b` was announced already.
    assert!(!soon.plan(&agenda, NOON + 6980.0).due);
    assert!(!soon.plan(&agenda, NOON + 3400.0).due);
    assert!(!soon.plan(&agenda, NOON + 7000.0).due);
}

#[test]
fn the_wall_timer_ends_after_its_time_and_can_be_set_again() {
    let now = || {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_secs_f64()
    };
    block_on(async {
        let timer = WallTimer::new().unwrap();
        // Set far ahead, then given up for an earlier time, as after an agenda change.
        let far = timer.until(now() + 3600.0);
        assert!(tokio::time::timeout(Duration::from_millis(20), far)
            .await
            .is_err());
        for wait in [0.15, -5.0] {
            let (at, begun) = (now() + wait, Instant::now());
            tokio::time::timeout(Duration::from_secs(5), timer.until(at))
                .await
                .unwrap()
                .unwrap();
            assert!(now() >= at);
            assert!(begun.elapsed() < Duration::from_secs(4));
        }
    });
}
