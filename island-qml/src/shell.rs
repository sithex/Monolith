//! Pure-Rust island shell layout, spring morph physics, side controls, notch handoff,
//! and view pager math (ported 1:1 from `geometry.ts`, `IslandSurface.tsx`, `SideControls.tsx`,
//! `navigation.ts`, and `launcher-motion.ts`).

use crate::core::contract::{
    island::{GeometryReport, IslandMode, IslandState, IslandView, RoundedRect},
    settings::Settings,
    workspace::{
        LauncherChanged, LayoutAction, LayoutButton, LayoutChanged, LayoutModel, LayoutPreset,
        LayoutSide,
    },
};
use crate::spring::{
    arrival_time, glass_fade_plan, glass_openness, hand_off_fade, notch_morph_path,
    notch_morph_span, notch_progress, side_drop_path, side_pose, surface_radius, GlassFade,
    Spring1D, SpringParams, BLUR_RELEASE_MS, GLASS_OPEN, NOTCH_MORPH_SPAN, WITHDRAW_LEAD,
    WITHDRAW_SECONDS,
};
use serde::Serialize;
use std::collections::HashMap;
use std::f64::consts::PI;
use std::sync::atomic::{AtomicU64, Ordering};

pub struct PerfCounters {
    pub step_calls: AtomicU64,
    pub sync_calls: AtomicU64,
    pub views_json_serializations: AtomicU64,
    pub views_json_pushes: AtomicU64,
    pub side_buttons_json_serializations: AtomicU64,
    pub side_buttons_json_pushes: AtomicU64,
    pub action_json_serializations: AtomicU64,
    pub geometry_key_string_formats: AtomicU64,
}

impl PerfCounters {
    const fn new() -> Self {
        Self {
            step_calls: AtomicU64::new(0),
            sync_calls: AtomicU64::new(0),
            views_json_serializations: AtomicU64::new(0),
            views_json_pushes: AtomicU64::new(0),
            side_buttons_json_serializations: AtomicU64::new(0),
            side_buttons_json_pushes: AtomicU64::new(0),
            action_json_serializations: AtomicU64::new(0),
            geometry_key_string_formats: AtomicU64::new(0),
        }
    }

    pub fn reset(&self) {
        self.step_calls.store(0, Ordering::Relaxed);
        self.sync_calls.store(0, Ordering::Relaxed);
        self.views_json_serializations.store(0, Ordering::Relaxed);
        self.views_json_pushes.store(0, Ordering::Relaxed);
        self.side_buttons_json_serializations
            .store(0, Ordering::Relaxed);
        self.side_buttons_json_pushes.store(0, Ordering::Relaxed);
        self.action_json_serializations.store(0, Ordering::Relaxed);
        self.geometry_key_string_formats.store(0, Ordering::Relaxed);
    }

    pub fn snapshot_json(&self) -> String {
        serde_json::json!({
            "stepCalls": self.step_calls.load(Ordering::Relaxed),
            "syncCalls": self.sync_calls.load(Ordering::Relaxed),
            "viewsJsonSerializations": self.views_json_serializations.load(Ordering::Relaxed),
            "viewsJsonPushes": self.views_json_pushes.load(Ordering::Relaxed),
            "sideButtonsJsonSerializations": self.side_buttons_json_serializations.load(Ordering::Relaxed),
            "sideButtonsJsonPushes": self.side_buttons_json_pushes.load(Ordering::Relaxed),
            "actionJsonSerializations": self.action_json_serializations.load(Ordering::Relaxed),
            "geometryKeyStringFormats": self.geometry_key_string_formats.load(Ordering::Relaxed),
        })
        .to_string()
    }
}

pub static PERF_COUNTERS: PerfCounters = PerfCounters::new();

pub const LAUNCHER_WIDTH: f64 = 560.0;
pub const MIN_FIT_HEIGHT: f64 = 80.0;
pub const SWIPE_SLOP: f64 = 10.0;
pub const FLICK_VELOCITY: f64 = 0.3;

// Complement of cubic-bezier(.23, 1, .32, 1), from motion-profile.ts.
fn remaining_ease_out(t: f64) -> f64 {
    if t <= 0.0 || t >= 1.0 {
        return 1.0 - t.clamp(0.0, 1.0);
    }
    let (mut lo, mut hi) = (0.0, 1.0);
    for _ in 0..16 {
        let p = (lo + hi) * 0.5;
        let q = 1.0 - p;
        if 3.0 * q * q * p * 0.23 + 3.0 * q * p * p * 0.32 + p * p * p < t {
            lo = p;
        } else {
            hi = p;
        }
    }
    (1.0_f64 - (lo + hi) * 0.5).powi(3)
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RectF {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct FitResult {
    pub width: f64,
    pub height: f64,
    pub button_scale: f64,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct LiveQuickFlags {
    pub mic_muted: Option<bool>,
    pub awake: Option<bool>,
    pub playing: bool,
    pub clicking: bool,
}

pub fn view_wire_name(view: IslandView) -> &'static str {
    match view {
        IslandView::Terminal => "terminal",
        IslandView::Monitor => "monitor",
        IslandView::Ai => "ai",
        IslandView::Settings => "settings",
        IslandView::Notifications => "notifications",
        IslandView::Clipboard => "clipboard",
        IslandView::Music => "music",
        IslandView::QuickInfo => "quickInfo",
        IslandView::Timer => "timer",
        IslandView::Calendar => "calendar",
        IslandView::Scratchpad => "scratchpad",
        IslandView::Downloads => "downloads",
        IslandView::Controls => "controls",
        IslandView::Mixer => "mixer",
        IslandView::Brightness => "brightness",
        IslandView::Agents => "agents",
        IslandView::Updates => "updates",
        IslandView::Launcher => "launcher",
        IslandView::Shelf => "shelf",
        IslandView::Autoclicker => "autoclicker",
    }
}

pub fn parse_view(name: &str) -> Option<IslandView> {
    Some(match name {
        "terminal" => IslandView::Terminal,
        "monitor" => IslandView::Monitor,
        "ai" => IslandView::Ai,
        "settings" => IslandView::Settings,
        "notifications" => IslandView::Notifications,
        "clipboard" => IslandView::Clipboard,
        "music" => IslandView::Music,
        "quickInfo" => IslandView::QuickInfo,
        "timer" => IslandView::Timer,
        "calendar" => IslandView::Calendar,
        "scratchpad" => IslandView::Scratchpad,
        "downloads" => IslandView::Downloads,
        "controls" => IslandView::Controls,
        "mixer" => IslandView::Mixer,
        "brightness" => IslandView::Brightness,
        "agents" => IslandView::Agents,
        "updates" => IslandView::Updates,
        "launcher" => IslandView::Launcher,
        "shelf" => IslandView::Shelf,
        "autoclicker" => IslandView::Autoclicker,
        _ => return None,
    })
}

pub fn view_label(view: IslandView) -> &'static str {
    match view {
        IslandView::Terminal => "Hermes",
        IslandView::Monitor => "System monitor",
        IslandView::Ai => "AI Agents",
        IslandView::Settings => "Settings",
        IslandView::Launcher => "Apps",
        IslandView::Notifications => "Notifications",
        IslandView::Clipboard => "Clipboard",
        IslandView::Music => "Now playing",
        IslandView::QuickInfo => "Quick info",
        IslandView::Timer => "Timer",
        IslandView::Calendar => "Calendar",
        IslandView::Scratchpad => "Scratchpad",
        IslandView::Downloads => "Downloads",
        IslandView::Controls => "Controls",
        IslandView::Mixer => "Volume mixer",
        IslandView::Brightness => "Brightness",
        IslandView::Agents => "Agent runs",
        IslandView::Updates => "Package updates",
        IslandView::Shelf => "Shelf",
        IslandView::Autoclicker => "Autoclicker",
    }
}

pub fn view_icon(view: IslandView) -> &'static str {
    match view {
        IslandView::Terminal => "terminal",
        IslandView::Monitor => "monitor",
        IslandView::Ai | IslandView::Agents => "spark",
        IslandView::Settings => "settings",
        IslandView::Notifications => "bell",
        IslandView::Clipboard => "clipboard",
        IslandView::Music => "music",
        IslandView::Timer => "timer",
        IslandView::Calendar => "calendar",
        IslandView::Scratchpad => "note",
        IslandView::Downloads | IslandView::Updates => "download",
        IslandView::Controls => "controls",
        IslandView::Mixer => "volume",
        IslandView::Brightness => "sun",
        IslandView::QuickInfo => "weather",
        IslandView::Launcher => "grid",
        IslandView::Shelf => "shelf",
        IslandView::Autoclicker => "cursor",
    }
}

pub fn is_compact_view(view: IslandView) -> bool {
    matches!(
        view,
        IslandView::Launcher
            | IslandView::Agents
            | IslandView::Mixer
            | IslandView::Brightness
            | IslandView::Timer
            | IslandView::QuickInfo
            | IslandView::Downloads
            | IslandView::Clipboard
            | IslandView::Notifications
            | IslandView::Scratchpad
            | IslandView::Controls
            | IslandView::Shelf
            | IslandView::Autoclicker
    )
}

pub fn is_quick_action(action: &LayoutAction) -> bool {
    matches!(
        action,
        LayoutAction::PlayPause {}
            | LayoutAction::NextTrack {}
            | LayoutAction::PreviousTrack {}
            | LayoutAction::ToggleDnd {}
            | LayoutAction::MicMute {}
            | LayoutAction::CyclePowerProfile {}
            | LayoutAction::Screenshot {}
            | LayoutAction::PickColour {}
            | LayoutAction::KeepAwake {}
            | LayoutAction::ToggleGameMode {}
            | LayoutAction::CommandPalette {}
            | LayoutAction::ToggleAutoclicker {}
            | LayoutAction::Collapse {}
            | LayoutAction::LaunchDesktop { .. }
    )
}

pub fn layout_action_view(action: &LayoutAction) -> IslandView {
    match action {
        LayoutAction::OpenApp { view } => *view,
        LayoutAction::AppGrid {} => IslandView::Launcher,
        LayoutAction::Settings {} => IslandView::Settings,
        LayoutAction::Volume {} => IslandView::Mixer,
        LayoutAction::NowPlaying {}
        | LayoutAction::PlayPause {}
        | LayoutAction::NextTrack {}
        | LayoutAction::PreviousTrack {} => IslandView::Music,
        LayoutAction::Timer {} => IslandView::Timer,
        _ => IslandView::Launcher,
    }
}

pub fn action_icon(action: &LayoutAction) -> &'static str {
    match action {
        LayoutAction::PlayPause {} => "play",
        LayoutAction::NextTrack {} => "next",
        LayoutAction::PreviousTrack {} => "prev",
        LayoutAction::ToggleDnd {} => "moon",
        LayoutAction::MicMute {} => "mic",
        LayoutAction::CyclePowerProfile {} => "power",
        LayoutAction::KeepAwake {} => "coffee",
        LayoutAction::Screenshot {} => "camera",
        LayoutAction::PickColour {} => "picker",
        LayoutAction::CommandPalette {} => "spark",
        LayoutAction::ToggleAutoclicker {} => "cursor",
        LayoutAction::ToggleGameMode {} => "gamepad",
        LayoutAction::Collapse {} => "minimize",
        LayoutAction::LaunchDesktop { .. } => "spark",
        _ => view_icon(layout_action_view(action)),
    }
}

pub fn action_label(action: &LayoutAction) -> &'static str {
    match action {
        LayoutAction::PlayPause {} => "Play / pause",
        LayoutAction::NextTrack {} => "Next track",
        LayoutAction::PreviousTrack {} => "Previous track",
        LayoutAction::ToggleDnd {} => "Do Not Disturb",
        LayoutAction::MicMute {} => "Mute microphone",
        LayoutAction::CyclePowerProfile {} => "Cycle power profile",
        LayoutAction::KeepAwake {} => "Caffeine",
        LayoutAction::Screenshot {} => "Screenshot",
        LayoutAction::PickColour {} => "Colour picker",
        LayoutAction::CommandPalette {} => "Command palette",
        LayoutAction::ToggleAutoclicker {} => "Start / stop autoclicker",
        LayoutAction::ToggleGameMode {} => "Game mode",
        LayoutAction::Collapse {} => "Minimize island",
        LayoutAction::LaunchDesktop { .. } => "Launch desktop app",
        _ => view_label(layout_action_view(action)),
    }
}

pub fn quick_active(action: &LayoutAction, state: &IslandState, live: &LiveQuickFlags) -> bool {
    match action {
        LayoutAction::ToggleAutoclicker {} => live.clicking,
        LayoutAction::ToggleDnd {} => state.dnd,
        LayoutAction::ToggleGameMode {} => state.game_mode,
        LayoutAction::MicMute {} => live.mic_muted == Some(true),
        LayoutAction::KeepAwake {} => live.awake == Some(true),
        LayoutAction::PlayPause {} => live.playing,
        _ => false,
    }
}

pub fn side_back_for(
    action: &LayoutAction,
    current_view: IslandView,
    back_view: Option<IslandView>,
) -> Option<IslandView> {
    let back = back_view?;
    if back == current_view || is_quick_action(action) {
        return None;
    }
    (layout_action_view(action) == current_view).then_some(back)
}

pub fn visible_layout(layout: &LayoutModel, enabled_views: &[IslandView]) -> LayoutModel {
    let buttons = layout
        .buttons
        .iter()
        .filter(|b| {
            if is_quick_action(&b.action) {
                return true;
            }
            let view = layout_action_view(&b.action);
            matches!(
                view,
                IslandView::Launcher | IslandView::Terminal | IslandView::Settings
            ) || enabled_views.contains(&view)
        })
        .cloned()
        .collect();
    LayoutModel {
        version: layout.version,
        preset: layout.preset,
        button_diameter: layout.button_diameter,
        gap: layout.gap,
        buttons,
    }
}

pub fn preset_size(preset: &LayoutPreset) -> (f64, f64) {
    match preset {
        LayoutPreset::Compact {} => (360.0, 420.0),
        LayoutPreset::Spacious {} => (520.0, 640.0),
        LayoutPreset::Bigger {} => (760.0, 700.0),
        LayoutPreset::Custom { width, max_height } => (*width, *max_height),
    }
}

pub fn side_column_extent(layout: &LayoutModel) -> f64 {
    let d = layout.button_diameter;
    let g = layout.gap;
    let extent = |side: LayoutSide| -> f64 {
        let max_slot = layout
            .buttons
            .iter()
            .filter(|b| b.side == side)
            .map(|b| b.slot)
            .max();
        match max_slot {
            Some(s) => f64::from(s + 1) * d + f64::from(s) * g,
            None => 0.0,
        }
    };
    extent(LayoutSide::Left).max(extent(LayoutSide::Right))
}

#[derive(Debug, Clone)]
pub struct PositionedSideButton<'a> {
    pub button: &'a LayoutButton,
    pub rect: RectF,
}

pub fn side_rects<'a>(layout: &'a LayoutModel, island: RectF) -> Vec<PositionedSideButton<'a>> {
    let d = layout.button_diameter;
    let g = layout.gap;
    let mut left: Vec<&LayoutButton> = layout
        .buttons
        .iter()
        .filter(|b| b.side == LayoutSide::Left)
        .collect();
    let mut right: Vec<&LayoutButton> = layout
        .buttons
        .iter()
        .filter(|b| b.side == LayoutSide::Right)
        .collect();
    let mut bottom: Vec<&LayoutButton> = layout
        .buttons
        .iter()
        .filter(|b| b.side == LayoutSide::Bottom)
        .collect();
    left.sort_by_key(|b| b.slot);
    right.sort_by_key(|b| b.slot);
    bottom.sort_by_key(|b| b.slot);

    let column_bottom = island.height.max(side_column_extent(layout));
    let (first, span) = match (bottom.first(), bottom.last()) {
        (Some(f), Some(l)) => (f64::from(f.slot), f64::from(l.slot - f.slot + 1)),
        _ => (0.0, 0.0),
    };

    let mut out = Vec::with_capacity(left.len() + right.len() + bottom.len());
    for b in left {
        out.push(PositionedSideButton {
            button: b,
            rect: RectF {
                x: island.x - g - d,
                y: island.y + f64::from(b.slot) * (d + g),
                width: d,
                height: d,
            },
        });
    }
    for b in right {
        out.push(PositionedSideButton {
            button: b,
            rect: RectF {
                x: island.x + island.width + g,
                y: island.y + f64::from(b.slot) * (d + g),
                width: d,
                height: d,
            },
        });
    }
    for b in bottom {
        out.push(PositionedSideButton {
            button: b,
            rect: RectF {
                x: island.x + island.width / 2.0 - (span * d + (span - 1.0) * g) / 2.0
                    + (f64::from(b.slot) - first) * (d + g),
                y: island.y + column_bottom + g,
                width: d,
                height: d,
            },
        });
    }
    out
}

pub fn fit_surface(
    width: f64,
    height: f64,
    vw: f64,
    vh: f64,
    layout: Option<&LayoutModel>,
) -> FitResult {
    let vw = vw.max(1.0);
    let vh = vh.max(1.0);
    let w = width.min((vw - 64.0).max(1.0)).max(1.0);
    let h = height.min((vh - 64.0).max(1.0)).max(1.0);

    let Some(layout) = layout.filter(|l| !l.buttons.is_empty()) else {
        return FitResult {
            width: w,
            height: h,
            button_scale: 1.0,
        };
    };

    let count = |side: LayoutSide| -> f64 {
        let slots: Vec<u32> = layout
            .buttons
            .iter()
            .filter(|b| b.side == side)
            .map(|b| b.slot)
            .collect();
        if slots.is_empty() {
            0.0
        } else if side == LayoutSide::Bottom {
            let min = *slots.iter().min().unwrap_or(&0);
            let max = *slots.iter().max().unwrap_or(&0);
            f64::from(max - min + 1)
        } else {
            f64::from(*slots.iter().max().unwrap_or(&0) + 1)
        }
    };

    let l = count(LayoutSide::Left);
    let r = count(LayoutSide::Right);
    let b = count(LayoutSide::Bottom);
    let d = layout.button_diameter;
    let g = layout.gap;

    let left = if l > 0.0 { d + g } else { 0.0 };
    let right = if r > 0.0 { d + g } else { 0.0 };
    let horizontal = left + right;
    let row = if b > 0.0 { b * d + (b - 1.0) * g } else { 0.0 };
    let max_lr = l.max(r);
    let column = if max_lr > 0.0 {
        max_lr * d + (max_lr - 1.0) * g
    } else {
        0.0
    };
    let below = if b > 0.0 { d + g } else { 0.0 };

    let denom_x = 1.0_f64
        .max(horizontal)
        .max(row)
        .max(left + row / 2.0)
        .max(right + row / 2.0);
    let denom_y = 1.0_f64.max(column + below);
    let button_scale = 1.0_f64.min((vw - 1.0) / denom_x).min((vh - 1.0) / denom_y);

    let fit_w = w
        .min(vw - horizontal * button_scale)
        .min(2.0 * vw - (2.0 * left + row) * button_scale)
        .min(2.0 * vw - (2.0 * right + row) * button_scale)
        .max(1.0);
    let fit_h = h.min(vh - below * button_scale).max(1.0);

    FitResult {
        width: fit_w,
        height: fit_h,
        button_scale,
    }
}

pub fn effective_layout(layout: &LayoutModel, button_scale: f64) -> LayoutModel {
    LayoutModel {
        version: layout.version,
        preset: layout.preset,
        button_diameter: (layout.button_diameter * button_scale)
            .round()
            .clamp(1.0, 256.0),
        gap: (layout.gap * button_scale).round().clamp(0.0, 256.0),
        buttons: layout.buttons.clone(),
    }
}

pub fn clamp_union(
    rects: &[RectF],
    desired_x: f64,
    desired_y: f64,
    vw: f64,
    vh: f64,
) -> (f64, f64) {
    if rects.is_empty() {
        return (desired_x, desired_y);
    }
    let min_x = rects.iter().map(|r| r.x).fold(f64::INFINITY, f64::min);
    let min_y = rects.iter().map(|r| r.y).fold(f64::INFINITY, f64::min);
    let max_x = rects
        .iter()
        .map(|r| r.x + r.width)
        .fold(f64::NEG_INFINITY, f64::max);
    let max_y = rects
        .iter()
        .map(|r| r.y + r.height)
        .fold(f64::NEG_INFINITY, f64::max);
    let box_w = max_x - min_x;
    let box_h = max_y - min_y;
    (
        desired_x.clamp(-min_x, (vw - min_x - box_w).max(-min_x)),
        desired_y.clamp(-min_y, (vh - min_y - box_h).max(-min_y)),
    )
}

pub fn visible_views(settings: &Settings) -> Vec<IslandView> {
    let base = [
        IslandView::Terminal,
        IslandView::Monitor,
        IslandView::Ai,
        IslandView::Settings,
    ];
    base.into_iter()
        .filter(|id| {
            if matches!(id, IslandView::Terminal | IslandView::Settings) {
                return true;
            }
            if *id == IslandView::Monitor && !settings.hardware_monitor {
                return false;
            }
            let wire = view_wire_name(*id);
            settings
                .module_registry
                .modules()
                .iter()
                .find(|m| {
                    serde_json::to_value(&m.id)
                        .ok()
                        .as_ref()
                        .and_then(|v| v.as_str())
                        == Some(wire)
                })
                .is_none_or(|m| m.enabled)
        })
        .collect()
}

pub fn next_view(view: IslandView, direction: i32, ids: &[IslandView]) -> Option<IslandView> {
    let cur = ids.iter().position(|v| *v == view)? as isize;
    let target = cur + direction as isize;
    if target < 0 || target >= ids.len() as isize {
        return None;
    }
    ids.get(target as usize).copied()
}

pub fn swipe_axis(dx: f64, dy: f64) -> &'static str {
    if dx.hypot(dy) < SWIPE_SLOP {
        "pending"
    } else if dx.abs() > dy.abs() {
        "x"
    } else {
        "y"
    }
}

pub fn update_drag_velocity(prev_v: f64, prev_x: f64, x: f64, dt_ms: f64) -> f64 {
    if dt_ms > 0.0 {
        let inst = (x - prev_x) / dt_ms;
        0.7 * inst + 0.3 * prev_v
    } else {
        prev_v
    }
}

pub fn project_distance(velocity_px_per_ms: f64) -> f64 {
    let d = 0.99;
    velocity_px_per_ms * d / (1.0 - d)
}

pub fn swipe_direction(
    dx: f64,
    dy: f64,
    width: f64,
    velocity_px_per_ms: f64,
    page: usize,
    count: usize,
) -> i32 {
    if !width.is_finite() || width <= 0.0 || swipe_axis(dx, dy) != "x" {
        return 0;
    }
    let travel = if velocity_px_per_ms.abs() >= FLICK_VELOCITY {
        if dx.abs() > SWIPE_SLOP && velocity_px_per_ms.signum() != dx.signum() {
            return 0;
        }
        velocity_px_per_ms
    } else {
        let t = dx + project_distance(velocity_px_per_ms);
        if t.abs() <= width * 0.5 {
            return 0;
        }
        t
    };
    let dir = if travel < 0.0 { 1 } else { -1 };
    let next = page as isize + dir as isize;
    if next < 0 || next >= count as isize {
        0
    } else {
        dir
    }
}

pub fn rubberband(overshoot: f64, dimension: f64) -> f64 {
    if !dimension.is_finite() || dimension <= 0.0 {
        return 0.0;
    }
    let constant = 0.55;
    (overshoot * dimension * constant) / (dimension + constant * overshoot.abs())
}

pub fn swipe_offset(dx: f64, page: usize, count: usize, width: f64) -> f64 {
    if (dx > 0.0 && page == 0) || (dx < 0.0 && page + 1 >= count) {
        rubberband(dx, width)
    } else {
        dx
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SideButtonView {
    pub id: String,
    pub side: String,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    pub radius: f64,
    pub pose_x: f64,
    pub pose_y: f64,
    pub scale: f64,
    pub opacity: f64,
    pub interactive: bool,
    pub neck_path: String,
    pub icon: String,
    pub label: String,
    pub tooltip: String,
    pub quick: bool,
    pub lit: bool,
    pub is_back: bool,
    pub action_json: String,
    pub back_view: String,
}

#[derive(Debug, Clone)]
pub struct ShellFrame {
    pub panel_x: f64,
    pub panel_y: f64,
    pub panel_w: f64,
    pub panel_h: f64,
    pub radius: f64,
    pub target_w: f64,
    pub target_h: f64,
    pub glass_open: f64,
    pub hand_off_fade: f64,
    pub notch_progress: f64,
    pub notch_path: String,
    pub is_notching: bool,
    pub arrived: bool,
    pub is_withdrawing: bool,
    pub animating: bool,
    pub side_interactive: bool,
    pub side_buttons_rev: u64,
    pub geometry_report: Option<GeometryReport>,
}

#[derive(Clone, PartialEq, Eq)]
enum SideButtonsKey {
    Empty,
    HiddenLarge {
        layout_rev: u64,
        launcher_rev: u64,
        view: IslandView,
        back_target: IslandView,
        dnd: bool,
        game_mode: bool,
        live_flags: LiveQuickFlags,
    },
    Populated {
        panel_bits: [u64; 4],
        layout_rev: u64,
        launcher_rev: u64,
        d_bits: u64,
        g_bits: u64,
        progress_bits: u64,
        interactive: bool,
        view: IslandView,
        back_target: IslandView,
        dnd: bool,
        game_mode: bool,
        live_flags: LiveQuickFlags,
    },
}

#[derive(Clone, PartialEq, Eq, Default)]
struct ReportDedupKey {
    initialized: bool,
    still_native: bool,
    state_rev: u32,
    mode_tag: u8,
    scale_c: i64,
    settled: bool,
    rects: Vec<[i64; 5]>,
}

fn mode_tag(mode: IslandMode) -> u8 {
    match mode {
        IslandMode::Still => 0,
        IslandMode::Hover => 1,
        IslandMode::Large => 2,
    }
}

fn quantize_tenth(v: f64) -> i64 {
    (v * 10.0).round() as i64
}

fn rebuild_action_cache(layout: &LayoutModel) -> HashMap<String, String> {
    let mut map = HashMap::with_capacity(layout.buttons.len());
    for b in &layout.buttons {
        PERF_COUNTERS
            .action_json_serializations
            .fetch_add(1, Ordering::Relaxed);
        let json = serde_json::to_string(&b.action).unwrap_or_else(|_| "{}".into());
        map.insert(b.id.clone(), json);
    }
    map
}

pub struct ShellAnimator {
    pub state: IslandState,
    pub settings: Settings,
    pub layout: LayoutModel,
    pub unchanged_sizing: bool,
    pub launcher: LauncherChanged,
    pub native_pill: Option<RoundedRect>,
    pub native_output: String,
    pub viewport_w: f64,
    pub viewport_h: f64,
    pub scale: f64,
    pub content_w: Option<f64>,
    pub content_h: Option<f64>,
    pub palette_open: bool,
    /// Docked island extensions (the colour picker): extra input/blur rects in window
    /// coordinates, reported while the island is large (QML `Shell.report_extension`).
    pub extensions: std::collections::BTreeMap<String, RoundedRect>,
    pub hover_size: (f64, f64),
    pub live_flags: LiveQuickFlags,

    width_spring: Spring1D,
    height_spring: Spring1D,
    spring_delay_left: f64,
    side_progress: f64,
    side_spring: Spring1D,
    side_delay_left: f64,
    side_withdraw_from: f64,
    side_withdraw_elapsed: f64,
    side_interactive: bool,
    withdrawing: bool,
    previous_mode: IslandMode,
    previous_palette: bool,
    notch_span: f64,
    glass_fade: GlassFade,
    glass_now: f64,
    arrived: bool,
    still_elapsed_ms: f64,
    morph_active: bool,
    offset_x_cur: f64,
    offset_y_cur: f64,
    back_history: Vec<IslandView>,
    shown_view: IslandView,
    going_back: bool,
    last_report_key: ReportDedupKey,
    cached_views: Vec<&'static str>,
    cached_views_json: String,
    views_rev: u64,
    layout_rev: u64,
    launcher_rev: u64,
    cached_action_jsons: HashMap<String, String>,
    last_side_key: Option<SideButtonsKey>,
    cached_side_buttons_json: String,
    side_buttons_rev: u64,
    dirty: bool,
}

impl ShellAnimator {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        state: IslandState,
        settings: Settings,
        layout: LayoutChanged,
        launcher: LauncherChanged,
        native_pill: Option<RoundedRect>,
        native_output: String,
        viewport_w: f64,
        viewport_h: f64,
        scale: f64,
    ) -> Self {
        let initial_views: Vec<&'static str> = visible_views(&settings)
            .into_iter()
            .map(view_wire_name)
            .collect();
        PERF_COUNTERS
            .views_json_serializations
            .fetch_add(1, Ordering::Relaxed);
        let initial_views_json =
            serde_json::to_string(&initial_views).unwrap_or_else(|_| "[]".into());
        let initial_actions = rebuild_action_cache(&layout.layout);
        let mut anim = Self {
            shown_view: state.view,
            previous_mode: state.mode,
            state,
            settings,
            layout: layout.layout,
            unchanged_sizing: layout.unchanged_sizing,
            launcher,
            native_pill,
            native_output,
            viewport_w: viewport_w.max(1.0),
            viewport_h: viewport_h.max(1.0),
            scale: scale.max(1.0),
            content_w: None,
            content_h: None,
            palette_open: false,
            extensions: std::collections::BTreeMap::new(),
            hover_size: (380.0, 168.0),
            live_flags: LiveQuickFlags::default(),
            width_spring: Spring1D::new(150.0, SpringParams::monolith_ui()),
            height_spring: Spring1D::new(42.0, SpringParams::monolith_ui()),
            spring_delay_left: 0.0,
            side_progress: 0.0,
            side_spring: Spring1D::new(0.0, SpringParams::side_emergence()),
            side_delay_left: 0.0,
            side_withdraw_from: 0.0,
            side_withdraw_elapsed: 0.0,
            side_interactive: false,
            withdrawing: false,
            previous_palette: false,
            notch_span: NOTCH_MORPH_SPAN,
            glass_fade: GLASS_OPEN,
            glass_now: 1.0,
            arrived: native_pill.is_some(),
            still_elapsed_ms: BLUR_RELEASE_MS as f64 + 1.0,
            morph_active: false,
            offset_x_cur: 0.0,
            offset_y_cur: 0.0,
            back_history: Vec::new(),
            going_back: false,
            last_report_key: ReportDedupKey::default(),
            cached_views: initial_views,
            cached_views_json: initial_views_json,
            views_rev: 1,
            layout_rev: 1,
            launcher_rev: 1,
            cached_action_jsons: initial_actions,
            last_side_key: None,
            cached_side_buttons_json: "[]".to_owned(),
            side_buttons_rev: 0,
            dirty: true,
        };
        let (tw, th, _, _) = anim.compute_targets();
        anim.width_spring.value = tw;
        anim.width_spring.target = tw;
        anim.height_spring.value = th;
        anim.height_spring.target = th;
        anim.offset_x_cur = anim.settings.offset_x;
        anim.offset_y_cur = anim.settings.offset_y;
        if anim.state.mode == IslandMode::Large {
            anim.side_progress = 1.0;
            anim.side_spring.value = 1.0;
            anim.side_spring.target = 1.0;
            anim.side_interactive = true;
            anim.arrived = false;
        } else {
            anim.arrived = anim.native_pill.is_some() && anim.state.mode == IslandMode::Still;
        }
        anim
    }

    pub fn set_viewport(&mut self, w: f64, h: f64, scale: f64) {
        let w = w.max(1.0);
        let h = h.max(1.0);
        let scale = scale.max(1.0);
        if (self.viewport_w - w).abs() > 0.5
            || (self.viewport_h - h).abs() > 0.5
            || (self.scale - scale).abs() > 0.01
        {
            self.viewport_w = w;
            self.viewport_h = h;
            self.scale = scale;
            self.retarget(false);
        }
    }

    pub fn set_native_pill(&mut self, pill: Option<RoundedRect>, output: String) {
        self.native_pill = pill;
        self.native_output = output;
        self.last_report_key.initialized = false;
        self.retarget(true);
    }

    pub fn set_content_size(&mut self, w: Option<f64>, h: Option<f64>) {
        let same_w = match (self.content_w, w) {
            (Some(a), Some(b)) => (a - b).abs() < 2.0,
            (None, None) => true,
            _ => false,
        };
        let same_h = match (self.content_h, h) {
            (Some(a), Some(b)) => (a - b).abs() < 2.0,
            (None, None) => true,
            _ => false,
        };
        if !same_w || !same_h {
            self.content_w = w;
            self.content_h = h;
            self.retarget(false);
        }
    }

    pub fn set_hover_size(&mut self, w: f64, h: f64) {
        let next = (w.clamp(150.0, 900.0), h.clamp(42.0, 900.0));
        if (self.hover_size.0 - next.0).abs() >= 1.0 || (self.hover_size.1 - next.1).abs() >= 1.0 {
            self.hover_size = next;
            self.retarget(false);
        }
    }

    /// Set (`Some`) or clear (`None`) one docked extension rect. Returns whether it changed.
    pub fn set_extension(&mut self, id: &str, rect: Option<RoundedRect>) -> bool {
        let rect = rect.filter(|r| {
            [r.x, r.y, r.width, r.height, r.radius]
                .iter()
                .all(|v| v.is_finite())
                && r.width >= 1.0
                && r.height >= 1.0
        });
        match rect {
            Some(r) => self.extensions.insert(id.to_owned(), r) != Some(r),
            None => self.extensions.remove(id).is_some(),
        }
    }

    pub fn set_palette(&mut self, open: bool) {
        if self.palette_open != open {
            self.palette_open = open;
            self.retarget(false);
        }
    }

    pub fn set_state(&mut self, next: IslandState) {
        if next.view != self.shown_view {
            // Measurements belong to the previously selected pane.
            self.content_w = None;
            self.content_h = None;
            if !self.going_back {
                self.back_history.push(self.shown_view);
                if self.back_history.len() > 24 {
                    self.back_history.remove(0);
                }
            }
            self.going_back = false;
            self.shown_view = next.view;
        }
        self.state = next;
        self.retarget(false);
    }

    pub fn set_settings(&mut self, next: Settings) {
        self.settings = next;
        let next_views: Vec<&'static str> = visible_views(&self.settings)
            .into_iter()
            .map(view_wire_name)
            .collect();
        if next_views != self.cached_views {
            PERF_COUNTERS
                .views_json_serializations
                .fetch_add(1, Ordering::Relaxed);
            self.cached_views_json =
                serde_json::to_string(&next_views).unwrap_or_else(|_| "[]".into());
            self.cached_views = next_views;
            self.views_rev += 1;
        }
        self.offset_x_cur = self.settings.offset_x;
        self.offset_y_cur = self.settings.offset_y;
        self.retarget(false);
    }

    pub fn set_layout(&mut self, next: LayoutChanged) {
        self.layout = next.layout;
        self.unchanged_sizing = next.unchanged_sizing;
        self.layout_rev += 1;
        self.cached_action_jsons = rebuild_action_cache(&self.layout);
        self.retarget(false);
    }

    pub fn set_launcher(&mut self, next: LauncherChanged) {
        self.launcher = next;
        self.launcher_rev += 1;
        self.retarget(false);
    }

    pub fn views_json(&self) -> &str {
        &self.cached_views_json
    }

    pub fn views_rev(&self) -> u64 {
        self.views_rev
    }

    pub fn side_buttons_json(&self) -> &str {
        &self.cached_side_buttons_json
    }

    pub fn previous_back_view(&self) -> IslandView {
        for v in self.back_history.iter().rev() {
            if *v != self.state.view {
                return *v;
            }
        }
        IslandView::Terminal
    }

    pub fn pop_back_target(&mut self) -> IslandView {
        while self
            .back_history
            .last()
            .is_some_and(|v| *v == self.state.view)
        {
            self.back_history.pop();
        }
        let target = self.back_history.pop().unwrap_or(IslandView::Terminal);
        if target == IslandView::Terminal {
            self.back_history.clear();
        }
        self.going_back = true;
        target
    }

    fn visible_layout_model(&self) -> LayoutModel {
        let enabled: Vec<IslandView> = self
            .launcher
            .items
            .iter()
            .filter(|i| i.enabled && i.known)
            .filter_map(|i| i.view)
            .collect();
        visible_layout(&self.layout, &enabled)
    }

    fn compute_targets(&self) -> (f64, f64, FitResult, LayoutModel) {
        let visible = self.visible_layout_model();
        let (custom_w, custom_h) = preset_size(&self.layout.preset);
        let sized = if !self.unchanged_sizing {
            custom_w
        } else if self.state.view == IslandView::Terminal {
            1040.0
        } else {
            640.0
        };
        let compact = if self.state.view == IslandView::Launcher {
            Some(LAUNCHER_WIDTH)
        } else if is_compact_view(self.state.view) {
            Some(
                sized
                    .max(LAUNCHER_WIDTH)
                    .min(LAUNCHER_WIDTH.max(self.content_w.unwrap_or(0.0))),
            )
        } else {
            None
        };

        let width = match self.state.mode {
            IslandMode::Still => 150.0,
            IslandMode::Hover => self.hover_size.0,
            IslandMode::Large => compact.unwrap_or(sized),
        };
        let base_h = match self.state.mode {
            IslandMode::Still => 42.0,
            IslandMode::Hover => self.hover_size.1,
            IslandMode::Large => match self.state.view {
                IslandView::Terminal => 672.0,
                IslandView::Monitor => 500.0,
                IslandView::Ai => 740.0,
                _ => 640.0,
            },
        };
        let max_h = if self.state.mode == IslandMode::Large && !self.unchanged_sizing {
            custom_h
        } else {
            base_h
        };

        let fits_content =
            self.state.mode == IslandMode::Large && self.state.view != IslandView::Terminal;
        let fit_floor = (if self.palette_open {
            560.0
        } else {
            MIN_FIT_HEIGHT
        })
        .max(side_column_extent(&visible));
        let height = if fits_content {
            if let Some(ch) = self.content_h {
                max_h.min(fit_floor.max(ch))
            } else {
                max_h
            }
        } else {
            max_h
        };

        let layout_opt = (self.state.mode == IslandMode::Large).then_some(&visible);
        let fit = fit_surface(width, height, self.viewport_w, self.viewport_h, layout_opt);
        let eff_layout = effective_layout(&visible, fit.button_scale);

        let (target_w, target_h) = if self.state.mode == IslandMode::Still {
            if let Some(pill) = self.native_pill {
                (pill.width, pill.height)
            } else {
                (fit.width, fit.height)
            }
        } else {
            (fit.width, fit.height)
        };
        (target_w, target_h, fit, eff_layout)
    }

    fn speed(&self) -> f64 {
        self.settings.animation_speed
    }

    fn retarget(&mut self, immediate_relocate: bool) {
        let (target_w, target_h, _, _) = self.compute_targets();
        let reduced = self.settings.reduce_motion;
        let cur_w = self.width_spring.value;
        let cur_h = self.height_spring.value;

        if let Some(pill) = self.native_pill {
            if self.state.mode != IslandMode::Still {
                self.notch_span = notch_morph_span(pill.height, target_h);
            } else if self.previous_mode != IslandMode::Still {
                self.notch_span = notch_morph_span(pill.height, cur_h);
            }
        }

        let entering_still =
            self.previous_mode != IslandMode::Still && self.state.mode == IslandMode::Still;
        let entering_large =
            self.previous_mode != IslandMode::Large && self.state.mode == IslandMode::Large;
        let withdrawing =
            self.previous_mode == IslandMode::Large && self.state.mode != IslandMode::Large;
        let palette_only = self.previous_palette != self.palette_open
            && self.state.mode == IslandMode::Large
            && !withdrawing;
        self.previous_mode = self.state.mode;
        self.previous_palette = self.palette_open;
        // Repeated snapshots/viewport updates during the same close must not
        // cancel the original lead or restart the side-controls tween.
        self.withdrawing =
            withdrawing || (self.withdrawing && self.state.mode != IslandMode::Large);

        if entering_still {
            self.still_elapsed_ms = 0.0;
        }
        if self.state.mode != IslandMode::Still {
            self.arrived = false;
        }

        if self.state.mode != IslandMode::Still {
            self.glass_fade = GLASS_OPEN;
            self.glass_now = 1.0;
        } else {
            self.glass_fade = glass_fade_plan(cur_h, target_h, false, self.glass_now);
            self.glass_now = glass_openness(self.glass_fade, cur_h);
        }

        if immediate_relocate || reduced || palette_only {
            self.width_spring.value = target_w;
            self.width_spring.target = target_w;
            self.width_spring.velocity = 0.0;
            self.height_spring.value = target_h;
            self.height_spring.target = target_h;
            self.height_spring.velocity = 0.0;
            self.spring_delay_left = 0.0;
            let active = self.state.mode == IslandMode::Large;
            self.side_progress = if active { 1.0 } else { 0.0 };
            self.side_spring.value = self.side_progress;
            self.side_spring.target = self.side_progress;
            self.side_spring.velocity = 0.0;
            self.side_delay_left = 0.0;
            self.side_interactive = active;
            self.morph_active = false;
            if self.native_pill.is_some() && self.state.mode == IslandMode::Still {
                self.arrived = true;
            }
        } else {
            let speed = self.speed();
            self.width_spring.params = SpringParams::axis_spring(cur_w, target_w, true, speed);
            self.width_spring.set_target(target_w);
            self.height_spring.params = SpringParams::axis_spring(cur_h, target_h, false, speed);
            self.height_spring.set_target(target_h);
            if withdrawing {
                // IslandSurface.tsx:158; this lead also pairs with the CSS delay.
                self.spring_delay_left = WITHDRAW_LEAD;
            } else if !self.withdrawing {
                self.spring_delay_left = 0.0;
            }

            let active = self.state.mode == IslandMode::Large;
            if entering_large {
                self.side_spring.params = SpringParams::side_emergence();
                self.side_spring.set_target(1.0);
                self.side_delay_left = arrival_time(cur_w, cur_h, target_w, target_h, speed);
            } else if !active {
                self.side_delay_left = 0.0;
                if withdrawing {
                    self.side_withdraw_from = self.side_progress;
                    self.side_withdraw_elapsed = 0.0;
                }
                self.side_interactive = false;
            }
            self.morph_active = (target_w - cur_w).abs() > 0.25
                || (target_h - cur_h).abs() > 0.25
                || (active && self.side_progress < 0.999)
                || (!active && self.side_progress > 0.001);
        }

        self.dirty = true;
    }

    pub fn panel_w_cached(&self) -> f64 {
        self.width_spring.value
    }

    pub fn is_animating(&self) -> bool {
        let blur_held =
            self.state.mode == IslandMode::Still && self.still_elapsed_ms < BLUR_RELEASE_MS as f64;
        self.morph_active || blur_held || self.dirty
    }

    pub fn step(&mut self, dt_secs: f64) -> ShellFrame {
        PERF_COUNTERS.step_calls.fetch_add(1, Ordering::Relaxed);
        let dt = dt_secs.max(0.0);
        self.dirty = false;
        let (target_w, target_h, _, eff_layout) = self.compute_targets();

        if self.state.mode == IslandMode::Still {
            self.still_elapsed_ms += dt * 1000.0;
        }

        let spring_dt = (dt - self.spring_delay_left).max(0.0);
        let mut springs_moving = self.spring_delay_left > 0.0;
        self.spring_delay_left = (self.spring_delay_left - dt).max(0.0);
        if self.spring_delay_left == 0.0 && !self.settings.reduce_motion {
            // The bridge asks for a zero-dt snapshot after IPC updates. A
            // snapshot must not advertise a moving spring as settled.
            let w_moving = self.width_spring.step(spring_dt);
            let h_moving = self.height_spring.step(spring_dt);
            springs_moving = w_moving || h_moving;
        }

        let active = self.state.mode == IslandMode::Large;
        let mut side_moving = false;
        if self.settings.reduce_motion {
            self.side_progress = if active { 1.0 } else { 0.0 };
            self.side_interactive = active;
        } else if active {
            let side_dt = (dt - self.side_delay_left).max(0.0);
            self.side_delay_left = (self.side_delay_left - dt).max(0.0);
            side_moving = self.side_delay_left > 0.0 || self.side_spring.step(side_dt);
            self.side_progress = self.side_spring.value;
            self.side_interactive |= self.side_progress >= 0.985 || !side_moving;
        } else {
            self.side_interactive = false;
            if self.side_progress > 0.0 {
                // SideControls.tsx:114: unscaled 110 ms with EASE_OUT.
                self.side_withdraw_elapsed += dt;
                let t = (self.side_withdraw_elapsed / WITHDRAW_SECONDS).min(1.0);
                self.side_progress = self.side_withdraw_from * remaining_ease_out(t);
                self.side_spring.value = self.side_progress;
                self.side_spring.velocity = 0.0;
                side_moving = self.side_progress > 0.0;
            }
        }

        self.morph_active = springs_moving || side_moving;
        if !self.morph_active {
            self.withdrawing = false;
        }
        let cur_w = self.width_spring.value;
        let cur_h = self.height_spring.value;

        self.glass_now = if self.state.mode != IslandMode::Still {
            1.0
        } else {
            glass_openness(self.glass_fade, cur_h)
        };

        let (base_x, base_y) = if let Some(pill) = self.native_pill {
            if self.state.mode == IslandMode::Still && !self.morph_active {
                (pill.x, pill.y)
            } else {
                (pill.x + pill.width / 2.0 - cur_w / 2.0, pill.y)
            }
        } else {
            ((self.viewport_w - cur_w) / 2.0, 8.0)
        };

        let raw_rect = RectF {
            x: base_x,
            y: base_y,
            width: cur_w,
            height: cur_h,
        };
        let raw_sides = if active || self.side_progress > 0.001 {
            side_rects(&eff_layout, raw_rect)
        } else {
            Vec::new()
        };

        let (tx, ty) = if self.state.mode == IslandMode::Still {
            (0.0, 0.0)
        } else {
            let mut union_rects = vec![raw_rect];
            union_rects.extend(raw_sides.iter().map(|s| s.rect));
            clamp_union(
                &union_rects,
                self.offset_x_cur,
                self.offset_y_cur,
                self.viewport_w,
                self.viewport_h,
            )
        };

        let panel_x = base_x + tx;
        let panel_y = base_y + ty;
        let moved_rect = RectF {
            x: panel_x,
            y: panel_y,
            width: cur_w,
            height: cur_h,
        };

        let radius = if self.native_pill.is_some() {
            // IslandSurface.tsx onUpdate: native shells derive their radius from the
            // drawn height, even after the actor has already published Still.
            surface_radius(cur_h)
        } else if self.state.mode == IslandMode::Still {
            20.0
        } else {
            28.0_f64.min((target_h * 0.34).round())
        };

        let (hand_off, notch_p, notch_p_path) = if let Some(pill) = self.native_pill {
            let fade = hand_off_fade(cur_w, cur_h, pill.width, pill.height);
            let np = notch_progress(cur_h, pill.height, self.notch_span);
            let bw = if self.settings.notch_border_enabled {
                self.settings.notch_border_width
            } else {
                0.0
            };
            let path = if np > 0.0 {
                notch_morph_path(cur_w, cur_h, radius, np, bw)
            } else {
                String::new()
            };
            if self.state.mode == IslandMode::Still
                && (fade <= 0.0
                    || ((cur_w - pill.width).abs() < 0.5 && (cur_h - pill.height).abs() < 0.5))
            {
                self.arrived = true;
            } else if self.state.mode != IslandMode::Still {
                self.arrived = false;
            }
            (fade, np, path)
        } else {
            self.arrived = false;
            (1.0, 0.0, String::new())
        };

        let sides_visible = active || self.side_progress > 0.001;
        let final_sides = if sides_visible {
            side_rects(&eff_layout, moved_rect)
        } else {
            Vec::new()
        };
        let d = eff_layout.button_diameter;
        let g = eff_layout.gap;
        let back_target = self.previous_back_view();

        let mut side_report_rects = Vec::with_capacity(final_sides.len());
        if self.state.mode == IslandMode::Large && self.side_progress > 0.001 {
            for sb in &final_sides {
                let side_str = match sb.button.side {
                    LayoutSide::Left => "left",
                    LayoutSide::Right => "right",
                    LayoutSide::Bottom => "bottom",
                };
                if self.side_interactive {
                    side_report_rects.push(RoundedRect {
                        x: sb.rect.x,
                        y: sb.rect.y,
                        width: sb.rect.width,
                        height: sb.rect.height,
                        radius: sb.rect.width / 2.0,
                    });
                } else {
                    let pose = side_pose(side_str, d, g, self.side_progress);
                    let face_w = sb.rect.width * pose.scale;
                    if face_w >= 2.0 {
                        let face_x = sb.rect.x + sb.rect.width / 2.0 + pose.x - face_w / 2.0;
                        let face_y = sb.rect.y + sb.rect.height / 2.0 + pose.y - face_w / 2.0;
                        side_report_rects.push(RoundedRect {
                            x: face_x,
                            y: face_y,
                            width: face_w,
                            height: face_w,
                            radius: face_w / 2.0,
                        });
                    }
                }
            }
        }

        let side_key = if !sides_visible {
            SideButtonsKey::Empty
        } else if self.side_progress <= 0.001 {
            SideButtonsKey::HiddenLarge {
                layout_rev: self.layout_rev,
                launcher_rev: self.launcher_rev,
                view: self.state.view,
                back_target,
                dnd: self.state.dnd,
                game_mode: self.state.game_mode,
                live_flags: self.live_flags.clone(),
            }
        } else {
            SideButtonsKey::Populated {
                panel_bits: [
                    panel_x.to_bits(),
                    panel_y.to_bits(),
                    cur_w.to_bits(),
                    cur_h.to_bits(),
                ],
                layout_rev: self.layout_rev,
                launcher_rev: self.launcher_rev,
                d_bits: d.to_bits(),
                g_bits: g.to_bits(),
                progress_bits: self.side_progress.to_bits(),
                interactive: active && self.side_interactive,
                view: self.state.view,
                back_target,
                dnd: self.state.dnd,
                game_mode: self.state.game_mode,
                live_flags: self.live_flags.clone(),
            }
        };

        if self.last_side_key.as_ref() != Some(&side_key) {
            match &side_key {
                SideButtonsKey::Empty => {
                    self.cached_side_buttons_json = "[]".to_owned();
                }
                SideButtonsKey::HiddenLarge { .. } | SideButtonsKey::Populated { .. } => {
                    let mut side_views = Vec::with_capacity(final_sides.len());
                    for sb in &final_sides {
                        let side_str = match sb.button.side {
                            LayoutSide::Left => "left",
                            LayoutSide::Right => "right",
                            LayoutSide::Bottom => "bottom",
                        };
                        let pose = side_pose(side_str, d, g, self.side_progress);
                        let neck = side_drop_path(side_str, d, g, self.side_progress);
                        let back =
                            side_back_for(&sb.button.action, self.state.view, Some(back_target));
                        let is_back = back.is_some();
                        let quick = is_quick_action(&sb.button.action);
                        let icon = if is_back {
                            "back"
                        } else {
                            action_icon(&sb.button.action)
                        };
                        let base_label = sb
                            .button
                            .label
                            .as_deref()
                            .unwrap_or_else(|| action_label(&sb.button.action));
                        let tooltip = if let Some(bv) = back {
                            format!("Back to {}", view_label(bv))
                        } else {
                            base_label.to_owned()
                        };
                        let lit = quick_active(&sb.button.action, &self.state, &self.live_flags);
                        let action_json = self
                            .cached_action_jsons
                            .get(&sb.button.id)
                            .cloned()
                            .unwrap_or_else(|| {
                                PERF_COUNTERS
                                    .action_json_serializations
                                    .fetch_add(1, Ordering::Relaxed);
                                serde_json::to_string(&sb.button.action)
                                    .unwrap_or_else(|_| "{}".into())
                            });

                        side_views.push(SideButtonView {
                            id: sb.button.id.clone(),
                            side: side_str.to_owned(),
                            x: sb.rect.x,
                            y: sb.rect.y,
                            width: sb.rect.width,
                            height: sb.rect.height,
                            radius: sb.rect.width / 2.0,
                            pose_x: pose.x,
                            pose_y: pose.y,
                            scale: pose.scale,
                            opacity: self.side_progress.clamp(0.0, 1.0),
                            interactive: active && self.side_interactive,
                            neck_path: neck,
                            icon: icon.to_owned(),
                            label: base_label.to_owned(),
                            tooltip,
                            quick,
                            lit,
                            is_back,
                            action_json,
                            back_view: back
                                .map(|v| view_wire_name(v).to_owned())
                                .unwrap_or_default(),
                        });
                    }
                    PERF_COUNTERS
                        .side_buttons_json_serializations
                        .fetch_add(1, Ordering::Relaxed);
                    self.cached_side_buttons_json =
                        serde_json::to_string(&side_views).unwrap_or_else(|_| "[]".into());
                }
            }
            self.last_side_key = Some(side_key);
            self.side_buttons_rev += 1;
        }

        let blur_held =
            self.state.mode == IslandMode::Still && self.still_elapsed_ms < BLUR_RELEASE_MS as f64;
        let report_settled = (!self.morph_active && !blur_held)
            || (self.state.mode == IslandMode::Still && !blur_held && self.native_pill.is_some());

        let mut all_rects = Vec::with_capacity(1 + side_report_rects.len());
        let primary = clip_rect_to_viewport(
            RoundedRect {
                x: panel_x,
                y: panel_y,
                width: cur_w,
                height: cur_h,
                radius,
            },
            self.viewport_w,
            self.viewport_h,
        );
        if let Some(p) = primary {
            all_rects.push(p);
        }
        for s in side_report_rects {
            if let Some(c) = clip_rect_to_viewport(s, self.viewport_w, self.viewport_h) {
                all_rects.push(c);
            }
        }
        if self.state.mode == IslandMode::Large {
            for e in self.extensions.values() {
                if let Some(c) = clip_rect_to_viewport(*e, self.viewport_w, self.viewport_h) {
                    all_rects.push(c);
                }
            }
        }

        let report = GeometryReport {
            state_rev: self.state.rev,
            mode: self.state.mode,
            scale: self.scale,
            settled: report_settled,
            rects: all_rects,
        };
        let still_native =
            self.state.mode == IslandMode::Still && report_settled && self.native_pill.is_some();
        let scale_c = (report.scale * 100.0).round() as i64;
        let m_tag = mode_tag(report.mode);
        let unchanged = self.last_report_key.initialized
            && self.last_report_key.still_native == still_native
            && self.last_report_key.state_rev == report.state_rev
            && self.last_report_key.scale_c == scale_c
            && (still_native
                || (self.last_report_key.mode_tag == m_tag
                    && self.last_report_key.settled == report.settled
                    && self.last_report_key.rects.len() == report.rects.len()
                    && report
                        .rects
                        .iter()
                        .zip(self.last_report_key.rects.iter())
                        .all(|(r, prev)| {
                            [
                                quantize_tenth(r.x),
                                quantize_tenth(r.y),
                                quantize_tenth(r.width),
                                quantize_tenth(r.height),
                                quantize_tenth(r.radius),
                            ] == *prev
                        })));
        let emit_report = if !unchanged {
            self.last_report_key.initialized = true;
            self.last_report_key.still_native = still_native;
            self.last_report_key.state_rev = report.state_rev;
            self.last_report_key.mode_tag = m_tag;
            self.last_report_key.scale_c = scale_c;
            self.last_report_key.settled = report.settled;
            self.last_report_key.rects.clear();
            if !still_native {
                self.last_report_key
                    .rects
                    .extend(report.rects.iter().map(|r| {
                        [
                            quantize_tenth(r.x),
                            quantize_tenth(r.y),
                            quantize_tenth(r.width),
                            quantize_tenth(r.height),
                            quantize_tenth(r.radius),
                        ]
                    }));
            }
            Some(report)
        } else {
            None
        };

        ShellFrame {
            panel_x,
            panel_y,
            panel_w: cur_w,
            panel_h: cur_h,
            radius,
            target_w,
            target_h,
            glass_open: self.glass_now,
            hand_off_fade: hand_off,
            notch_progress: notch_p,
            notch_path: notch_p_path,
            is_notching: self.native_pill.is_some() && notch_p > 0.0,
            arrived: self.arrived,
            is_withdrawing: self.withdrawing && springs_moving,
            animating: self.is_animating(),
            side_interactive: active && self.side_interactive,
            side_buttons_rev: self.side_buttons_rev,
            geometry_report: emit_report,
        }
    }

    pub fn view_labels_json() -> String {
        use std::collections::BTreeMap;
        let views = [
            IslandView::Terminal,
            IslandView::Monitor,
            IslandView::Ai,
            IslandView::Settings,
            IslandView::Notifications,
            IslandView::Clipboard,
            IslandView::Music,
            IslandView::QuickInfo,
            IslandView::Timer,
            IslandView::Calendar,
            IslandView::Scratchpad,
            IslandView::Downloads,
            IslandView::Controls,
            IslandView::Mixer,
            IslandView::Brightness,
            IslandView::Agents,
            IslandView::Updates,
            IslandView::Launcher,
            IslandView::Shelf,
            IslandView::Autoclicker,
        ];
        let map: BTreeMap<&str, &str> = views
            .into_iter()
            .map(|v| (view_wire_name(v), view_label(v)))
            .collect();
        serde_json::to_string(&map).unwrap_or_else(|_| "{}".into())
    }
}

fn clip_rect_to_viewport(r: RoundedRect, vw: f64, vh: f64) -> Option<RoundedRect> {
    if ![r.x, r.y, r.width, r.height].iter().all(|v| v.is_finite()) {
        return None;
    }
    let x = r.x.max(0.0);
    let y = r.y.max(0.0);
    let w = (r.x + r.width).min(vw) - x;
    let h = (r.y + r.height).min(vh) - y;
    if w < 1.0 || h < 1.0 {
        return None;
    }
    let rad = if r.radius.is_finite() {
        r.radius.clamp(0.0, 100.0)
    } else {
        0.0
    };
    Some(RoundedRect {
        x,
        y,
        width: w,
        height: h,
        radius: rad,
    })
}

/// Companion pixel width reservation matching `companionCharacters.ts`.
pub fn companion_notch_slot(character: crate::core::contract::settings::CompanionCharacter) -> f64 {
    use crate::core::contract::settings::CompanionCharacter;
    match character {
        CompanionCharacter::Isaac
        | CompanionCharacter::Companioncube
        | CompanionCharacter::Nurgling
        | CompanionCharacter::Hollowknight
        | CompanionCharacter::Necronwarriorhooded => 26.0,
        _ => 20.0,
    }
}

pub fn swipe_velocity_spring(velocity: f64, duration_s: f64) -> (Spring1D, f64) {
    let omega = (2.0 * PI) / duration_s;
    let params = SpringParams {
        stiffness: omega * omega,
        damping: 2.0 * omega,
        mass: 1.0,
        rest_delta: 0.5,
        rest_speed: 2.0,
    };
    let s = Spring1D::new(0.0, params);
    (s, velocity)
}

#[cfg(test)]
#[allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::field_reassign_with_default
)]
mod tests {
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
}
