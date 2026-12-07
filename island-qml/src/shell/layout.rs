// Shell geometry and layout fitting helpers.

use super::{LayoutButton, LayoutModel, LayoutPreset, LayoutSide};

pub const LAUNCHER_WIDTH: f64 = 560.0;
pub const MIN_FIT_HEIGHT: f64 = 80.0;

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
