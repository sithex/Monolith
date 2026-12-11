// Tests for shell geometry, swipe physics, and animation behavior.

use super::*;
use crate::core::contract::workspace::{LayoutButton, LayoutModel};

#[test]
fn side_withdrawal_uses_css_ease_out() {
    assert_eq!(remaining_ease_out(0.0), 1.0);
    assert!((remaining_ease_out(0.5) - 0.034).abs() < 0.005);
    assert!(remaining_ease_out(0.75) < 0.005);
    assert_eq!(remaining_ease_out(1.0), 0.0);
}

fn test_layout() -> LayoutChanged {
    LayoutChanged {
        rev: 1,
        unchanged_sizing: true,
        layout: LayoutModel {
            version: 1,
            preset: LayoutPreset::Compact {},
            button_diameter: 38.0,
            gap: 10.0,
            buttons: vec![
                LayoutButton {
                    id: "apps".into(),
                    side: LayoutSide::Left,
                    slot: 0,
                    action: LayoutAction::AppGrid {},
                    label: None,
                },
                LayoutButton {
                    id: "dnd".into(),
                    side: LayoutSide::Right,
                    slot: 0,
                    action: LayoutAction::ToggleDnd {},
                    label: None,
                },
            ],
        },
    }
}

#[test]
fn side_rects_and_fit_surface_match_geometry_ts() {
    let layout = test_layout().layout;
    let island = RectF {
        x: 410.0,
        y: 4.0,
        width: 360.0,
        height: 420.0,
    };
    let rects = side_rects(&layout, island);
    assert_eq!(rects.len(), 2);
    assert_eq!(rects[0].rect.x, 410.0 - 10.0 - 38.0);
    assert_eq!(rects[1].rect.x, 410.0 + 360.0 + 10.0);

    let fit = fit_surface(360.0, 420.0, 1180.0, 800.0, Some(&layout));
    assert_eq!(fit.button_scale, 1.0);
    assert_eq!(fit.width, 360.0);

    let tight = fit_surface(600.0, 600.0, 320.0, 240.0, Some(&layout));
    assert!(tight.width < 320.0);
}

#[test]
fn side_back_for_returns_previous_page_only_for_page_buttons() {
    assert_eq!(
        side_back_for(
            &LayoutAction::AppGrid {},
            IslandView::Launcher,
            Some(IslandView::Terminal)
        ),
        Some(IslandView::Terminal)
    );
    assert_eq!(
        side_back_for(
            &LayoutAction::ToggleDnd {},
            IslandView::Launcher,
            Some(IslandView::Terminal)
        ),
        None
    );
    assert_eq!(
        side_back_for(
            &LayoutAction::AppGrid {},
            IslandView::Terminal,
            Some(IslandView::Terminal)
        ),
        None
    );
}

#[test]
fn shell_animator_opens_emits_union_geometry_and_releases_blur_after_80ms() {
    let pill = RoundedRect {
        x: 515.0,
        y: 4.0,
        width: 150.0,
        height: 36.0,
        radius: 18.0,
    };
    let state = IslandState {
        rev: 1,
        mode: IslandMode::Still,
        view: IslandView::Terminal,
        hover_cause: None,
        dnd: false,
        unread: 0,
        terminal_started: false,
        game_mode: false,
        fullscreen: false,
    };
    let settings = Settings::default();
    let layout = test_layout();
    let launcher = LauncherChanged {
        rev: 1,
        editing: false,
        items: vec![],
    };
    let mut anim = ShellAnimator::new(
        state,
        settings,
        layout,
        launcher,
        Some(pill),
        "DP-1".into(),
        1180.0,
        800.0,
        1.0,
    );
    let init = anim.step(0.016);
    assert!(init.arrived);
    assert_eq!(init.hand_off_fade, 0.0);

    // Open to Large (terminal)
    let mut open = anim.state.clone();
    open.rev = 2;
    open.mode = IslandMode::Large;
    open.view = IslandView::Terminal;
    anim.set_state(open);

    let mut last = anim.step(0.016);
    let mut latest_report = last.geometry_report.clone();
    for _ in 0..80 {
        last = anim.step(0.016);
        if let Some(r) = last.geometry_report.clone() {
            latest_report = Some(r);
        }
        if !last.animating {
            break;
        }
    }
    assert!(!last.arrived);
    assert!(last.side_interactive);
    let report = latest_report.unwrap();
    assert!(report.settled, "final open report must be settled");
    assert_eq!(report.rects.len(), 3, "open island + 2 side buttons");

    // Close back to Still: blur holds unsettled for BLUR_RELEASE_MS then settles
    let mut close = anim.state.clone();
    close.rev = 3;
    close.mode = IslandMode::Still;
    anim.set_state(close);
    let open_width = anim.width_spring.value;
    let open_height = anim.height_spring.value;
    let immediate = anim.step(0.016);
    assert!(!anim.side_interactive);
    assert!(anim.side_progress < 1.0);
    // A second snapshot while the close is in flight must not erase the 70 ms lead.
    anim.set_state(anim.state.clone());
    let _ = anim.step(0.050);
    assert_eq!(anim.width_spring.value, open_width);
    assert_eq!(anim.height_spring.value, open_height);
    let after_release = anim.step(0.044);
    assert!(anim.width_spring.value < open_width);
    assert!(anim.height_spring.value < open_height);
    assert!(anim.side_progress < f64::EPSILON);
    assert!(!anim.step(0.0).arrived);
    assert!(immediate.geometry_report.is_some_and(|r| !r.settled));
    assert!(
        after_release.geometry_report.is_some_and(|r| r.settled),
        "settled report must fire after BLUR_RELEASE_MS"
    );
}

#[test]
fn view_pager_swipe_and_next_view_match_ts() {
    let mut s = Settings::default();
    s.hardware_monitor = true;
    let views = visible_views(&s);
    assert_eq!(
        next_view(IslandView::Terminal, 1, &views),
        Some(IslandView::Monitor)
    );
    assert_eq!(next_view(IslandView::Terminal, -1, &views), None);
    assert_eq!(swipe_direction(-180.0, 2.0, 300.0, 0.0, 0, 4), 1);
    assert_eq!(swipe_direction(-20.0, 2.0, 300.0, -0.5, 0, 4), 1);
    assert_eq!(swipe_direction(-180.0, 0.0, 300.0, 0.0, 0, 4), 1);
    assert!(swipe_offset(100.0, 0, 4, 300.0) < 100.0);
    let v1 = update_drag_velocity(0.0, 100.0, 110.0, 10.0);
    assert!((v1 - 0.7).abs() < 1e-9);
    let v2 = update_drag_velocity(v1, 110.0, 110.0, 0.0);
    assert_eq!(v2, v1);
}

#[test]
fn side_buttons_and_views_json_dedup_across_open_close() {
    let state = IslandState {
        rev: 1,
        mode: IslandMode::Still,
        view: IslandView::Terminal,
        hover_cause: None,
        dnd: false,
        unread: 0,
        terminal_started: false,
        game_mode: false,
        fullscreen: false,
    };
    let settings = Settings::default();
    let layout = test_layout();
    let launcher = LauncherChanged {
        rev: 1,
        editing: false,
        items: vec![],
    };
    let mut anim = ShellAnimator::new(
        state,
        settings.clone(),
        layout,
        launcher,
        None,
        String::new(),
        1280.0,
        800.0,
        1.0,
    );

    let init_views_rev = anim.views_rev();
    let mut prev_side_rev = 0;
    let mut side_rev_changes = 0_u32;
    let mut total_steps = 0_u32;

    // 1. Open Large
    let mut open = anim.state.clone();
    open.rev = 2;
    open.mode = IslandMode::Large;
    open.view = IslandView::Terminal;
    anim.set_state(open);

    for _ in 0..100 {
        let f = anim.step(1.0 / 60.0);
        total_steps += 1;
        assert_eq!(anim.views_rev(), init_views_rev);
        if f.side_buttons_rev != prev_side_rev {
            prev_side_rev = f.side_buttons_rev;
            side_rev_changes += 1;
        }
        // Verify side_buttons_json parses cleanly and matches sides_visible
        let parsed: Vec<serde_json::Value> =
            serde_json::from_str(anim.side_buttons_json()).unwrap();
        if anim.state.mode != IslandMode::Large && anim.side_progress <= 0.001 {
            assert!(parsed.is_empty());
        } else {
            assert_eq!(parsed.len(), 2);
            assert_eq!(parsed[0]["id"], "apps");
            assert_eq!(parsed[1]["id"], "dnd");
        }
        if !f.animating {
            break;
        }
    }
    let open_settled_rev = prev_side_rev;
    // Repeated settled steps must not bump side_buttons_rev or views_rev
    for _ in 0..10 {
        let f = anim.step(1.0 / 60.0);
        total_steps += 1;
        assert_eq!(f.side_buttons_rev, open_settled_rev);
        assert_eq!(anim.views_rev(), init_views_rev);
    }

    // 2. Close back to Still
    let mut close = anim.state.clone();
    close.rev = 3;
    close.mode = IslandMode::Still;
    anim.set_state(close);
    for _ in 0..100 {
        let f = anim.step(1.0 / 60.0);
        total_steps += 1;
        assert_eq!(anim.views_rev(), init_views_rev);
        if f.side_buttons_rev != prev_side_rev {
            prev_side_rev = f.side_buttons_rev;
            side_rev_changes += 1;
        }
        if !f.animating {
            break;
        }
    }
    assert_eq!(anim.side_buttons_json(), "[]");
    // Views rev never changed during open+close; side_buttons_rev skipped all
    // static/empty/frost/settled frames (way fewer updates than total_steps).
    assert_eq!(anim.views_rev(), init_views_rev);
    assert!(
        side_rev_changes < total_steps,
        "expected fewer side_buttons_json updates ({side_rev_changes}) than steps ({total_steps})"
    );
    // Unrelated settings change must also NOT bump views_rev
    let mut same_views_settings = settings;
    same_views_settings.hover_delay = 250.0;
    anim.set_settings(same_views_settings);
    assert_eq!(anim.views_rev(), init_views_rev);
}

#[test]
fn docked_extension_joins_the_large_geometry_report_only() {
    let state = IslandState {
        rev: 1,
        mode: IslandMode::Large,
        view: IslandView::Settings,
        hover_cause: None,
        dnd: false,
        unread: 0,
        terminal_started: false,
        game_mode: false,
        fullscreen: false,
    };
    let launcher = LauncherChanged {
        rev: 1,
        editing: false,
        items: vec![],
    };
    let mut anim = ShellAnimator::new(
        state,
        Settings::default(),
        test_layout(),
        launcher,
        None,
        String::new(),
        1280.0,
        800.0,
        1.0,
    );
    let settle = |anim: &mut ShellAnimator| {
        let mut last = None;
        for _ in 0..200 {
            let f = anim.step(1.0 / 60.0);
            if f.geometry_report.is_some() {
                last = f.geometry_report.clone();
            }
            if !f.animating {
                break;
            }
        }
        last
    };
    let base = settle(&mut anim).map(|r| r.rects.len()).unwrap_or(0);
    let picker = RoundedRect {
        x: 1000.0,
        y: 120.0,
        width: 260.0,
        height: 396.0,
        radius: 14.0,
    };
    assert!(anim.set_extension("colour-picker:Accent", Some(picker)));
    assert!(!anim.set_extension("colour-picker:Accent", Some(picker)));
    let rep = anim
        .step(0.0)
        .geometry_report
        .expect("extension change must report");
    assert_eq!(rep.rects.len(), base + 1);
    assert!(rep.rects.contains(&picker));
    // Invalid rects are ignored; clearing removes it again.
    assert!(!anim.set_extension(
        "bad",
        Some(RoundedRect {
            x: 0.0,
            y: 0.0,
            width: 0.0,
            height: 5.0,
            radius: 0.0
        })
    ));
    assert!(anim.set_extension("colour-picker:Accent", None));
    let rep = anim
        .step(0.0)
        .geometry_report
        .expect("clearing must report");
    assert_eq!(rep.rects.len(), base);
    // Not part of the Still report.
    anim.set_extension("colour-picker:Accent", Some(picker));
    let mut still = anim.state.clone();
    still.rev = 2;
    still.mode = IslandMode::Still;
    anim.set_state(still);
    for _ in 0..300 {
        let f = anim.step(1.0 / 60.0);
        if let Some(r) = &f.geometry_report {
            if r.mode == IslandMode::Still {
                assert!(!r.rects.contains(&picker));
            }
        }
        if !f.animating {
            break;
        }
    }
}

#[test]
fn quick_info_side_button_respects_module_enablement() {
    let mut layout = test_layout().layout;
    layout.buttons.push(LayoutButton {
        id: "quick-info-btn".into(),
        side: LayoutSide::Bottom,
        slot: 0,
        action: LayoutAction::OpenApp {
            view: IslandView::QuickInfo,
        },
        label: Some("Quick Info".into()),
    });

    let hidden = visible_layout(&layout, &[IslandView::Monitor]);
    assert!(hidden.buttons.iter().all(|b| b.id != "quick-info-btn"));
    assert!(hidden.buttons.iter().any(|b| b.id == "apps"));

    let restored = visible_layout(&layout, &[IslandView::Monitor, IslandView::QuickInfo]);
    assert!(restored.buttons.iter().any(|b| b.id == "quick-info-btn"));
}

#[test]
fn translucent_open_sets_glass_open_immediately_without_holding_opaque() {
    let state = IslandState {
        rev: 1,
        mode: IslandMode::Still,
        view: IslandView::Terminal,
        hover_cause: None,
        dnd: false,
        unread: 0,
        terminal_started: false,
        game_mode: false,
        fullscreen: false,
    };
    let launcher = LauncherChanged {
        rev: 1,
        editing: false,
        items: vec![],
    };
    for reduce_motion in [false, true] {
        let mut settings = Settings::default();
        settings.translucent = true;
        settings.reduce_motion = reduce_motion;
        let mut anim = ShellAnimator::new(
            state.clone(),
            settings,
            test_layout(),
            launcher.clone(),
            None,
            String::new(),
            1280.0,
            800.0,
            1.0,
        );
        let mut open_hover = anim.state.clone();
        open_hover.rev = 2;
        open_hover.mode = IslandMode::Hover;
        anim.set_state(open_hover);
        let first = anim.step(0.0);
        assert_eq!(
            first.glass_open, 1.0,
            "hover opening frame must not hold opaque"
        );
        let second = anim.step(1.0 / 60.0);
        assert_eq!(second.glass_open, 1.0);

        let mut open_large = anim.state.clone();
        open_large.rev = 3;
        open_large.mode = IslandMode::Large;
        anim.set_state(open_large);
        let large_first = anim.step(0.0);
        assert_eq!(
            large_first.glass_open, 1.0,
            "large opening frame must not hold opaque"
        );

        // Closing back to Still still holds blur during BLUR_RELEASE_MS.
        let mut close = anim.state.clone();
        close.rev = 4;
        close.mode = IslandMode::Still;
        anim.set_state(close);
        let closing = anim.step(1.0 / 60.0);
        assert!(closing.animating);
    }
}

#[test]
fn edge_strip_is_armed_only_for_fullscreen_still_with_setting_and_notch() {
    let pill = RoundedRect {
        x: 515.0,
        y: 4.0,
        width: 150.0,
        height: 36.0,
        radius: 18.0,
    };
    let mut state = IslandState {
        rev: 1,
        mode: IslandMode::Still,
        view: IslandView::Terminal,
        hover_cause: None,
        dnd: false,
        unread: 0,
        terminal_started: false,
        game_mode: false,
        fullscreen: false,
    };
    let mut settings = Settings::default();
    assert!(edge_strip_rect(&state, &settings, Some(pill)).is_none());
    state.fullscreen = true;
    let strip = edge_strip_rect(&state, &settings, Some(pill)).unwrap();
    assert_eq!(
        (strip.x, strip.y, strip.width, strip.height, strip.radius),
        (515.0, 0.0, 150.0, EDGE_STRIP_H, 0.0)
    );
    assert!(edge_strip_rect(&state, &settings, None).is_none());
    settings.fullscreen_edge_open = false;
    assert!(edge_strip_rect(&state, &settings, Some(pill)).is_none());
    settings.fullscreen_edge_open = true;
    state.mode = IslandMode::Large;
    assert!(edge_strip_rect(&state, &settings, Some(pill)).is_none());
}
