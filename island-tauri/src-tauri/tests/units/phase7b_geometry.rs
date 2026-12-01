//! Focused, display-free Phase 7b geometry tests. No Plasma, GUI window, or live data access.
use hermes_island_lib::{
    contract::{modules::Registry, settings::ObjectOnly, workspace::*},
    integrations::plasma::anchor::{Anchor, Rect},
    services::workspace::WorkspaceService,
    window::placement::over_panel,
};
use std::{
    fs,
    path::PathBuf,
    sync::atomic::{AtomicU32, Ordering},
};

fn anchor() -> Anchor {
    Anchor {
        output: "fixture".into(),
        panel: 1,
        widget: 2,
        native: true,
        center: 800.0,
        top: 0.0,
        panel_height: 40.0,
        left: 0.0,
        screen_width: 1600.0,
        screen_height: 1000.0,
        screen: Rect {
            x: 0.0,
            y: 0.0,
            width: 1600.0,
            height: 1000.0,
        },
        pill: Rect {
            x: 725.0,
            y: 4.0,
            width: 150.0,
            height: 32.0,
        },
        pill_radius: 16.0,
    }
}
#[test]
fn overlap_window_starts_at_panel_top_while_historical_below_panel_placement_is_unchanged() {
    let a = anchor();
    let over = over_panel(&a, 1180, 820).unwrap();
    assert_eq!(
        (over.x, over.y, over.width, over.height),
        (210, 0, 1180, 820)
    );
    let below =
        hermes_island_lib::integrations::plasma::anchor::below_panel(&a, 1180, 820).unwrap();
    assert_eq!((below.x, below.y), (210, 40));
}
#[test]
fn overlap_placement_clamps_small_negative_origin_monitor_and_keeps_exact_pill_coordinates() {
    let mut a = anchor();
    a.screen = Rect {
        x: -400.0,
        y: -100.0,
        width: 600.0,
        height: 400.0,
    };
    a.top = -100.0;
    a.center = -300.0;
    a.pill = Rect {
        x: -375.0,
        y: -96.0,
        width: 150.0,
        height: 32.0,
    };
    let p = over_panel(&a, 1180, 820).unwrap();
    assert_eq!((p.x, p.y, p.width, p.height), (-400, -100, 600, 400));
    assert_eq!(
        (a.pill.x - f64::from(p.x), a.pill.y - f64::from(p.y)),
        (25.0, 4.0)
    );
    a.pill.x = -401.0;
    assert!(over_panel(&a, 1180, 820).is_err());
}
struct Scratch(PathBuf);
impl Scratch {
    fn new() -> Self {
        static NEXT: AtomicU32 = AtomicU32::new(0);
        let path = PathBuf::from(
            std::env::var_os("TMPDIR").unwrap_or_else(|| panic!("private TMPDIR required")),
        )
        .join(format!(
            "phase7b-geometry-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        fs::create_dir_all(&path).unwrap_or_else(|e| panic!("create geometry scratch: {e}"));
        Self(path)
    }
}
impl Drop for Scratch {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.0).unwrap_or_else(|e| panic!("remove geometry scratch: {e}"));
    }
}
#[test]
fn max_diameter_gap_editor_fits_every_slot_and_preserves_short_island_gap_after_uniform_scaling() {
    let dir = Scratch::new();
    let service = WorkspaceService::new(dir.0.clone(), Registry::defaults()).unwrap();
    service
        .layout_command(LayoutOp::Diameter { diameter: 56.0 })
        .unwrap();
    service.layout_command(LayoutOp::Gap { gap: 24.0 }).unwrap();
    for (width, height) in [(400.0, 280.0), (220.0, 180.0)] {
        let g = service
            .layout_geometry(LayoutGeometryQuery {
                island: ObjectOnly(LayoutRect {
                    x: 70.0,
                    y: 20.0,
                    width: 100.0,
                    height: 20.0,
                }),
                viewport_width: width,
                viewport_height: height,
                include_empty: true,
            })
            .unwrap();
        let all = g
            .buttons
            .iter()
            .chain(g.empty_slots.iter())
            .collect::<Vec<_>>();
        // Only slots that fit this 100x20 island are offered (one per side column, one bottom),
        // plus the occupied defaults; the editor no longer lists every slot regardless of size.
        assert_eq!(all.len(), 5);
        for b in &all {
            assert!(
                b.rect.x >= 0.0
                    && b.rect.y >= 0.0
                    && b.rect.x + b.rect.width <= width + 1e-9
                    && b.rect.y + b.rect.height <= height + 1e-9
            );
        }
        let d = all[0].rect.width;
        let scale = d / 56.0;
        let bottom = all
            .iter()
            .filter(|b| b.side != LayoutSide::Bottom)
            .map(|b| b.rect.y + b.rect.height)
            .fold(g.island.y + g.island.height, f64::max);
        for b in all.iter().filter(|b| b.side == LayoutSide::Bottom) {
            assert!((b.rect.y - bottom - 24.0 * scale).abs() < 1e-8);
        }
    }
}
