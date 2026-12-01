//! App commands: bounded typed inputs; all filesystem/subprocess work uses blocking workers.
use crate::{contract::apps::*, error::IslandError};

pub fn validate_transfer_id(id: &str) -> Result<(), IslandError> {
    if id.is_empty() || id.len() > 512 {
        return Err(IslandError::invalid("Invalid transfer id"));
    }
    Ok(())
}

pub fn validate_shelf_op(op: &ShelfOp) -> Result<(), IslandError> {
    if let ShelfOp::Open { id } | ShelfOp::Reveal { id } | ShelfOp::Remove { id } = op {
        if id.is_empty() || id.len() > 3 * crate::integrations::shelf::core::MAX_URI_BYTES {
            return Err(IslandError::invalid("Invalid shelf item"));
        }
    }
    Ok(())
}

pub fn validate_calendar_query(q: &CalendarQuery) -> Result<(), IslandError> {
    if !q.start_s.is_finite()
        || !q.end_s.is_finite()
        || q.start_s.fract() != 0.
        || q.end_s.fract() != 0.
        || q.start_s.abs() > 253_402_300_800.
        || q.end_s.abs() > 253_402_300_800.
        || q.local_offset_s.unsigned_abs() > 86400
    {
        return Err(IslandError::invalid("Invalid calendar window"));
    }
    Ok(())
}

pub fn validate_calendar_url(url: Option<&str>) -> Result<(), IslandError> {
    if url.is_some_and(|u| u.len() > crate::integrations::calendar::URL_CAP) {
        return Err(IslandError::invalid("Calendar URL too long"));
    }
    Ok(())
}
