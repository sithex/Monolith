//! Where the island window goes when a Plasma panel holds the notch.

/// Island-page-only overlap placement. Earlier pages continue to use `below_panel` unchanged.
pub fn over_panel(
    anchor: &crate::integrations::plasma::anchor::Anchor,
    width: u32,
    height: u32,
) -> Result<crate::integrations::plasma::anchor::Placement, crate::error::IslandError> {
    use crate::error::IslandError;
    let screen = anchor.screen.validate()?;
    let pill = anchor.pill.validate()?;
    if width == 0 || height == 0 || !anchor.top.is_finite() || !anchor.center.is_finite() {
        return Err(IslandError::invalid("Invalid overlap placement"));
    }
    let left = screen.x.ceil();
    let right = (screen.x + screen.width).floor();
    let top = anchor.top.floor().max(screen.y.ceil());
    let available = (screen.y + screen.height).floor() - top;
    if available < 1.0 || right - left < 1.0 {
        return Err(IslandError::invalid("No overlap viewport available"));
    }
    let width = width.min((right - left) as u32);
    let height = height.min(available as u32);
    let x = (anchor.center - f64::from(width) / 2.0)
        .round()
        .clamp(left, right - f64::from(width));
    if pill.x < x
        || pill.y < top
        || pill.x + pill.width > x + f64::from(width)
        || pill.y + pill.height > top + f64::from(height)
    {
        return Err(IslandError::invalid(
            "Native pill does not fit overlap viewport",
        ));
    }
    Ok(crate::integrations::plasma::anchor::Placement {
        x: x as i32,
        y: top as i32,
        width,
        height,
    })
}
