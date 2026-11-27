use crate::core::{
    contract::island::{GeometryAck, GeometryReport, IslandMode, RoundedRect},
    error::IslandError,
    window::shape::{
        band_rows, logical_rects, normalize_rows, region_rows, subtract_rect, ShapeRow,
    },
};
use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FocusPlan {
    Keep,
    Activate,
    Release,
}

impl FocusPlan {
    pub fn plan(mode: IslandMode, explicit: bool) -> Self {
        if mode != IslandMode::Large {
            Self::Release
        } else if explicit {
            Self::Activate
        } else {
            Self::Keep
        }
    }
}

pub trait RegionBackend: Send {
    fn apply(
        &mut self,
        input_logical: &[[i32; 4]],
        blur_logical: &[[i32; 4]],
    ) -> Result<(), IslandError>;
}

/// Live Qt window backend: marshals `apply_mask_and_blur` onto the Qt GUI thread.
pub struct QtRegionBackend {
    last_x: Option<i32>,
    last_y: Option<i32>,
    last_w: Option<i32>,
    last_h: Option<i32>,
}

impl QtRegionBackend {
    pub fn new() -> Self {
        Self {
            last_x: None,
            last_y: None,
            last_w: None,
            last_h: None,
        }
    }

    pub fn set_window_bounds(&mut self, x: i32, y: i32, w: i32, h: i32) {
        self.last_x = Some(x);
        self.last_y = Some(y);
        self.last_w = Some(w);
        self.last_h = Some(h);
    }

    pub fn bounds_json(&self) -> serde_json::Value {
        match (self.last_x, self.last_y, self.last_w, self.last_h) {
            (Some(x), Some(y), Some(w), Some(h)) => {
                serde_json::json!({"x": x, "y": y, "width": w, "height": h})
            }
            _ => serde_json::Value::Null,
        }
    }
}

impl Default for QtRegionBackend {
    fn default() -> Self {
        Self::new()
    }
}

impl RegionBackend for QtRegionBackend {
    fn apply(
        &mut self,
        input_logical: &[[i32; 4]],
        blur_logical: &[[i32; 4]],
    ) -> Result<(), IslandError> {
        crate::bridge::apply_region_via_qt(input_logical, blur_logical)
    }
}

fn rev_before(a: u32, b: u32) -> bool {
    (a.wrapping_sub(b) as i32) < 0
}

fn ack_rows(rows: &[ShapeRow]) -> u16 {
    u16::try_from(rows.len()).unwrap_or(u16::MAX)
}

fn to_logical_flat_rects(rows: &[ShapeRow], scale: f64) -> Vec<[i32; 4]> {
    let s = scale.round().max(1.0) as i32;
    logical_rects(&band_rows(rows), s)
        .into_iter()
        .map(|(x, y, w, h)| [x, y, w, h])
        .collect()
}

pub struct QtRegionController<B: RegionBackend> {
    backend: B,
    native_pill: bool,
    newest_rev: Option<u32>,
    settled: Option<(u32, IslandMode)>,
    applied_input: Option<Vec<ShapeRow>>,
    applied_blur: Option<Vec<ShapeRow>>,
    pill_exclusion: Option<RoundedRect>,
}

fn inset_blur_rect(r: RoundedRect, inset: f64) -> RoundedRect {
    if r.width <= inset * 2.0 + 2.0 || r.height <= inset * 2.0 + 2.0 {
        return r;
    }
    RoundedRect {
        x: r.x + inset,
        y: r.y + inset,
        width: r.width - inset * 2.0,
        height: r.height - inset * 2.0,
        radius: (r.radius - inset).max(0.0),
    }
}

impl<B: RegionBackend> QtRegionController<B> {
    pub fn new(backend: B, native_pill: bool, pill_exclusion: Option<RoundedRect>) -> Self {
        Self {
            backend,
            native_pill,
            newest_rev: None,
            settled: None,
            applied_input: None,
            applied_blur: None,
            pill_exclusion,
        }
    }

    pub fn install(&mut self) -> Result<(), IslandError> {
        self.backend.apply(&[], &[])?;
        self.applied_input = Some(Vec::new());
        self.applied_blur = Some(Vec::new());
        Ok(())
    }

    pub fn relocated(&mut self, pill: Option<RoundedRect>) -> Result<(), IslandError> {
        self.pill_exclusion = pill;
        self.applied_input = None;
        self.applied_blur = None;
        self.settled = None;
        self.install()
    }

    pub fn backend(&self) -> &B {
        &self.backend
    }

    pub fn backend_mut(&mut self) -> &mut B {
        &mut self.backend
    }

    pub fn applied_row_count(&self) -> u16 {
        self.applied_input.as_deref().map(ack_rows).unwrap_or(0)
    }

    pub fn applied_input_bands(&self) -> Vec<ShapeRow> {
        self.applied_input
            .as_deref()
            .map(band_rows)
            .unwrap_or_default()
    }

    pub fn applied_blur_bands(&self) -> Vec<ShapeRow> {
        self.applied_blur
            .as_deref()
            .map(band_rows)
            .unwrap_or_default()
    }

    pub fn report(&mut self, report: &GeometryReport) -> Result<GeometryAck, IslandError> {
        let current_rows = self.applied_row_count();
        if let Some(newest) = self.newest_rev {
            if rev_before(report.state_rev, newest) {
                return Ok(GeometryAck {
                    applied: false,
                    rows: current_rows,
                });
            }
        }
        if self
            .settled
            .is_some_and(|(rev, mode)| rev == report.state_rev && mode != report.mode)
            && !report.settled
        {
            return Ok(GeometryAck {
                applied: false,
                rows: current_rows,
            });
        }

        let blur_inset = 1.0 / report.scale.max(1.0);
        let blur_rects: Vec<RoundedRect> = report
            .rects
            .iter()
            .copied()
            .map(|r| inset_blur_rect(r, blur_inset))
            .collect();
        let measured = region_rows(&report.rects, report.mode, report.scale, false)?;
        let measured_blur = region_rows(&blur_rects, report.mode, report.scale, false)?;
        let collapsed_input = if self.native_pill && report.mode == IslandMode::Still {
            Some(region_rows(
                report.rects.get(1..).unwrap_or_default(),
                report.mode,
                report.scale,
                false,
            )?)
        } else {
            None
        };
        let collapsed_blur = if self.native_pill && report.mode == IslandMode::Still {
            Some(region_rows(
                blur_rects.get(1..).unwrap_or_default(),
                report.mode,
                report.scale,
                false,
            )?)
        } else {
            None
        };

        let blur = if report.settled {
            collapsed_blur.unwrap_or(measured_blur)
        } else {
            measured_blur
        };

        let input = if let Some(cards) = collapsed_input {
            if let Some(pill) = self.pill_exclusion {
                subtract_rect(&cards, pill, report.scale)?
            } else {
                cards
            }
        } else if let Some(pill) = self.pill_exclusion {
            subtract_rect(&measured, pill, report.scale)?
        } else {
            measured
        };

        let input_norm = normalize_rows(&input);
        let blur_norm = normalize_rows(&blur);
        let input_changed = self.applied_input.as_deref() != Some(input_norm.as_slice());
        let blur_changed = self.applied_blur.as_deref() != Some(blur_norm.as_slice());

        if input_changed || blur_changed {
            let input_rects = to_logical_flat_rects(&input_norm, report.scale);
            let blur_rects = to_logical_flat_rects(&blur_norm, report.scale);
            self.backend.apply(&input_rects, &blur_rects)?;
            self.applied_input = Some(input_norm);
            self.applied_blur = Some(blur_norm);
        }

        self.newest_rev = Some(report.state_rev);
        if report.settled {
            self.settled = Some((report.state_rev, report.mode));
        }

        Ok(GeometryAck {
            applied: input_changed || blur_changed,
            rows: ack_rows(self.applied_input.as_deref().unwrap_or(&[])),
        })
    }
}

/// Union helper for `sideRects` + `island` rounded rect scanlines, matching `geometry.ts`.
pub fn flatten_rect_list(rects: &[[i32; 4]]) -> Vec<i32> {
    let mut out = Vec::with_capacity(rects.len() * 4);
    for r in rects {
        out.extend_from_slice(r);
    }
    out
}

/// Canonical band check helper for tests.
pub fn band_coverage_set(rects: &[[i32; 4]]) -> BTreeMap<i32, Vec<(i32, i32)>> {
    let mut map: BTreeMap<i32, Vec<(i32, i32)>> = BTreeMap::new();
    for &[x, y, w, h] in rects {
        for row in y..y + h {
            map.entry(row).or_default().push((x, x + w));
        }
    }
    map
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};

    type AppliedHistory = Arc<Mutex<Vec<(Vec<[i32; 4]>, Vec<[i32; 4]>)>>>;
    #[derive(Default, Clone)]
    struct FakeBackend(AppliedHistory);
    impl RegionBackend for FakeBackend {
        fn apply(
            &mut self,
            input_logical: &[[i32; 4]],
            blur_logical: &[[i32; 4]],
        ) -> Result<(), IslandError> {
            self.0
                .lock()
                .unwrap()
                .push((input_logical.to_vec(), blur_logical.to_vec()));
            Ok(())
        }
    }

    fn rect(x: f64, y: f64, w: f64, h: f64, r: f64) -> RoundedRect {
        RoundedRect {
            x,
            y,
            width: w,
            height: h,
            radius: r,
        }
    }

    #[test]
    fn native_still_drops_input_and_blur_while_large_unions_island_and_side_buttons() {
        let backend = FakeBackend::default();
        let pill = rect(565.0, 8.0, 150.0, 36.0, 18.0);
        let mut ctl = QtRegionController::new(backend.clone(), true, Some(pill));
        ctl.install().unwrap();

        // Unsettled still (during BLUR_RELEASE_MS hold): input empty, blur follows closing box
        let ack = ctl
            .report(&GeometryReport {
                state_rev: 1,
                mode: IslandMode::Still,
                rects: vec![rect(540.0, 8.0, 200.0, 60.0, 20.0)],
                scale: 1.0,
                settled: false,
            })
            .unwrap();
        assert!(ack.applied);
        assert!(ctl.applied_input_bands().is_empty());
        assert!(!ctl.applied_blur_bands().is_empty());

        // Settled still: both input and blur become empty
        let ack = ctl
            .report(&GeometryReport {
                state_rev: 1,
                mode: IslandMode::Still,
                rects: vec![pill],
                scale: 1.0,
                settled: true,
            })
            .unwrap();
        assert!(ack.applied);
        assert!(ctl.applied_input_bands().is_empty());
        assert!(ctl.applied_blur_bands().is_empty());

        // Large open with island + left side button: both appear in input & blur
        let island = rect(360.0, 8.0, 560.0, 440.0, 28.0);
        let side = rect(314.0, 8.0, 36.0, 36.0, 18.0);
        let ack = ctl
            .report(&GeometryReport {
                state_rev: 2,
                mode: IslandMode::Large,
                rects: vec![island, side],
                scale: 1.0,
                settled: true,
            })
            .unwrap();
        assert!(ack.applied);
        let blur = ctl.applied_blur_bands();
        // Side button center (332, 26) must be covered
        assert!(blur.iter().any(|r| 332 >= r.x as i32
            && 332 < r.x as i32 + r.width as i32
            && 26 >= r.y as i32
            && 26 < r.y as i32 + r.height as i32));
        // Input excludes the native pill rect at (640, 20)
        let input = ctl.applied_input_bands();
        assert!(!input.iter().any(|r| 640 >= r.x as i32
            && 640 < r.x as i32 + r.width as i32
            && 20 >= r.y as i32
            && 20 < r.y as i32 + r.height as i32));
    }

    #[test]
    fn focus_plan_only_activates_on_explicit_large_open() {
        assert_eq!(
            FocusPlan::plan(IslandMode::Large, true),
            FocusPlan::Activate
        );
        assert_eq!(FocusPlan::plan(IslandMode::Large, false), FocusPlan::Keep);
        assert_eq!(FocusPlan::plan(IslandMode::Hover, true), FocusPlan::Release);
        assert_eq!(
            FocusPlan::plan(IslandMode::Still, false),
            FocusPlan::Release
        );
    }
}
