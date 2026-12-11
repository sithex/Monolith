// Shell singleton: the Rust backing struct, its Default, drag/extension state, the shell
// property sync, and every Shell invokable.
use super::{
    apply_geometry_on_qt_thread, click_kind, default_nav_hint, dispatch_actor_intent, qobject,
    set_nav_hint, InitialShellConfig, INITIAL_SHELL_CONFIG, INSTALLED_HOST, LAST_STEP_TIME,
    SHELL_ANIMATOR, SHELL_THREAD,
};
use crate::core::commands::shared;
use crate::core::contract::island::{HoverCause, IslandMode, IslandView, RoundedRect, UiIntent};
use crate::core::contract::settings::SettingsPatch;
use crate::core::contract::workspace::{
    LauncherChanged, LayoutAction, LayoutChanged, LayoutModel, LayoutSide,
};
use crate::core::state::machine::{Intent, SidePageTrigger};
use crate::host::QmlCommandHost;
use crate::shell::{
    is_quick_action, layout_action_view, next_view, parse_view, swipe_axis, swipe_direction,
    swipe_offset, update_drag_velocity, view_icon, view_label, view_wire_name, visible_views,
    ShellAnimator, PERF_COUNTERS,
};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use std::pin::Pin;
use std::sync::atomic::Ordering;
use std::sync::Mutex;
use std::time::{Duration, Instant};

pub struct ShellRust {
    pub(super) mode: QString,
    pub(super) view: QString,
    pub(super) view_navigated: bool,
    pub(super) view_label: QString,
    pub(super) view_icon: QString,
    pub(super) back_view: QString,
    pub(super) back_label: QString,
    pub(super) is_home: bool,
    pub(super) panel_x: f64,
    pub(super) panel_y: f64,
    pub(super) panel_w: f64,
    pub(super) panel_h: f64,
    pub(super) radius: f64,
    pub(super) target_w: f64,
    pub(super) target_h: f64,
    pub(super) viewport_w: f64,
    pub(super) viewport_h: f64,
    pub(super) glass_open: f64,
    pub(super) hand_off_fade: f64,
    pub(super) notch_progress: f64,
    pub(super) notch_path: QString,
    pub(super) is_notching: bool,
    pub(super) arrived: bool,
    pub(super) animating: bool,
    pub(super) panel_anchor: bool,
    pub(super) has_native_pill: bool,
    pub(super) native_pill_w: f64,
    pub(super) native_pill_h: f64,
    pub(super) edge_strip_active: bool,
    pub(super) edge_strip_x: f64,
    pub(super) edge_strip_w: f64,
    pub(super) side_buttons_json: QString,
    pub(super) side_interactive: bool,
    pub(super) views_json: QString,
    pub(super) view_labels_json: QString,
    pub(super) unread: i32,
    pub(super) dnd: bool,
    pub(super) game_mode: bool,
    pub(super) hover_cause: QString,
    pub(super) palette_open: bool,
    pub(super) swipe_navigation: bool,
    pub(super) stage_offset_x: f64,
    pub(super) scheme_wipe_host: bool,
    pub(super) last_mode_tag: u8,
    pub(super) last_view: Option<IslandView>,
    pub(super) last_back_view: Option<IslandView>,
    pub(super) last_cause_tag: u8,
    pub(super) last_notch_path: String,
    pub(super) last_views_rev: u64,
    pub(super) last_side_buttons_rev: u64,
}

impl Default for ShellRust {
    fn default() -> Self {
        Self {
            mode: QString::from("still"),
            view: QString::from("terminal"),
            view_navigated: false,
            view_label: QString::from("Hermes"),
            view_icon: QString::from("terminal"),
            back_view: QString::from("terminal"),
            back_label: QString::from("Hermes"),
            is_home: true,
            panel_x: 515.0,
            panel_y: 8.0,
            panel_w: 150.0,
            panel_h: 42.0,
            radius: 20.0,
            target_w: 150.0,
            target_h: 42.0,
            viewport_w: 1180.0,
            viewport_h: 800.0,
            glass_open: 1.0,
            hand_off_fade: 1.0,
            notch_progress: 0.0,
            notch_path: QString::from(""),
            is_notching: false,
            arrived: false,
            animating: false,
            panel_anchor: false,
            has_native_pill: false,
            native_pill_w: 150.0,
            native_pill_h: 36.0,
            edge_strip_active: false,
            edge_strip_x: 0.0,
            edge_strip_w: 0.0,
            side_buttons_json: QString::from("[]"),
            side_interactive: false,
            views_json: QString::from("[\"terminal\",\"settings\"]"),
            view_labels_json: QString::from(&ShellAnimator::view_labels_json()),
            unread: 0,
            dnd: false,
            game_mode: false,
            hover_cause: QString::from(""),
            palette_open: false,
            swipe_navigation: true,
            stage_offset_x: 0.0,
            scheme_wipe_host: false,
            last_mode_tag: 255,
            last_view: None,
            last_back_view: None,
            last_cause_tag: 255,
            last_notch_path: String::new(),
            last_views_rev: 0,
            last_side_buttons_rev: 0,
        }
    }
}

/// Corner radius of docked island extensions (the colour picker's 14 px panel).
const EXTENSION_RADIUS: f64 = 14.0;

pub(super) fn sync_shell_properties(
    mut shell: Pin<&mut qobject::Shell>,
    anim: &ShellAnimator,
    frame: &crate::shell::ShellFrame,
) {
    PERF_COUNTERS.sync_calls.fetch_add(1, Ordering::Relaxed);
    let (mode_tag, mode_str) = match anim.state.mode {
        IslandMode::Still => (0_u8, "still"),
        IslandMode::Hover => (1_u8, "hover"),
        IslandMode::Large => (2_u8, "large"),
    };
    let back_target = anim.previous_back_view();
    let (cause_tag, cause_str) = match &anim.state.hover_cause {
        Some(HoverCause::Pointer) => (1_u8, "pointer"),
        Some(HoverCause::PanelPill) => (2_u8, "panelPill"),
        Some(HoverCause::Notification { .. }) => (3_u8, "notification"),
        Some(HoverCause::Alert { .. }) => (4_u8, "alert"),
        None => (0_u8, ""),
    };

    qobject::note_shell_still(anim.state.mode == IslandMode::Still);
    if shell.rust().last_mode_tag != mode_tag {
        shell.as_mut().rust_mut().last_mode_tag = mode_tag;
        shell.as_mut().set_mode(QString::from(mode_str));
    }
    if shell.rust().last_view != Some(anim.state.view) {
        shell.as_mut().rust_mut().last_view = Some(anim.state.view);
        let view_str = view_wire_name(anim.state.view);
        shell.as_mut().set_view(QString::from(view_str));
        shell
            .as_mut()
            .set_view_label(QString::from(view_label(anim.state.view)));
        shell
            .as_mut()
            .set_view_icon(QString::from(view_icon(anim.state.view)));
        shell
            .as_mut()
            .set_is_home(anim.state.view == IslandView::Terminal);
    }
    if shell.rust().last_back_view != Some(back_target) {
        shell.as_mut().rust_mut().last_back_view = Some(back_target);
        shell
            .as_mut()
            .set_back_view(QString::from(view_wire_name(back_target)));
        shell
            .as_mut()
            .set_back_label(QString::from(view_label(back_target)));
    }
    if shell.panel_x().to_bits() != frame.panel_x.to_bits() {
        shell.as_mut().set_panel_x(frame.panel_x);
    }
    if shell.panel_y().to_bits() != frame.panel_y.to_bits() {
        shell.as_mut().set_panel_y(frame.panel_y);
    }
    if shell.panel_w().to_bits() != frame.panel_w.to_bits() {
        shell.as_mut().set_panel_w(frame.panel_w);
    }
    if shell.panel_h().to_bits() != frame.panel_h.to_bits() {
        shell.as_mut().set_panel_h(frame.panel_h);
    }
    if shell.radius().to_bits() != frame.radius.to_bits() {
        shell.as_mut().set_radius(frame.radius);
    }
    if shell.target_w().to_bits() != frame.target_w.to_bits() {
        shell.as_mut().set_target_w(frame.target_w);
    }
    if shell.target_h().to_bits() != frame.target_h.to_bits() {
        shell.as_mut().set_target_h(frame.target_h);
    }
    if shell.viewport_w().to_bits() != anim.viewport_w.to_bits() {
        shell.as_mut().set_viewport_w(anim.viewport_w);
    }
    if shell.viewport_h().to_bits() != anim.viewport_h.to_bits() {
        shell.as_mut().set_viewport_h(anim.viewport_h);
    }
    if shell.glass_open().to_bits() != frame.glass_open.to_bits() {
        shell.as_mut().set_glass_open(frame.glass_open);
    }
    if shell.hand_off_fade().to_bits() != frame.hand_off_fade.to_bits() {
        shell.as_mut().set_hand_off_fade(frame.hand_off_fade);
    }
    if shell.notch_progress().to_bits() != frame.notch_progress.to_bits() {
        shell.as_mut().set_notch_progress(frame.notch_progress);
    }
    if shell.rust().last_notch_path != frame.notch_path {
        shell
            .as_mut()
            .rust_mut()
            .last_notch_path
            .clone_from(&frame.notch_path);
        shell
            .as_mut()
            .set_notch_path(QString::from(&frame.notch_path));
    }
    if *shell.is_notching() != frame.is_notching {
        shell.as_mut().set_is_notching(frame.is_notching);
    }
    if *shell.arrived() != frame.arrived {
        shell.as_mut().set_arrived(frame.arrived);
    }
    // A fresh run must never integrate the preceding idle interval. Other
    // callers (layout/content changes) can start the driver without a mode change.
    if frame.animating && !*shell.animating() {
        if let Ok(mut previous) = LAST_STEP_TIME.lock() {
            *previous = Some(Instant::now());
        }
    }
    if *shell.animating() != frame.animating {
        shell.as_mut().set_animating(frame.animating);
    }
    let has_pill = anim.native_pill.is_some();
    if *shell.panel_anchor() != has_pill {
        shell.as_mut().set_panel_anchor(has_pill);
    }
    if *shell.has_native_pill() != has_pill {
        shell.as_mut().set_has_native_pill(has_pill);
    }
    if let Some(p) = anim.native_pill {
        if shell.native_pill_w().to_bits() != p.width.to_bits() {
            shell.as_mut().set_native_pill_w(p.width);
        }
        if shell.native_pill_h().to_bits() != p.height.to_bits() {
            shell.as_mut().set_native_pill_h(p.height);
        }
    }
    let strip = anim.edge_strip();
    if *shell.edge_strip_active() != strip.is_some() {
        shell.as_mut().set_edge_strip_active(strip.is_some());
    }
    if let Some(s) = strip {
        if shell.edge_strip_x().to_bits() != s.x.to_bits() {
            shell.as_mut().set_edge_strip_x(s.x);
        }
        if shell.edge_strip_w().to_bits() != s.width.to_bits() {
            shell.as_mut().set_edge_strip_w(s.width);
        }
    }
    if shell.rust().last_side_buttons_rev != frame.side_buttons_rev {
        shell.as_mut().rust_mut().last_side_buttons_rev = frame.side_buttons_rev;
        PERF_COUNTERS
            .side_buttons_json_pushes
            .fetch_add(1, Ordering::Relaxed);
        shell
            .as_mut()
            .set_side_buttons_json(QString::from(anim.side_buttons_json()));
    }
    if *shell.side_interactive() != frame.side_interactive {
        shell.as_mut().set_side_interactive(frame.side_interactive);
    }
    let views_rev = anim.views_rev();
    if shell.rust().last_views_rev != views_rev {
        shell.as_mut().rust_mut().last_views_rev = views_rev;
        PERF_COUNTERS
            .views_json_pushes
            .fetch_add(1, Ordering::Relaxed);
        shell
            .as_mut()
            .set_views_json(QString::from(anim.views_json()));
    }
    let unread = anim.state.unread as i32;
    if *shell.unread() != unread {
        shell.as_mut().set_unread(unread);
    }
    if *shell.dnd() != anim.state.dnd {
        shell.as_mut().set_dnd(anim.state.dnd);
    }
    if *shell.game_mode() != anim.state.game_mode {
        shell.as_mut().set_game_mode(anim.state.game_mode);
    }
    if shell.rust().last_cause_tag != cause_tag {
        shell.as_mut().rust_mut().last_cause_tag = cause_tag;
        shell.as_mut().set_hover_cause(QString::from(cause_str));
    }
    if *shell.palette_open() != anim.palette_open {
        shell.as_mut().set_palette_open(anim.palette_open);
    }
    if *shell.swipe_navigation() != anim.settings.swipe_navigation {
        shell
            .as_mut()
            .set_swipe_navigation(anim.settings.swipe_navigation);
    }
    if anim.state.mode != IslandMode::Large || !anim.settings.swipe_navigation {
        if let Ok(mut slot) = DRAG_STATE.lock() {
            if let Some(ds) = slot.as_mut() {
                ds.active = false;
                ds.axis = "pending";
            }
        }
        if *shell.stage_offset_x() != 0.0 {
            shell.as_mut().set_stage_offset_x(0.0);
        }
    }
}

#[derive(Default)]
struct DragState {
    active: bool,
    start_x: f64,
    start_y: f64,
    last_x: f64,
    last_t_ms: f64,
    last_instant: Option<Instant>,
    velocity_px_per_ms: f64,
    axis: &'static str,
    wheel_accum: f64,
    wheel_until_ms: f64,
}

/// Pages one step and records the travel direction for the transition. Returns false when
/// there is no page in that direction.
fn step_view(direction: i32, dragged: bool) -> bool {
    let target = SHELL_ANIMATOR.lock().ok().and_then(|slot| {
        slot.as_ref().and_then(|anim| {
            let ids = visible_views(&anim.settings);
            next_view(anim.state.view, direction, &ids)
        })
    });
    let Some(view) = target else {
        return false;
    };
    set_nav_hint(
        if direction > 0 { "next" } else { "prev" },
        -1.0,
        -1.0,
        dragged,
    );
    dispatch_actor_intent(UiIntent::SelectView { view });
    true
}

static DRAG_STATE: Mutex<Option<DragState>> = Mutex::new(None);

/// Island extension changes queued by `Shell::report_extension`, applied on the next event-loop pass.
static PENDING_EXTENSIONS: Mutex<Vec<(String, Option<RoundedRect>)>> = Mutex::new(Vec::new());

impl cxx_qt::Initialize for qobject::Shell {
    fn initialize(mut self: Pin<&mut Self>) {
        if let Ok(mut slot) = SHELL_THREAD.lock() {
            *slot = Some(self.qt_thread());
        }
        let Some(host) = INSTALLED_HOST.get() else {
            return;
        };
        let cfg = INITIAL_SHELL_CONFIG
            .lock()
            .ok()
            .and_then(|g| g.clone())
            .unwrap_or(InitialShellConfig {
                native_pill: None,
                native_output: String::new(),
                win_w: 1180.0,
                win_h: 800.0,
                scale: 1.0,
            });
        let state = host.actor.handle.state();
        let settings = host.services.settings.get().unwrap_or_default();
        let layout = host
            .workspace
            .layout_get()
            .unwrap_or_else(|_| LayoutChanged {
                rev: 1,
                unchanged_sizing: true,
                layout: LayoutModel {
                    version: 1,
                    preset: crate::core::contract::workspace::LayoutPreset::Spacious {},
                    button_diameter: 38.0,
                    gap: 10.0,
                    buttons: Vec::new(),
                },
            });
        let launcher = host
            .workspace
            .launcher_get(&settings.module_registry)
            .unwrap_or(LauncherChanged {
                rev: 1,
                editing: false,
                items: Vec::new(),
            });

        let mut anim = ShellAnimator::new(
            state,
            settings,
            layout,
            launcher,
            cfg.native_pill,
            cfg.native_output,
            cfg.win_w,
            cfg.win_h,
            cfg.scale,
        );
        let frame = anim.step(0.0);
        if let Some(rep) = frame.geometry_report.as_ref() {
            apply_geometry_on_qt_thread(host, rep);
        }
        sync_shell_properties(self.as_mut(), &anim, &frame);
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            *slot = Some(anim);
        }
    }
}

impl qobject::Shell {
    pub fn step(mut self: Pin<&mut Self>, dt_secs: f64) {
        let actual_dt = if dt_secs > 0.0 {
            dt_secs
        } else {
            let now = Instant::now();
            let mut slot = LAST_STEP_TIME.lock().ok();
            let prev = slot.as_ref().and_then(|s| **s);
            if let Some(ref mut s) = slot {
                **s = Some(now);
            }
            prev.map(|p| now.duration_since(p).as_secs_f64())
                .unwrap_or(1.0 / 60.0)
        };

        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                let frame = anim.step(actual_dt);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn report_viewport(mut self: Pin<&mut Self>, w: f64, h: f64, scale: f64) {
        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                anim.set_viewport(w, h, scale);
                let frame = anim.step(0.0);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn report_content_size(mut self: Pin<&mut Self>, w: f64, h: f64, valid: bool) {
        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                anim.set_content_size(valid.then_some(w), valid.then_some(h));
                let frame = anim.step(0.0);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn report_hover_size(mut self: Pin<&mut Self>, w: f64, h: f64) {
        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                anim.set_hover_size(w, h);
                let frame = anim.step(0.0);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    /// Queues the change and applies it on the next event-loop pass. QML calls this from
    /// `visible`/geometry handlers, which also fire inside `sync_shell_properties` while
    /// `SHELL_ANIMATOR` is locked (closing the island hides an open picker); applying it
    /// synchronously re-locked the mutex on the GUI thread and deadlocked the island.
    pub fn report_extension(
        self: Pin<&mut Self>,
        id: QString,
        visible: bool,
        x: f64,
        y: f64,
        w: f64,
        h: f64,
    ) {
        let rect = visible.then_some(RoundedRect {
            x,
            y,
            width: w,
            height: h,
            radius: EXTENSION_RADIUS,
        });
        if let Ok(mut pending) = PENDING_EXTENSIONS.lock() {
            pending.push((id.to_string(), rect));
        }
        let _ = self
            .qt_thread()
            .queue(|shell: Pin<&mut qobject::Shell>| shell.apply_pending_extensions());
    }

    fn apply_pending_extensions(mut self: Pin<&mut Self>) {
        let pending = match PENDING_EXTENSIONS.lock() {
            Ok(mut p) => std::mem::take(&mut *p),
            Err(_) => return,
        };
        if pending.is_empty() {
            return;
        }
        let mut rep_to_send = None;
        // try_lock: never block the GUI thread on the animator.
        if let Ok(mut slot) = SHELL_ANIMATOR.try_lock() {
            if let Some(anim) = slot.as_mut() {
                let mut changed = false;
                for (id, rect) in &pending {
                    changed |= anim.set_extension(id, *rect);
                }
                if changed {
                    let frame = anim.step(0.0);
                    rep_to_send = frame.geometry_report.clone();
                    sync_shell_properties(self.as_mut(), anim, &frame);
                }
            }
        } else if let Ok(mut p) = PENDING_EXTENSIONS.lock() {
            // Busy (should not happen outside a sync): keep the changes and retry next pass.
            let newer = std::mem::replace(&mut *p, pending);
            p.extend(newer);
            drop(p);
            let _ = self
                .qt_thread()
                .queue(|shell: Pin<&mut qobject::Shell>| shell.apply_pending_extensions());
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn report_palette_open(mut self: Pin<&mut Self>, open: bool) {
        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                anim.set_palette(open);
                let frame = anim.step(0.0);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn set_pointer_inside(self: Pin<&mut Self>, inside: bool) {
        if inside {
            let suppress = SHELL_ANIMATOR.lock().ok().is_some_and(|slot| {
                slot.as_ref()
                    .is_some_and(|a| a.native_pill.is_some() && a.state.mode == IslandMode::Still)
            });
            if !suppress {
                dispatch_actor_intent(UiIntent::PointerEnter);
            }
        } else {
            dispatch_actor_intent(UiIntent::PointerLeave);
        }
    }

    pub fn open_home(self: Pin<&mut Self>) {
        let Some(host) = INSTALLED_HOST.get().cloned() else {
            return;
        };
        crate::core::runtime::spawn(async move {
            let st = host.actor.handle.state();
            if st.mode != IslandMode::Large {
                let _ = host.actor.handle.dispatch(Intent::Pin).await;
            }
            if st.view != IslandView::Terminal {
                let _ = host
                    .actor
                    .handle
                    .dispatch(Intent::SelectView(IslandView::Terminal))
                    .await;
            }
        });
    }

    pub fn pin_island(self: Pin<&mut Self>) {
        dispatch_actor_intent(UiIntent::Pin);
    }

    pub fn play_click(self: Pin<&mut Self>, force: bool) {
        let Some(host) = INSTALLED_HOST.get().cloned() else {
            return;
        };
        // The settings read takes a lock; keep it off the GUI thread.
        crate::core::runtime::spawn_blocking(move || {
            if force || host.services.settings.get().is_ok_and(|s| s.click_sounds) {
                host.click.play();
            }
        });
    }

    pub fn collapse(self: Pin<&mut Self>) {
        dispatch_actor_intent(UiIntent::Collapse);
    }

    pub fn select_view(self: Pin<&mut Self>, view: QString) {
        if let Some(v) = parse_view(&view.to_string()) {
            dispatch_actor_intent(UiIntent::SelectView { view: v });
        }
    }

    pub fn next_view(self: Pin<&mut Self>, direction: i32) {
        step_view(direction, false);
    }

    pub fn hint_navigation(self: Pin<&mut Self>, kind: QString, x: f64, y: f64) {
        if let Some(kind) = click_kind(&kind.to_string()) {
            set_nav_hint(kind, x, y, false);
        }
    }

    pub fn go_back(self: Pin<&mut Self>) {
        let target = SHELL_ANIMATOR
            .lock()
            .ok()
            .and_then(|mut slot| slot.as_mut().map(ShellAnimator::pop_back_target))
            .unwrap_or(IslandView::Terminal);
        default_nav_hint("back");
        dispatch_actor_intent(UiIntent::SelectView { view: target });
    }

    pub fn run_side_action(
        mut self: Pin<&mut Self>,
        action_json: QString,
        x: f64,
        y: f64,
        side: QString,
    ) {
        let Ok(action) = serde_json::from_str::<LayoutAction>(&action_json.to_string()) else {
            return;
        };
        let Some(host) = INSTALLED_HOST.get().cloned() else {
            return;
        };
        match action {
            action if !is_quick_action(&action) => {
                // Enqueue on the GUI thread to preserve the order of rapid side clicks.
                let side = match side.to_string().as_str() {
                    "left" => LayoutSide::Left,
                    "right" => LayoutSide::Right,
                    _ => LayoutSide::Bottom,
                };
                let intent = Intent::SelectSideView(
                    layout_action_view(&action),
                    SidePageTrigger { x, y, side },
                );
                if let Err(error) = host.actor.handle.try_dispatch(intent) {
                    tracing::warn!(%error, "Shell side page intent failed");
                }
            }
            LayoutAction::ToggleDnd {} => {
                let dnd = !host.actor.handle.state().dnd;
                dispatch_actor_intent(UiIntent::SetDnd { on: dnd });
            }
            LayoutAction::Collapse {} => {
                dispatch_actor_intent(UiIntent::Collapse);
            }
            LayoutAction::ToggleGameMode {} => {
                let next = !host.actor.handle.state().game_mode;
                let cmd_host = QmlCommandHost(host);
                crate::core::runtime::spawn(async move {
                    let patch = SettingsPatch {
                        game_mode: Some(next),
                        ..Default::default()
                    };
                    let _ = shared::settings_patch(cmd_host, patch).await;
                });
            }
            LayoutAction::CommandPalette {} => {
                // The QML CommandPalette watches `Shell.palette_open` and opens on the rising edge.
                self.as_mut().report_palette_open(true);
            }
            other => {
                // Remaining quick actions (media, screenshot, launcher desktop, etc.) route through core commands.
                tracing::debug!(?other, "Side action dispatched");
            }
        }
    }

    pub fn dispatch_intent(self: Pin<&mut Self>, intent_json: QString) {
        if let Ok(intent) = serde_json::from_str::<UiIntent>(&intent_json.to_string()) {
            dispatch_actor_intent(intent);
        }
    }

    pub fn begin_drag(mut self: Pin<&mut Self>, x: f64, y: f64, now_ms: f64) {
        let can_drag = SHELL_ANIMATOR
            .lock()
            .ok()
            .and_then(|s| {
                s.as_ref()
                    .map(|a| a.state.mode == IslandMode::Large && a.settings.swipe_navigation)
            })
            .unwrap_or(false);
        if !can_drag {
            if let Ok(mut slot) = DRAG_STATE.lock() {
                if let Some(ds) = slot.as_mut() {
                    ds.active = false;
                }
            }
            if *self.stage_offset_x() != 0.0 {
                self.as_mut().set_stage_offset_x(0.0);
            }
            return;
        }
        if let Ok(mut slot) = DRAG_STATE.lock() {
            let (wheel_accum, wheel_until_ms) = slot
                .as_ref()
                .map(|d| (d.wheel_accum, d.wheel_until_ms))
                .unwrap_or((0.0, 0.0));
            *slot = Some(DragState {
                active: true,
                start_x: x,
                start_y: y,
                last_x: x,
                last_t_ms: now_ms,
                last_instant: Some(Instant::now()),
                velocity_px_per_ms: 0.0,
                axis: "pending",
                wheel_accum,
                wheel_until_ms,
            });
        }
    }

    pub fn update_drag(mut self: Pin<&mut Self>, x: f64, y: f64, now_ms: f64) {
        let mut offset = None;
        if let Ok(mut slot) = DRAG_STATE.lock() {
            let Some(ds) = slot.as_mut().filter(|d| d.active) else {
                return;
            };
            let dx = x - ds.start_x;
            let dy = y - ds.start_y;
            if ds.axis == "pending" {
                ds.axis = swipe_axis(dx, dy);
                if ds.axis == "y" {
                    ds.active = false;
                    offset = Some(0.0);
                }
            }
            if ds.axis == "x" {
                ds.velocity_px_per_ms = update_drag_velocity(
                    ds.velocity_px_per_ms,
                    ds.last_x,
                    x,
                    now_ms - ds.last_t_ms,
                );
                ds.last_x = x;
                ds.last_t_ms = now_ms;
                ds.last_instant = Some(Instant::now());
                let (page, count, width) = SHELL_ANIMATOR
                    .lock()
                    .ok()
                    .and_then(|s| {
                        s.as_ref().map(|a| {
                            let ids = visible_views(&a.settings);
                            let idx = ids.iter().position(|v| *v == a.state.view).unwrap_or(0);
                            (idx, ids.len(), (a.panel_w_cached() - 22.0).max(1.0))
                        })
                    })
                    .unwrap_or((0, 1, 538.0));
                offset = Some(swipe_offset(dx, page, count, width));
            }
        }
        if let Some(next_offset) = offset {
            if (*self.stage_offset_x() - next_offset).abs() > f64::EPSILON {
                self.as_mut().set_stage_offset_x(next_offset);
            }
        }
    }

    pub fn end_drag(mut self: Pin<&mut Self>, x: f64, _y: f64, cancelled: bool) {
        let mut dir = 0;
        if let Ok(mut slot) = DRAG_STATE.lock() {
            if let Some(ds) = slot.as_mut() {
                let was_active = ds.active;
                let axis = ds.axis;
                let start_x = ds.start_x;
                let mut velocity = ds.velocity_px_per_ms;
                let paused = ds
                    .last_instant
                    .is_some_and(|t| t.elapsed() > Duration::from_millis(80));
                ds.active = false;
                ds.axis = "pending";
                if paused {
                    velocity = 0.0;
                }
                if was_active && !cancelled && axis == "x" {
                    let dx = x - start_x;
                    if let Ok(s) = SHELL_ANIMATOR.lock() {
                        if let Some(anim) = s.as_ref() {
                            let ids = visible_views(&anim.settings);
                            let idx = ids.iter().position(|v| *v == anim.state.view).unwrap_or(0);
                            let stage_w = (anim.panel_w_cached() - 22.0).max(1.0);
                            dir = swipe_direction(dx, 0.0, stage_w, velocity, idx, ids.len());
                        }
                    }
                }
            }
        }
        // A committed swipe leaves the stage where the finger released it; the view change
        // delivery clears it, so the page can finish the travel from that offset.
        if (dir == 0 || !step_view(dir, true)) && *self.stage_offset_x() != 0.0 {
            self.as_mut().set_stage_offset_x(0.0);
        }
    }

    pub fn handle_wheel_delta(self: Pin<&mut Self>, dx: f64, dy: f64, now_ms: f64) {
        let can_wheel = SHELL_ANIMATOR
            .lock()
            .ok()
            .and_then(|s| {
                s.as_ref()
                    .map(|a| a.state.mode == IslandMode::Large && a.settings.swipe_navigation)
            })
            .unwrap_or(false);
        if !can_wheel {
            return;
        }
        let mut trigger_dir = 0;
        if let Ok(mut slot) = DRAG_STATE.lock() {
            let ds = slot.get_or_insert_with(DragState::default);
            if now_ms > ds.wheel_until_ms {
                ds.wheel_accum = 0.0;
            }
            if dx.abs() > dy.abs() && dx.abs() >= 4.0 {
                ds.wheel_accum += dx;
                ds.wheel_until_ms = now_ms + 300.0;
                if ds.wheel_accum.abs() >= 120.0 {
                    trigger_dir = if ds.wheel_accum < 0.0 { 1 } else { -1 };
                    ds.wheel_accum = 0.0;
                }
            }
        }
        if trigger_dir != 0 {
            step_view(trigger_dir, false);
        }
    }

    pub fn window_debug_json(
        self: Pin<&mut Self>,
        corner_x: i32,
        corner_y: i32,
        center_x: i32,
        center_y: i32,
    ) -> QString {
        QString::from(&qobject::read_window_debug_info(
            corner_x, corner_y, center_x, center_y,
        ))
    }

    pub fn grab_window_png(self: Pin<&mut Self>, path: QString) -> bool {
        qobject::grab_window_png(&path.to_string())
    }

    pub fn frame_stats_json(self: Pin<&mut Self>) -> QString {
        let stamps = qobject::get_frame_timestamps_ns();
        let deltas_ms: Vec<f64> = stamps
            .windows(2)
            .map(|w| (w[1] - w[0]) as f64 / 1_000_000.0)
            .collect();
        let max_ms = deltas_ms.iter().copied().fold(0.0_f64, f64::max);
        let avg_ms = if deltas_ms.is_empty() {
            0.0
        } else {
            deltas_ms.iter().sum::<f64>() / deltas_ms.len() as f64
        };
        let json = serde_json::json!({
            "count": stamps.len(),
            "avgDeltaMs": avg_ms,
            "maxDeltaMs": max_ms,
            "deltasMs": deltas_ms,
        })
        .to_string();
        QString::from(&json)
    }

    pub fn reset_frame_stats(self: Pin<&mut Self>) {
        qobject::clear_frame_timestamps();
    }

    pub fn press_positions_json(self: Pin<&mut Self>) -> QString {
        QString::from(&qobject::get_press_positions())
    }

    pub fn reset_press_positions(self: Pin<&mut Self>) {
        qobject::clear_press_positions();
    }

    pub fn release_caches(self: Pin<&mut Self>) {
        qobject::release_memory_caches();
    }

    pub fn perf_counters_json(self: Pin<&mut Self>) -> QString {
        QString::from(&PERF_COUNTERS.snapshot_json())
    }

    pub fn reset_perf_counters(self: Pin<&mut Self>) {
        PERF_COUNTERS.reset();
    }

    pub fn register_scheme_wipe_host(mut self: Pin<&mut Self>, active: bool) {
        if *self.scheme_wipe_host() != active {
            self.as_mut().set_scheme_wipe_host(active);
        }
    }

    pub fn request_scheme_wipe(mut self: Pin<&mut Self>, scheme_id: QString) -> bool {
        if !*self.scheme_wipe_host() {
            return false;
        }
        self.as_mut().scheme_wipe_requested(scheme_id);
        true
    }

    pub fn notify_scheme_wipe_ready(mut self: Pin<&mut Self>, scheme_id: QString) {
        self.as_mut().scheme_wipe_ready(scheme_id);
    }
}
