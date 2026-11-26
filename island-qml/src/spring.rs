use std::f64::consts::PI;

pub const WITHDRAW_SECONDS: f64 = 0.11;
pub const WITHDRAW_LEAD: f64 = 0.07;
pub const BLUR_RELEASE_MS: u64 = 80;
pub const NOTCH_MORPH_SPAN: f64 = 72.0;
pub const HAND_OFF_HEIGHT: f64 = 14.0;
pub const HAND_OFF_WIDTH: f64 = 24.0;
pub const GLASS_STRETCH: f64 = 48.0;

/// Physical second-order spring parameters matching `motion-profile.ts`.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SpringParams {
    pub stiffness: f64,
    pub damping: f64,
    pub mass: f64,
    pub rest_delta: f64,
    pub rest_speed: f64,
}

impl SpringParams {
    /// Converts Framer Motion `(visual_duration, bounce)` into physical spring parameters,
    /// matching `uiSpring(0.28, 0.12)` in `island-tauri/ui/island/motion-profile.ts`.
    pub fn ui_spring(visual_duration: f64, bounce: f64) -> Self {
        let dur = visual_duration.max(0.01);
        let ratio = (1.0 - bounce).clamp(0.05, 1.0);
        let omega = (2.0 * PI) / dur;
        Self {
            stiffness: omega * omega,
            damping: 2.0 * ratio * omega,
            mass: 1.0,
            rest_delta: 0.15,
            rest_speed: 0.4,
        }
    }

    /// Monolith default UI spring (`SPRING.ui`: visualDuration = 0.28 s, bounce = 0.12).
    pub fn monolith_ui() -> Self {
        Self::ui_spring(0.28, 0.12)
    }

    /// Physical axis spring matching `axisSpring(from, to, axis)` in `motion-profile.ts`:
    /// Grow: width 0.44s / height 0.38s, ratio >= 0.85 (clamped so overshoot <= 12 px).
    /// Shrink: width 0.30s / height 0.26s, ratio = 1.0 (critically damped).
    pub fn axis_spring(from: f64, to: f64, is_width: bool, speed_percent: f64) -> Self {
        let speed = clamp_speed(speed_percent);
        let growing = to > from;
        let base_dur = if is_width {
            if growing {
                0.44
            } else {
                0.30
            }
        } else if growing {
            0.38
        } else {
            0.26
        };
        let duration = base_dur / speed;
        let mut ratio: f64 = if growing { 0.85 } else { 1.0 };
        let travel = (to - from).abs();
        if growing && travel > 12.0 {
            let log = (12.0 / travel).ln();
            ratio = ratio.max(-log / (PI * PI + log * log).sqrt());
        }
        let omega = (2.0 * PI) / duration;
        Self {
            stiffness: omega * omega,
            damping: 2.0 * ratio * omega,
            mass: 1.0,
            rest_delta: 0.25,
            rest_speed: 0.5,
        }
    }

    /// Side-button emergence spring matching `SideControls.tsx` (`0.38s`, `zeta = 0.88`).
    pub fn side_emergence() -> Self {
        // SideControls.tsx supplies physical stiffness/damping directly;
        // only the hand-off (arrivalTime) depends on the global speed.
        let omega = (2.0 * PI) / 0.38;
        Self {
            stiffness: omega * omega,
            damping: 2.0 * 0.88 * omega,
            mass: 1.0,
            rest_delta: 0.001,
            rest_speed: 0.01,
        }
    }

    /// Analytical step response in `[0, ~1.0+overshoot]` at `seconds >= 0.0`,
    /// mirroring `springProgress` in `motion-profile.ts`.
    pub fn progress(&self, seconds: f64) -> f64 {
        if seconds <= 0.0 {
            return 0.0;
        }
        let w = (self.stiffness / self.mass).sqrt();
        let z = self.damping / (2.0 * (self.stiffness * self.mass).sqrt());
        let decay = (-z * w * seconds).exp();
        if z >= 1.0 {
            1.0 - decay * (1.0 + w * seconds)
        } else {
            let wd = w * (1.0 - z * z).sqrt();
            1.0 - decay * ((wd * seconds).cos() + (z * w / wd) * (wd * seconds).sin())
        }
    }
}

pub fn clamp_speed(percent: f64) -> f64 {
    if percent.is_finite() {
        percent.clamp(50.0, 200.0) / 100.0
    } else {
        1.0
    }
}

/// Time (seconds) until both axis springs reach >= 99% of travel, matching `arrivalTime` in `motion-profile.ts`.
pub fn arrival_time(from_w: f64, from_h: f64, to_w: f64, to_h: f64, speed_percent: f64) -> f64 {
    let mut springs = Vec::with_capacity(2);
    if (from_w - to_w).abs() > f64::EPSILON {
        springs.push(SpringParams::axis_spring(from_w, to_w, true, speed_percent));
    }
    if (from_h - to_h).abs() > f64::EPSILON {
        springs.push(SpringParams::axis_spring(
            from_h,
            to_h,
            false,
            speed_percent,
        ));
    }
    if springs.is_empty() {
        return 0.0;
    }
    for frame in 1..=480 {
        let t = f64::from(frame) / 240.0;
        if springs.iter().all(|s| s.progress(t) >= 0.99) {
            return t;
        }
    }
    2.0
}

/// 1-D stateful spring integrator supporting mid-flight interruption and re-targeting.
#[derive(Debug, Clone, Copy)]
pub struct Spring1D {
    pub value: f64,
    pub velocity: f64,
    pub target: f64,
    pub params: SpringParams,
}

impl Spring1D {
    pub fn new(initial: f64, params: SpringParams) -> Self {
        Self {
            value: initial,
            velocity: 0.0,
            target: initial,
            params,
        }
    }

    pub fn set_target(&mut self, target: f64) {
        self.target = target;
    }

    pub fn is_settled(&self) -> bool {
        (self.target - self.value).abs() <= self.params.rest_delta
            && self.velocity.abs() <= self.params.rest_speed
    }

    /// Sample the same damped oscillator as Framer, carrying velocity through retargets.
    /// Advancing by elapsed time (not a numerical substep) also keeps the phase at
    /// the next vsync after a dropped frame. Returns false when it snaps to rest.
    pub fn step(&mut self, dt_secs: f64) -> bool {
        if self.is_settled() {
            self.value = self.target;
            self.velocity = 0.0;
            return false;
        }
        let dt = dt_secs.max(0.0);
        let w2 = self.params.stiffness / self.params.mass;
        let decay_rate = self.params.damping / (2.0 * self.params.mass);
        let discriminant = w2 - decay_rate * decay_rate;
        let x = self.value - self.target;
        let v = self.velocity;
        let exp = (-decay_rate * dt).exp();
        let (cos, sin_over_rate) = if discriminant > 1e-9 {
            let wd = discriminant.sqrt();
            let (sin, cos) = (wd * dt).sin_cos();
            (exp * cos, exp * sin / wd)
        } else if discriminant < -1e-9 {
            let rate = (-discriminant).sqrt();
            let slow = ((rate - decay_rate) * dt).exp();
            let fast = (-(rate + decay_rate) * dt).exp();
            ((slow + fast) * 0.5, (slow - fast) / (2.0 * rate))
        } else {
            (exp, exp * dt)
        };
        self.value = self.target + x * cos + (v + decay_rate * x) * sin_over_rate;
        self.velocity = v * cos - (w2 * x + decay_rate * v) * sin_over_rate;
        if self.is_settled() {
            self.value = self.target;
            self.velocity = 0.0;
            false
        } else {
            true
        }
    }
}

/// Radius along the morphing shell (`surfaceRadius` in `motion-profile.ts`).
pub fn surface_radius(height: f64) -> f64 {
    if height.is_finite() {
        (height.max(0.0) * 0.34).min(28.0)
    } else {
        0.0
    }
}

/// Corner radius helper for standalone (non-notch) pill (`closed=20`, `open=min(28, h*0.34)`).
pub fn island_corner_radius(height: f64, closed_h: f64, closed_r: f64) -> f64 {
    if height <= closed_h {
        return closed_r;
    }
    let open_r = surface_radius(height);
    let t = ((height - closed_h) / 40.0).clamp(0.0, 1.0);
    closed_r + (open_r.max(closed_r) - closed_r) * t
}

/// Opacity during hand-off to the native notch (`handOffFade` in `motion-profile.ts`).
pub fn hand_off_fade(width: f64, height: f64, pill_w: f64, pill_h: f64) -> f64 {
    let by_h = (height - pill_h) / HAND_OFF_HEIGHT;
    let by_w = (width - pill_w) / HAND_OFF_WIDTH;
    by_h.max(by_w).clamp(0.0, 1.0)
}

pub fn notch_morph_span(pill_height: f64, open_height: f64) -> f64 {
    (open_height - pill_height).clamp(1.0, NOTCH_MORPH_SPAN)
}

pub fn notch_progress(height: f64, pill_height: f64, span: f64) -> f64 {
    (1.0 - (height - pill_height) / span.max(1.0)).clamp(0.0, 1.0)
}

/// SVG path for the morphing crown/concave-shoulders/rounded-bottom silhouette (`notchMorphPath`).
pub fn notch_morph_path(
    width: f64,
    height: f64,
    radius: f64,
    progress: f64,
    border_width: f64,
) -> String {
    let w = width.max(1.0);
    let h = height.max(1.0);
    let p = progress.clamp(0.0, 1.0);
    let i = (border_width / 2.0).max(0.5).min(w / 4.0).min(h / 4.0);
    let r = radius.clamp(0.0, (w / 2.0 - i).min(h / 2.0 - i).max(0.0));
    let s = (h / 4.0).min(6.0);
    let nr = (h / 2.0 - 1.0).clamp(0.0, 10.0);
    let mix = |a: f64, b: f64| a + (b - a) * p;
    let k = 0.5522847498;
    let x = mix(i, s);
    let y = mix(i + r, s);
    let b = mix(r, nr);
    let c = mix(k, 2.0 / 3.0);
    let crown = mix(i + r, i);
    format!(
        "M {crown:.4} {i:.4} H {w_crown:.4} C {c1x:.4} {i:.4} {c2x:.4} {c2y:.4} {wx:.4} {y:.4} V {vb:.4} C {wx:.4} {c3y:.4} {c4x:.4} {hi:.4} {wxb:.4} {hi:.4} H {xb:.4} C {c5x:.4} {hi:.4} {x:.4} {c3y:.4} {x:.4} {vb:.4} V {y:.4} C {c6x:.4} {c2y:.4} {c7x:.4} {i:.4} {crown:.4} {i:.4} Z",
        w_crown = w - crown,
        c1x = mix(w - i - r + k * r, w - s),
        c2x = mix(w - i, w - s),
        c2y = mix(i + r - k * r, s / 2.0),
        wx = w - x,
        vb = h - i - b,
        c3y = h - i - b + c * b,
        c4x = w - x - b + c * b,
        hi = h - i,
        wxb = w - x - b,
        xb = x + b,
        c5x = x + b - c * b,
        c6x = mix(i, s),
        c7x = mix(i + r - k * r, s),
    )
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SidePose {
    pub x: f64,
    pub y: f64,
    pub scale: f64,
    pub opacity: f64,
}

pub fn side_pose(side: &str, diameter: f64, gap: f64, progress: f64) -> SidePose {
    let p = progress.clamp(0.0, 1.1);
    let inset = (1.0 - p) * (14.0 + gap + diameter / 2.0);
    SidePose {
        x: match side {
            "left" => inset,
            "right" => -inset,
            _ => 0.0,
        },
        y: if side == "bottom" { -inset } else { 0.0 },
        scale: 0.4 + 0.6 * p,
        opacity: p.min(1.0),
    }
}

/// Temporary liquid neck connecting a side circle to the island edge while emerging (`sideDropPath`).
pub fn side_drop_path(side: &str, diameter: f64, gap: f64, progress: f64) -> String {
    if progress <= 0.001 || progress >= 0.84 {
        return String::new();
    }
    let pose = side_pose(side, diameter, gap, progress);
    let r = (diameter / 2.0) * pose.scale;
    let cx = diameter / 2.0 + pose.x;
    let cy = diameter / 2.0 + pose.y;
    let (dx, dy) = match side {
        "left" => (1.0, 0.0),
        "right" => (-1.0, 0.0),
        _ => (0.0, -1.0),
    };
    let edge = match side {
        "bottom" => cy + gap,
        "left" => diameter + gap - cx,
        _ => cx + gap,
    };
    if edge <= r {
        return String::new();
    }
    let neck = r * (1.0 - progress / 0.84).max(0.0);
    let pt = |along: f64, across: f64| -> String {
        format!(
            "{:.3},{:.3}",
            cx + dx * along - dy * across,
            cy + dy * along + dx * across
        )
    };
    let middle = (r + edge) / 2.0;
    format!(
        "M{} Q{} {} L{} Q{} {} Z",
        pt(r * 0.6, r * 0.5),
        pt(middle, neck),
        pt(edge + 1.0, neck),
        pt(edge + 1.0, -neck),
        pt(middle, -neck),
        pt(r * 0.6, -r * 0.5),
    )
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct GlassFade {
    pub solid_height: f64,
    pub range: f64,
}

pub const GLASS_OPEN: GlassFade = GlassFade {
    solid_height: 0.0,
    range: 1.0,
};

pub const GLASS_SHUT: GlassFade = GlassFade {
    solid_height: f64::INFINITY,
    range: 1.0,
};

pub fn glass_openness(fade: GlassFade, height: f64) -> f64 {
    if !height.is_finite() || !fade.range.is_finite() || fade.range <= 0.0 {
        return 1.0;
    }
    ((height - fade.solid_height) / fade.range).clamp(0.0, 1.0)
}

pub fn glass_fade_plan(start: f64, end: f64, ends_in_glass: bool, current: f64) -> GlassFade {
    if !start.is_finite() || !end.is_finite() {
        return GLASS_OPEN;
    }
    let now = if current.is_finite() {
        current.clamp(0.0, 1.0)
    } else {
        1.0
    };
    let travel = (end - start).abs();
    if ends_in_glass {
        if end <= start || now >= 1.0 {
            return GLASS_OPEN;
        }
        if now == 0.0 {
            let range = GLASS_STRETCH.min(travel);
            return GlassFade {
                solid_height: end - range,
                range: range.max(1.0),
            };
        }
        let range = travel / (1.0 - now);
        return GlassFade {
            solid_height: start - now * range,
            range: range.max(1.0),
        };
    }
    GlassFade {
        solid_height: start.max(end),
        range: 1.0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ui_spring_matches_motion_profile_constants() {
        let p = SpringParams::monolith_ui();
        let expected_omega = 2.0 * PI / 0.28;
        assert!((p.stiffness - expected_omega * expected_omega).abs() < 1e-6);
        assert!((p.damping - 2.0 * 0.88 * expected_omega).abs() < 1e-6);
        assert_eq!(p.progress(0.0), 0.0);
        assert!(p.progress(0.28) > 0.99);
        assert!(p.progress(0.14) > 0.45 && p.progress(0.14) < 0.99);
    }

    #[test]
    fn axis_spring_caps_growth_overshoot_at_12px_and_is_critically_damped_on_shrink() {
        let grow = SpringParams::axis_spring(150.0, 760.0, true, 100.0);
        let z_grow = grow.damping / (2.0 * grow.stiffness.sqrt());
        assert!(z_grow >= 0.85 - 1e-6, "overshoot cap ratio={z_grow}");
        let huge = SpringParams::axis_spring(150.0, 5000.0, true, 100.0);
        let z_huge = huge.damping / (2.0 * huge.stiffness.sqrt());
        assert!(
            z_huge > 0.85,
            "very large travel must lift damping ratio above 0.85"
        );

        let shrink = SpringParams::axis_spring(760.0, 150.0, true, 100.0);
        let z_shrink = shrink.damping / (2.0 * shrink.stiffness.sqrt());
        assert!((z_shrink - 1.0).abs() < 1e-6);

        let arr = arrival_time(150.0, 42.0, 760.0, 700.0, 100.0);
        assert!(arr > 0.15 && arr < 0.8, "arrival={arr}");
        let fast = arrival_time(150.0, 42.0, 760.0, 700.0, 200.0);
        assert!(fast < arr);
    }

    #[test]
    fn spring_1d_converges_and_is_interruptible() {
        let mut s = Spring1D::new(150.0, SpringParams::monolith_ui());
        s.set_target(560.0);
        for _ in 0..7 {
            assert!(s.step(1.0 / 60.0));
        }
        assert!(s.value > 250.0 && s.value < 560.0, "mid value={}", s.value);

        s.set_target(150.0);
        let mut settled = false;
        for _ in 0..120 {
            if !s.step(1.0 / 60.0) {
                settled = true;
                break;
            }
        }
        assert!(settled);
        assert!((s.value - 150.0).abs() < 1e-9);
        assert_eq!(s.velocity, 0.0);
    }

    #[test]
    fn corner_radius_and_notch_handoff_bounds() {
        assert_eq!(island_corner_radius(42.0, 42.0, 20.0), 20.0);
        assert_eq!(island_corner_radius(440.0, 42.0, 20.0), 28.0);
        assert_eq!(hand_off_fade(150.0, 36.0, 150.0, 36.0), 0.0);
        assert_eq!(hand_off_fade(150.0, 50.0, 150.0, 36.0), 1.0);
        // Wide bar at notch height stays opaque until width narrows within 24 px
        assert_eq!(hand_off_fade(300.0, 36.0, 150.0, 36.0), 1.0);
        let path = notch_morph_path(200.0, 60.0, 20.0, 0.5, 1.0);
        assert!(path.starts_with("M ") && path.ends_with(" Z"));
        assert!(!side_drop_path("left", 36.0, 10.0, 0.72).is_empty());
        assert!(side_drop_path("left", 36.0, 10.0, 0.9).is_empty());

        let gf = glass_fade_plan(42.0, 640.0, true, 0.0);
        assert_eq!(glass_openness(gf, 42.0), 0.0);
        assert_eq!(glass_openness(gf, 640.0), 1.0);
        assert!(glass_openness(gf, 616.0) > 0.4 && glass_openness(gf, 616.0) < 0.6);
        assert_eq!(glass_openness(GLASS_SHUT, 640.0), 0.0);
    }
}
