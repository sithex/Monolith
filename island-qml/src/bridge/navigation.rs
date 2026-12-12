// Presentation hints for page changes while the island is Large. The hint says where the
// change came from (a side button, a clicked tile or link, Back, arrow/wheel paging or a swipe)
// so the stage can pick the iris origin and the travel direction. The hint never decides
// whether a transition runs; the view change itself does.
use crate::core::contract::workspace::LayoutSide;
use crate::core::state::machine::SidePageTrigger;
use std::sync::Mutex;
use std::time::{Duration, Instant};

/// A hint older than this belongs to a navigation that never changed the view.
const HINT_TTL: Duration = Duration::from_millis(1500);

#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct NavHint {
    kind: &'static str,
    x: f64,
    y: f64,
    dragged: bool,
    at: Instant,
}

/// What the Qt side receives with `prepare_page_transition`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct PageMarker {
    pub(super) x: f64,
    pub(super) y: f64,
    pub(super) kind: &'static str,
    pub(super) dragged: bool,
}

static NAV_HINT: Mutex<Option<NavHint>> = Mutex::new(None);

/// Kinds a click site may announce. Anything else is ignored.
pub(super) fn click_kind(kind: &str) -> Option<&'static str> {
    match kind {
        "forward" => Some("forward"),
        "back" => Some("back"),
        _ => None,
    }
}

pub(super) fn set_nav_hint(kind: &'static str, x: f64, y: f64, dragged: bool) {
    if let Ok(mut slot) = NAV_HINT.lock() {
        *slot = Some(NavHint {
            kind,
            x,
            y,
            dragged,
            at: Instant::now(),
        });
    }
}

/// Records a hint only when no fresh one is pending (a click site may have set a richer one).
pub(super) fn default_nav_hint(kind: &'static str) {
    if let Ok(mut slot) = NAV_HINT.lock() {
        if slot.is_none_or(|h| h.at.elapsed() > HINT_TTL) {
            *slot = Some(NavHint {
                kind,
                x: -1.0,
                y: -1.0,
                dragged: false,
                at: Instant::now(),
            });
        }
    }
}

#[cfg(test)]
pub(super) fn clear_nav_hint() {
    if let Ok(mut slot) = NAV_HINT.lock() {
        *slot = None;
    }
}

/// Consumes the pending hint if it is still fresh.
pub(super) fn take_nav_hint() -> Option<NavHint> {
    let hint = NAV_HINT.lock().ok()?.take()?;
    (hint.at.elapsed() <= HINT_TTL).then_some(hint)
}

/// Decides the marker for one state delivery. `navigated` is true when the view changed while
/// the island was already Large. A side-button trigger wins; otherwise the click/paging hint;
/// otherwise a plain forward navigation with no origin.
pub(super) fn page_transition_marker(
    navigated: bool,
    side: Option<SidePageTrigger>,
    hint: Option<NavHint>,
) -> Option<PageMarker> {
    if !navigated {
        return None;
    }
    if let Some(trigger) = side {
        return Some(PageMarker {
            x: trigger.x,
            y: trigger.y,
            kind: match trigger.side {
                LayoutSide::Left => "left",
                LayoutSide::Right => "right",
                LayoutSide::Bottom => "bottom",
            },
            dragged: false,
        });
    }
    Some(match hint {
        Some(h) => PageMarker {
            x: h.x,
            y: h.y,
            kind: h.kind,
            dragged: h.dragged,
        },
        None => PageMarker {
            x: -1.0,
            y: -1.0,
            kind: "forward",
            dragged: false,
        },
    })
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    fn hint(kind: &'static str, dragged: bool) -> NavHint {
        NavHint {
            kind,
            x: 10.0,
            y: 20.0,
            dragged,
            at: Instant::now(),
        }
    }

    #[test]
    fn no_marker_unless_the_view_changed_while_large() {
        assert_eq!(page_transition_marker(false, None, None), None);
        let trigger = SidePageTrigger {
            x: 1.0,
            y: 2.0,
            side: LayoutSide::Left,
        };
        assert_eq!(page_transition_marker(false, Some(trigger), None), None);
        assert_eq!(
            page_transition_marker(false, None, Some(hint("back", false))),
            None
        );
    }

    #[test]
    fn side_trigger_keeps_the_clicked_side() {
        for (side, kind) in [
            (LayoutSide::Left, "left"),
            (LayoutSide::Right, "right"),
            (LayoutSide::Bottom, "bottom"),
        ] {
            let m = page_transition_marker(
                true,
                Some(SidePageTrigger {
                    x: 3.0,
                    y: 4.0,
                    side,
                }),
                Some(hint("back", false)),
            )
            .unwrap();
            assert_eq!((m.kind, m.x, m.y, m.dragged), (kind, 3.0, 4.0, false));
        }
    }

    #[test]
    fn hints_carry_direction_origin_and_drag() {
        let m = page_transition_marker(true, None, Some(hint("back", false))).unwrap();
        assert_eq!((m.kind, m.x, m.y, m.dragged), ("back", 10.0, 20.0, false));
        let m = page_transition_marker(true, None, Some(hint("next", true))).unwrap();
        assert_eq!((m.kind, m.dragged), ("next", true));
    }

    #[test]
    fn unhinted_navigation_defaults_to_forward_without_an_origin() {
        let m = page_transition_marker(true, None, None).unwrap();
        assert_eq!(
            (m.kind, m.x, m.y, m.dragged),
            ("forward", -1.0, -1.0, false)
        );
    }

    // Wait for the other test's entire clear/set/take sequence to finish.
    // The production lock protects only one operation at a time.
    async fn hint_fixture() -> tokio::sync::MutexGuard<'static, ()> {
        static FIXTURE: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
        tokio::time::timeout(Duration::from_secs(2), FIXTURE.lock())
            .await
            .expect("navigation hint fixture did not become idle")
    }

    #[tokio::test]
    async fn hints_are_single_use_and_expire() {
        let _fixture = hint_fixture().await;
        clear_nav_hint();
        set_nav_hint("forward", 1.0, 2.0, false);
        assert_eq!(take_nav_hint().map(|h| h.kind), Some("forward"));
        assert_eq!(take_nav_hint(), None);
        if let Ok(mut slot) = NAV_HINT.lock() {
            let mut stale = hint("back", false);
            stale.at = Instant::now() - HINT_TTL - Duration::from_millis(50);
            *slot = Some(stale);
        }
        assert_eq!(take_nav_hint(), None);
    }

    #[tokio::test]
    async fn default_hint_does_not_replace_a_fresh_click_hint() {
        let _fixture = hint_fixture().await;
        clear_nav_hint();
        set_nav_hint("back", 5.0, 6.0, false);
        default_nav_hint("back");
        let h = take_nav_hint().unwrap();
        assert_eq!((h.x, h.y), (5.0, 6.0));
        default_nav_hint("back");
        assert_eq!(take_nav_hint().map(|h| h.x), Some(-1.0));
    }

    #[test]
    fn only_forward_and_back_are_click_kinds() {
        assert_eq!(click_kind("forward"), Some("forward"));
        assert_eq!(click_kind("back"), Some("back"));
        assert_eq!(click_kind("next"), None);
        assert_eq!(click_kind("left"), None);
    }
}
