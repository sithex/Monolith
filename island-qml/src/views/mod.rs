//! Lane-B (P6) view backends: pure logic shared with QML views.
pub mod album;
#[cfg(test)]
mod arg_shapes;

// P7 contract-coverage & structural invariant unit tests for Views B.
// Pure-Rust module (no CXX-Qt bridge, avoiding QTBUG-93443 multi-dir panic).

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use std::collections::BTreeSet;
    use std::path::PathBuf;

    use crate::core::contract::settings::SETTINGS_KEYS;

    fn qml_root() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("qml")
    }

    #[test]
    fn settings_ipc_listens_only_for_replies() {
        // Every picker owns an IPC instance. Subscribing here made every instance
        // parse every terminal chunk and album cover, even with no listeners.
        let ipc =
            std::fs::read_to_string(qml_root().join("views/settings/SettingsIpc.qml")).unwrap();
        assert!(ipc.contains("function onResult("));
        assert!(!ipc.contains("function onEvent("));
    }

    /// Extract every quoted identifier inside `keys: [ ... ]` in SettingsModel.qml.
    fn extract_model_keys(source: &str) -> BTreeSet<String> {
        let mut keys = BTreeSet::new();
        let mut rest = source;
        while let Some(pos) = rest.find("keys:") {
            let after_colon = &rest[pos + 5..];
            let Some(open) = after_colon.find('[') else {
                break;
            };
            let after_open = &after_colon[open + 1..];
            let Some(close) = after_open.find(']') else {
                break;
            };
            let inside = &after_open[..close];
            let mut inner = inside;
            while let Some(q1) = inner.find('"') {
                let after_q1 = &inner[q1 + 1..];
                let Some(q2) = after_q1.find('"') else {
                    break;
                };
                let key = &after_q1[..q2];
                if !key.is_empty() {
                    keys.insert(key.to_owned());
                }
                inner = &after_q1[q2 + 1..];
            }
            rest = &after_open[close + 1..];
        }
        keys
    }

    /// Extract every `{ id: "...", ... }` row id inside `cards: [ ... ]` in SettingsModel.qml.
    fn extract_model_row_ids(source: &str) -> BTreeSet<String> {
        let mut ids = BTreeSet::new();
        let cards_start = source
            .find("readonly property var cards:")
            .expect("cards array");
        let groups_start = source[cards_start..]
            .find("readonly property var groups:")
            .map(|o| cards_start + o)
            .expect("groups array");
        let block = &source[cards_start..groups_start];
        for line in block.lines() {
            let trimmed = line.trim();
            if trimmed.starts_with("{ id:") && trimmed.contains("keys:") {
                if let Some(q1) = trimmed.find('"') {
                    if let Some(q2) = trimmed[q1 + 1..].find('"') {
                        ids.insert(trimmed[q1 + 1..q1 + 1 + q2].to_owned());
                    }
                }
            }
        }
        ids
    }

    #[test]
    fn settings_model_maps_all_contract_keys_without_unknowns() {
        assert_eq!(
            SETTINGS_KEYS.len(),
            86,
            "expected contract SETTINGS_KEYS to have 86 keys"
        );
        let model_src =
            std::fs::read_to_string(qml_root().join("views/settings/SettingsModel.qml"))
                .expect("read SettingsModel.qml");
        let mapped = extract_model_keys(&model_src);

        // Deliberately hidden in the QML build (Wayland layer-shell only): the key still loads and
        // saves, but has no row.
        const QML_HIDDEN_KEYS: [&str; 1] = ["displayBackend"];
        assert!(
            !mapped.contains(QML_HIDDEN_KEYS[0]),
            "displayBackend row must stay hidden in the QML build"
        );
        let contract: BTreeSet<String> = SETTINGS_KEYS
            .iter()
            .filter(|k| !QML_HIDDEN_KEYS.contains(k))
            .map(|s| (*s).to_owned())
            .collect();
        let missing: Vec<&String> = contract.difference(&mapped).collect();
        let extra: Vec<&String> = mapped.difference(&contract).collect();

        assert!(
            missing.is_empty(),
            "SettingsModel.qml is missing SETTINGS_KEYS: {missing:?}"
        );
        assert!(
            extra.is_empty(),
            "SettingsModel.qml has unknown keys not in SETTINGS_KEYS: {extra:?}"
        );
    }

    #[test]
    fn settings_views_implement_all_model_rows() {
        let model_src =
            std::fs::read_to_string(qml_root().join("views/settings/SettingsModel.qml"))
                .expect("read SettingsModel.qml");
        let view_src = std::fs::read_to_string(qml_root().join("views/SettingsView.qml"))
            .expect("read SettingsView.qml");
        let rail_src =
            std::fs::read_to_string(qml_root().join("views/settings/SettingsSectionRail.qml"))
                .expect("read SettingsSectionRail.qml");
        let row_src =
            std::fs::read_to_string(qml_root().join("views/settings/SettingsRowItem.qml"))
                .expect("read SettingsRowItem.qml");
        let notch_src =
            std::fs::read_to_string(qml_root().join("views/settings/SettingsNotchControls.qml"))
                .expect("read SettingsNotchControls.qml");
        let layout_src = std::fs::read_to_string(qml_root().join("views/LayoutEditor.qml"))
            .expect("read LayoutEditor.qml");

        let row_ids = extract_model_row_ids(&model_src);
        assert!(row_ids.len() >= 70, "expected >= 70 distinct settings rows");

        let ranges_end = model_src.find("readonly property var cards:").unwrap();
        let model_ranges = &model_src[..ranges_end];
        let combined =
            format!("{view_src}\n{rail_src}\n{row_src}\n{notch_src}\n{layout_src}\n{model_ranges}");
        for id in &row_ids {
            // Backup rows and LayoutEditor cards implement their dedicated sections directly.
            if id == "exportSettings" || id == "importSettings" {
                continue;
            }
            let found = combined.contains(id.as_str())
                || (id == "sideButtons" && layout_src.contains("Side buttons"))
                || (id == "islandSize" && layout_src.contains("\"Size\""))
                || (id == "everyMonitor" && notch_src.contains("showNotchOnEveryMonitor"))
                || (id == "waitingPulse" && notch_src.contains("notchWaitingPulse"))
                || (id == "hoverPeek" && notch_src.contains("notchHoverPeek"))
                || (id == "copyProgress" && notch_src.contains("notchCopyProgress"))
                || (id == "notchColor" && notch_src.contains("panelClockColor"))
                || (id == "notchBorder" && notch_src.contains("notchBorderEnabled"))
                || (id == "companion" && notch_src.contains("companionEnabled"));
            assert!(found, "Settings UI does not handle row id `{id}`");
        }
    }

    #[test]
    fn scheme_catalog_contains_all_29_schemes_with_valid_metadata() {
        let json = crate::schemes::schemes_catalog_json();
        let items: Vec<serde_json::Value> =
            serde_json::from_str(&json).expect("valid schemes JSON");
        assert_eq!(items.len(), 29, "expected 29 scheme catalog entries");

        let mut ids = BTreeSet::new();
        let mut light_count = 0usize;
        let mut community_count = 0usize;
        for item in &items {
            let id = item["id"].as_str().expect("id string");
            let label = item["label"].as_str().expect("label string");
            let group = item["group"].as_str().expect("group string");
            let dots = item["dots"].as_array().expect("dots array");
            assert!(!id.is_empty() && !label.is_empty());
            assert!(
                group == "monolith" || group == "community",
                "unexpected group {group}"
            );
            assert_eq!(dots.len(), 3, "scheme {id} must define 3 dots");
            if item["light"].as_bool() == Some(true) {
                light_count += 1;
            }
            if group == "community" {
                community_count += 1;
            }
            assert!(ids.insert(id.to_owned()), "duplicate scheme id {id}");
        }
        assert!(ids.contains("green"));
        assert!(ids.contains("catppuccin-latte"));
        assert!(ids.contains("custom"));
        assert!(ids.contains("album"));
        assert!(light_count >= 4, "expected light community skins");
        assert!(community_count >= 15, "expected community schemes");
    }

    #[test]
    fn companion_picker_includes_every_character() {
        let picker_src =
            std::fs::read_to_string(qml_root().join("views/settings/SettingsCompanionPicker.qml"))
                .expect("read SettingsCompanionPicker.qml");
        let expected = [
            "blob",
            "isaac",
            "companioncube",
            "nurgling",
            "hollowknight",
            "frog",
            "necronwarrior",
            "necronwarriorhooded",
            "necronoverlord",
            "canoptekscarab",
            "eyeofsauron",
            "mushroom",
            "sonichu",
            "drizzle",
        ];
        for id in expected {
            let pat = format!("id: \"{id}\"");
            assert!(
                picker_src.contains(&pat),
                "SettingsCompanionPicker.qml missing companion character `{id}`"
            );
        }
        let actual_count = picker_src.matches("id: \"").count();
        assert_eq!(
            actual_count,
            expected.len(),
            "SettingsCompanionPicker.qml should list exactly {} characters, found {actual_count}",
            expected.len()
        );
    }
}
