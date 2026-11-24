use std::f64::consts::PI;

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
    /// matching `uiSpring(0.28, 0.12)` and `axisSpring` in `island-tauri/ui/island/motion-profile.ts`.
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

    /// Analytical step response in [0, ~1.0+overshoot] at `seconds >= 0.0`,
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

    /// Advances the spring by `dt_secs` using 1 ms sub-steps for frame-rate independence.
    /// Returns `true` if still animating, `false` if settled onto target.
    pub fn step(&mut self, dt_secs: f64) -> bool {
        if self.is_settled() {
            self.value = self.target;
            self.velocity = 0.0;
            return false;
        }
        let mut remaining = dt_secs.clamp(0.0, 0.05);
        const MAX_SUB_DT: f64 = 0.001;
        while remaining > 0.0 {
            let sub = remaining.min(MAX_SUB_DT);
            let accel = (self.params.stiffness * (self.target - self.value)
                - self.params.damping * self.velocity)
                / self.params.mass;
            self.velocity += accel * sub;
            self.value += self.velocity * sub;
            remaining -= sub;
        }
        if self.is_settled() {
            self.value = self.target;
            self.velocity = 0.0;
            false
        } else {
            true
        }
    }
}

/// Corner radius helper matching Monolith (`closed=20`, `open=min(28, h*0.34)`),
/// interpolating smoothly from pill radius 20 at `closed_h=42` to `min(28, h*0.34)` when open.
pub fn island_corner_radius(height: f64, closed_h: f64, closed_r: f64) -> f64 {
    if height <= closed_h {
        return closed_r;
    }
    let open_r = (height * 0.34).min(28.0);
    let t = ((height - closed_h) / 40.0).clamp(0.0, 1.0);
    closed_r + (open_r.max(closed_r) - closed_r) * t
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
        // Underdamped spring with bounce=0.12 (zeta=0.88) reaches ~0.99 around 0.23-0.28s
        assert!(p.progress(0.28) > 0.99);
        assert!(p.progress(0.14) > 0.45 && p.progress(0.14) < 0.99);
    }

    #[test]
    fn spring_1d_converges_and_is_interruptible() {
        let mut s = Spring1D::new(150.0, SpringParams::monolith_ui());
        s.set_target(560.0);
        // Simulate 120 ms (mid-morph)
        for _ in 0..7 {
            assert!(s.step(1.0 / 60.0));
        }
        assert!(s.value > 250.0 && s.value < 560.0, "mid value={}", s.value);

        // Interrupt mid-flight back to closed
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
    fn corner_radius_bounds() {
        assert_eq!(island_corner_radius(42.0, 42.0, 20.0), 20.0);
        assert_eq!(island_corner_radius(440.0, 42.0, 20.0), 28.0);
    }
}
