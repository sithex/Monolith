//! Shared command helpers and validation. Blocking work runs on `spawn_blocking`;
//! every command returns `Result<_, IslandError>`.

pub mod apps;
pub mod fonts;
pub mod island;
pub mod settings;
pub mod terminal;
pub mod workspace;

pub mod shared;

use crate::error::IslandError;

/// Run blocking work off the async runtime and flatten the join error.
pub async fn blocking<T, F>(work: F) -> Result<T, IslandError>
where
    T: Send + 'static,
    F: FnOnce() -> Result<T, IslandError> + Send + 'static,
{
    crate::runtime::spawn_blocking(work)
        .await
        .map_err(|e| IslandError::internal(format!("worker failed: {e}")))?
}
