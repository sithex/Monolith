//! Which command palette items were run, newest first, so an empty search can offer them.
//! Holds ids of fixed items (pages, settings, actions, commands) and counts; never typed text or content.
use super::private_file;
use crate::{contract::apps::PaletteUse, error::IslandError};
use std::{
    path::{Path, PathBuf},
    sync::Mutex,
};

const FILE_CAP: usize = 16 * 1024;
const MAX_ITEMS: usize = 64;
const MAX_ID_LEN: usize = 64;
const MAX_COUNT: u32 = 1000;
const GROUPS: [&str; 4] = ["open", "setting", "command", "timer"];

pub struct PaletteUsage {
    file: PathBuf,
    items: Mutex<Vec<PaletteUse>>,
}

/// `<action>` or `<group>:<name>`. Clips, notes, events and processes have ids of their own and are refused.
fn valid_id(id: &str) -> bool {
    let name = match id.split_once(':') {
        Some((group, name)) if GROUPS.contains(&group) => name,
        Some(_) => return false,
        None => id,
    };
    id.len() <= MAX_ID_LEN && !name.is_empty() && name.bytes().all(|b| b.is_ascii_alphanumeric())
}

fn load(file: &Path) -> Vec<PaletteUse> {
    let saved = match private_file::read(file, FILE_CAP) {
        Ok(bytes) => bytes.unwrap_or_default(),
        Err(error) => {
            tracing::warn!(%error, "Palette usage not read");
            return Vec::new();
        }
    };
    let mut items: Vec<PaletteUse> = Vec::new();
    for item in serde_json::from_slice::<Vec<PaletteUse>>(&saved).unwrap_or_default() {
        if items.len() < MAX_ITEMS && valid_id(&item.id) && !items.iter().any(|i| i.id == item.id) {
            items.push(PaletteUse {
                count: item.count.clamp(1, MAX_COUNT),
                ..item
            });
        }
    }
    items
}

impl PaletteUsage {
    pub fn new(data: &Path) -> Self {
        let file = data.join("palette-usage.json");
        Self {
            items: Mutex::new(load(&file)),
            file,
        }
    }

    fn lock(&self) -> Result<std::sync::MutexGuard<'_, Vec<PaletteUse>>, IslandError> {
        self.items
            .lock()
            .map_err(|_| IslandError::internal("Palette usage poisoned"))
    }

    pub fn current(&self) -> Result<Vec<PaletteUse>, IslandError> {
        Ok(self.lock()?.clone())
    }

    pub fn record(&self, id: &str) -> Result<Vec<PaletteUse>, IslandError> {
        if !valid_id(id) {
            return Err(IslandError::invalid("Invalid palette item"));
        }
        let mut items = self.lock()?;
        let count = items
            .iter()
            .position(|i| i.id == id)
            .map_or(0, |at| items.remove(at).count);
        items.insert(
            0,
            PaletteUse {
                id: id.into(),
                count: (count + 1).min(MAX_COUNT),
            },
        );
        items.truncate(MAX_ITEMS);
        let bytes = serde_json::to_vec(&*items)
            .map_err(|_| IslandError::internal("Palette usage cannot be encoded"))?;
        private_file::write(&self.file, &bytes, FILE_CAP)?;
        Ok(items.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pairs(items: &[PaletteUse]) -> Vec<(&str, u32)> {
        items.iter().map(|i| (i.id.as_str(), i.count)).collect()
    }

    #[test]
    fn counts_newest_first_and_survives_a_restart() {
        let dir = crate::services::scratch("palette-usage");
        let usage = PaletteUsage::new(&dir);
        assert!(usage.current().unwrap().is_empty());
        for id in ["open:music", "playPause", "open:music"] {
            usage.record(id).unwrap();
        }
        let again = PaletteUsage::new(&dir).current().unwrap();
        assert_eq!(pairs(&again), [("open:music", 2), ("playPause", 1)]);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn stays_bounded_and_refuses_content() {
        let dir = crate::services::scratch("palette-usage-bounds");
        let usage = PaletteUsage::new(&dir);
        for n in 0..MAX_ITEMS + 5 {
            usage.record(&format!("setting:row{n}")).unwrap();
        }
        assert_eq!(usage.current().unwrap().len(), MAX_ITEMS);
        let long = format!("open:{}", "a".repeat(MAX_ID_LEN));
        for id in [
            "",
            "open:",
            "clip:ab12",
            "note:n1",
            "event:local:a:1",
            "buy coffee",
            "open:a b",
            &long,
        ] {
            assert!(usage.record(id).is_err(), "{id}");
        }
        assert_eq!(usage.current().unwrap().len(), MAX_ITEMS);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_damaged_file_starts_empty_and_a_foreign_one_is_filtered() {
        let dir = crate::services::scratch("palette-usage-damaged");
        let file = dir.join("palette-usage.json");
        private_file::write(&file, b"{broken", FILE_CAP).unwrap();
        assert!(PaletteUsage::new(&dir).current().unwrap().is_empty());
        private_file::write(
            &file,
            br#"[{"id":"open:timer","count":4000000000},{"id":"clip:x","count":2},{"id":"open:timer","count":1}]"#,
            FILE_CAP,
        )
        .unwrap();
        let usage = PaletteUsage::new(&dir);
        assert_eq!(
            pairs(&usage.current().unwrap()),
            [("open:timer", MAX_COUNT)]
        );
        assert_eq!(
            pairs(&usage.record("open:timer").unwrap()),
            [("open:timer", MAX_COUNT)]
        );
        std::fs::remove_dir_all(dir).unwrap();
    }
}
