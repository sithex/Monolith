// View pager swipe physics.

use super::{IslandView, Spring1D, SpringParams};
use std::f64::consts::PI;

pub const SWIPE_SLOP: f64 = 10.0;
pub const FLICK_VELOCITY: f64 = 0.3;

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
