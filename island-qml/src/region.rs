/// Computes exact horizontal scanline rectangles `[x, y, width, height]` covering a rounded
/// rectangle `(x, y, w, h)` with corner radius `r`, using pixel-center containment.
///
/// The resulting rectangles are non-overlapping, sorted top-to-bottom, and merge contiguous
/// equal-width rows (notably the full-width middle body between top and bottom corner caps).
pub fn rounded_rect_scanlines(x: i32, y: i32, w: i32, h: i32, r: i32) -> Vec<[i32; 4]> {
    if w <= 0 || h <= 0 {
        return Vec::new();
    }
    let r = r.max(0).min(w / 2).min(h / 2);
    if r == 0 {
        return vec![[x, y, w, h]];
    }

    let mut rects: Vec<[i32; 4]> = Vec::with_capacity((2 * r + 1) as usize);
    let r_f = r as f64;
    let r_sq = r_f * r_f;

    let row_inset = |dy_from_edge: i32| -> i32 {
        let dy = r_f - (dy_from_edge as f64 + 0.5);
        if dy <= 0.0 {
            return 0;
        }
        let max_dx_sq = (r_sq - dy * dy).max(0.0);
        let max_dx = max_dx_sq.sqrt();
        // Pixel px is inside iff (r - (px + 0.5)) <= max_dx  =>  px >= r - 0.5 - max_dx
        let raw = r_f - 0.5 - max_dx;
        if raw <= 0.0 {
            0
        } else {
            raw.ceil() as i32
        }
    };

    for row in 0..h {
        let inset = if row < r {
            row_inset(row)
        } else if row >= h - r {
            row_inset(h - 1 - row)
        } else {
            0
        };
        let rx = x + inset;
        let rw = w - 2 * inset;
        if rw <= 0 {
            continue;
        }
        if let Some(last) = rects.last_mut() {
            if last[0] == rx && last[2] == rw && last[1] + last[3] == y + row {
                last[3] += 1;
                continue;
            }
        }
        rects.push([rx, y + row, rw, 1]);
    }

    rects
}

/// Flattens `[x, y, w, h]` scanline rectangles into a contiguous `i32` slice for C++ `QRegion`.
pub fn flatten_rects(rects: &[[i32; 4]]) -> Vec<i32> {
    let mut flat = Vec::with_capacity(rects.len() * 4);
    for r in rects {
        flat.extend_from_slice(r);
    }
    flat
}

/// Pixel-center containment check for a rounded rectangle `(x, y, w, h, r)`.
pub fn point_in_rounded_rect(px: i32, py: i32, x: i32, y: i32, w: i32, h: i32, r: i32) -> bool {
    if w <= 0 || h <= 0 {
        return false;
    }
    if px < x || px >= x + w || py < y || py >= y + h {
        return false;
    }
    let r = r.max(0).min(w / 2).min(h / 2);
    if r == 0 {
        return true;
    }
    let lx = px - x;
    let ly = py - y;
    let cx = if lx < r {
        Some(r as f64)
    } else if lx >= w - r {
        Some((w - r) as f64)
    } else {
        None
    };
    let cy = if ly < r {
        Some(r as f64)
    } else if ly >= h - r {
        Some((h - r) as f64)
    } else {
        None
    };
    match (cx, cy) {
        (Some(cx), Some(cy)) => {
            let dx = (lx as f64 + 0.5) - cx;
            let dy = (ly as f64 + 0.5) - cy;
            dx * dx + dy * dy <= (r as f64) * (r as f64)
        }
        _ => true,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scanlines_contain(rects: &[[i32; 4]], px: i32, py: i32) -> bool {
        rects
            .iter()
            .any(|[rx, ry, rw, rh]| px >= *rx && px < rx + rw && py >= *ry && py < ry + rh)
    }

    #[test]
    fn closed_pill_corners_excluded_and_center_included() {
        let (x, y, w, h, r) = (225, 8, 150, 42, 20);
        let rects = rounded_rect_scanlines(x, y, w, h, r);
        assert!(!rects.is_empty());
        // All four outer bounding corners must be outside the rounded pill
        assert!(!scanlines_contain(&rects, x, y));
        assert!(!scanlines_contain(&rects, x + w - 1, y));
        assert!(!scanlines_contain(&rects, x, y + h - 1));
        assert!(!scanlines_contain(&rects, x + w - 1, y + h - 1));
        // Center and mid-edges must be inside
        assert!(scanlines_contain(&rects, x + w / 2, y + h / 2));
        assert!(scanlines_contain(&rects, x, y + h / 2));
        assert!(scanlines_contain(&rects, x + w - 1, y + h / 2));
    }

    #[test]
    fn scanlines_match_exact_pixel_circle_test() {
        for (w, h, r) in [(150, 42, 20), (560, 440, 28), (100, 80, 0)] {
            let (x, y) = (20, 8);
            let rects = rounded_rect_scanlines(x, y, w, h, r);
            for py in y - 1..=y + h {
                for px in x - 1..=x + w {
                    assert_eq!(
                        scanlines_contain(&rects, px, py),
                        point_in_rounded_rect(px, py, x, y, w, h, r),
                        "mismatch at ({px},{py}) for {w}x{h} r={r}"
                    );
                }
            }
        }
    }

    #[test]
    fn empty_rect_produces_empty_region() {
        assert!(rounded_rect_scanlines(0, 0, 0, 10, 5).is_empty());
        assert!(rounded_rect_scanlines(0, 0, 10, -1, 5).is_empty());
    }
}
