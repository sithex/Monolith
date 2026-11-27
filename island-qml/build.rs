use cxx_qt_build::{CxxQtBuilder, QmlModule};
use std::{
    collections::BTreeMap,
    env, fs,
    path::{Path, PathBuf},
    process::Command,
};

struct ParsedCommand {
    name: String,
    args: Vec<String>,
}

struct ParsedEvent {
    type_name: String,
    wire_name: String,
    rust_path: String,
}

fn parse_commands(bindings: &str) -> Result<Vec<ParsedCommand>, String> {
    let start = bindings
        .find("export const commands = {")
        .ok_or("bindings.ts missing export const commands")?;
    let block = &bindings[start..];
    let end = block
        .find("\n};")
        .ok_or("bindings.ts commands block unterminated")?;
    let block = &block[..end];

    let mut out = Vec::new();
    let mut rest = block;
    let marker = "__TAURI_INVOKE(\"";
    while let Some(pos) = rest.find(marker) {
        let after_name_start = &rest[pos + marker.len()..];
        let name_end = after_name_start
            .find('"')
            .ok_or("unterminated command name")?;
        let name = after_name_start[..name_end].to_owned();
        let after_name = &after_name_start[name_end + 1..];
        let close_paren = after_name.find(')').ok_or("unterminated __TAURI_INVOKE")?;
        let call_tail = &after_name[..close_paren];
        let mut args = Vec::new();
        if let Some(brace_start) = call_tail.find('{') {
            if let Some(brace_end) = call_tail[brace_start + 1..].find('}') {
                let raw_args = &call_tail[brace_start + 1..brace_start + 1 + brace_end];
                for arg in raw_args.split(',') {
                    let trimmed = arg.trim();
                    if !trimmed.is_empty() {
                        args.push(trimmed.to_owned());
                    }
                }
            }
        }
        out.push(ParsedCommand { name, args });
        rest = &after_name[close_paren + 1..];
    }
    if out.is_empty() {
        return Err("parsed zero commands from bindings.ts".into());
    }
    Ok(out)
}

fn parse_event_paths(lib_rs: &str) -> Result<BTreeMap<String, String>, String> {
    let start = lib_rs
        .find("tauri_specta::collect_events![")
        .ok_or("lib.rs missing collect_events!")?;
    let block = &lib_rs[start..];
    let inner_start = block.find('[').ok_or("collect_events![")? + 1;
    let inner_end = block[inner_start..]
        .find(']')
        .ok_or("collect_events! unterminated")?;
    let body = &block[inner_start..inner_start + inner_end];

    let mut map = BTreeMap::new();
    for raw in body.split(',') {
        let path = raw.trim();
        if path.is_empty() {
            continue;
        }
        let short = path.rsplit("::").next().ok_or("event type name")?.trim();
        if map.insert(short.to_owned(), path.to_owned()).is_some() {
            return Err(format!("duplicate event short name: {short}"));
        }
    }
    Ok(map)
}

fn parse_events(bindings: &str, lib_rs: &str) -> Result<Vec<ParsedEvent>, String> {
    let paths = parse_event_paths(lib_rs)?;
    let start = bindings
        .find("export const events = {")
        .ok_or("bindings.ts missing export const events")?;
    let block = &bindings[start..];
    let end = block
        .find("\n};")
        .ok_or("bindings.ts events block unterminated")?;
    let block = &block[..end];

    let mut out = Vec::new();
    let mut rest = block;
    let marker = "makeEvent<";
    while let Some(pos) = rest.find(marker) {
        let after_gen = &rest[pos + marker.len()..];
        let gt = after_gen.find('>').ok_or("unterminated makeEvent<...>")?;
        let generics = &after_gen[..gt];
        let type_name = generics
            .split(',')
            .next()
            .ok_or("makeEvent type arg")?
            .trim()
            .to_owned();
        let after_gt = &after_gen[gt + 1..];
        let q1 = after_gt.find('"').ok_or("makeEvent opening quote")? + 1;
        let q2 = after_gt[q1..].find('"').ok_or("makeEvent closing quote")?;
        let wire_name = after_gt[q1..q1 + q2].to_owned();
        let rust_path = paths
            .get(&type_name)
            .ok_or_else(|| {
                format!("event `{type_name}` in bindings.ts missing from lib.rs::collect_events!")
            })?
            .clone();
        out.push(ParsedEvent {
            type_name,
            wire_name,
            rust_path,
        });
        rest = &after_gt[q1 + q2 + 1..];
    }
    if out.len() != paths.len() {
        return Err(format!(
            "bindings.ts event count ({}) != lib.rs::collect_events! count ({})",
            out.len(),
            paths.len()
        ));
    }
    Ok(out)
}

fn generate_contract_rs(
    out_dir: &Path,
    bindings_path: &Path,
    lib_rs_path: &Path,
) -> Result<(), String> {
    let bindings = fs::read_to_string(bindings_path)
        .map_err(|e| format!("read {}: {e}", bindings_path.display()))?;
    let lib_rs = fs::read_to_string(lib_rs_path)
        .map_err(|e| format!("read {}: {e}", lib_rs_path.display()))?;

    let commands = parse_commands(&bindings)?;
    let events = parse_events(&bindings, &lib_rs)?;

    let mut code = String::new();
    code.push_str(
        "// @generated by island-qml/build.rs from island-tauri contract. Do not edit.\n\n",
    );
    code.push_str("#[derive(Debug, Clone, Copy, PartialEq, Eq)]\n");
    code.push_str("pub struct ContractCommandSpec {\n");
    code.push_str("    pub name: &'static str,\n");
    code.push_str("    pub args: &'static [&'static str],\n");
    code.push_str("}\n\n");

    code.push_str("pub const CONTRACT_COMMANDS: &[ContractCommandSpec] = &[\n");
    for cmd in &commands {
        let args_list: Vec<String> = cmd.args.iter().map(|a| format!("{a:?}")).collect();
        code.push_str(&format!(
            "    ContractCommandSpec {{ name: {:?}, args: &[{}] }},\n",
            cmd.name,
            args_list.join(", ")
        ));
    }
    code.push_str("];\n\n");

    code.push_str("#[derive(Debug, Clone, Copy, PartialEq, Eq)]\n");
    code.push_str("pub struct ContractEventSpec {\n");
    code.push_str("    pub type_name: &'static str,\n");
    code.push_str("    pub wire_name: &'static str,\n");
    code.push_str("}\n\n");

    code.push_str("pub const CONTRACT_EVENTS: &[ContractEventSpec] = &[\n");
    for ev in &events {
        code.push_str(&format!(
            "    ContractEventSpec {{ type_name: {:?}, wire_name: {:?} }},\n",
            ev.type_name, ev.wire_name
        ));
    }
    code.push_str("];\n\n");

    code.push_str("pub trait ContractEvent: serde::Serialize {\n");
    code.push_str("    const WIRE_NAME: &'static str;\n");
    code.push_str("}\n\n");
    for ev in &events {
        code.push_str(&format!(
            "impl ContractEvent for crate::core::{} {{\n    const WIRE_NAME: &'static str = {:?};\n}}\n",
            ev.rust_path, ev.wire_name
        ));
    }
    code.push('\n');

    code.push_str("pub fn dispatch_generated(\n");
    code.push_str("    host: std::sync::Arc<crate::host::AppHost>,\n");
    code.push_str("    command: &str,\n");
    code.push_str("    args: serde_json::Value,\n");
    code.push_str(") -> crate::commands::CommandFuture {\n");
    code.push_str("    match command {\n");
    for cmd in &commands {
        code.push_str(&format!(
            "        {:?} => Box::pin(crate::commands::{}(host, args)),\n",
            cmd.name, cmd.name
        ));
    }
    code.push_str("        other => {\n");
    code.push_str("            let msg = format!(\"Unknown command: {other}\");\n");
    code.push_str(
        "            Box::pin(async move { Err(crate::core::error::IslandError::invalid(msg)) })\n",
    );
    code.push_str("        }\n");
    code.push_str("    }\n");
    code.push_str("}\n");

    fs::write(out_dir.join("contract_generated.rs"), code)
        .map_err(|e| format!("write contract_generated.rs: {e}"))?;
    Ok(())
}

fn prepare_openrunde_fonts(manifest_dir: &Path, out_dir: &Path) -> Result<(), String> {
    let fonts_dir = manifest_dir.join("../island-tauri/ui/src/assets/fonts");
    for weight in ["Regular", "Medium", "Semibold", "Bold"] {
        let src = fonts_dir.join(format!("OpenRunde-{weight}.woff2"));
        println!("cargo:rerun-if-changed={}", src.display());
        let dst_woff2 = out_dir.join(format!("OpenRunde-{weight}.woff2"));
        let dst_ttf = out_dir.join(format!("OpenRunde-{weight}.ttf"));
        fs::copy(&src, &dst_woff2).map_err(|e| format!("copy {}: {e}", src.display()))?;
        if dst_ttf.exists() {
            let _ = fs::remove_file(&dst_ttf);
        }
        let status = Command::new("woff2_decompress")
            .arg(&dst_woff2)
            .status()
            .map_err(|e| format!("run woff2_decompress on {}: {e}", dst_woff2.display()))?;
        if !status.success() || !dst_ttf.is_file() {
            return Err(format!(
                "woff2_decompress failed for OpenRunde-{weight}.woff2"
            ));
        }
    }
    Ok(())
}

fn split_top_level_array_items(inner: &str) -> Result<Vec<String>, String> {
    let mut items = Vec::new();
    let mut cur = String::new();
    let mut depth = 0usize;
    let mut in_str = false;
    let mut esc = false;
    for ch in inner.chars() {
        if in_str {
            cur.push(ch);
            if esc {
                esc = false;
            } else if ch == '\\' {
                esc = true;
            } else if ch == '"' {
                in_str = false;
            }
            continue;
        }
        match ch {
            '"' => {
                in_str = true;
                cur.push(ch);
            }
            '{' | '[' => {
                depth += 1;
                cur.push(ch);
            }
            '}' | ']' => {
                depth = depth.saturating_sub(1);
                cur.push(ch);
            }
            ',' if depth == 0 => {
                let t = cur.trim();
                if !t.is_empty() {
                    items.push(t.to_owned());
                }
                cur.clear();
            }
            _ => cur.push(ch),
        }
    }
    let tail = cur.trim();
    if !tail.is_empty() {
        items.push(tail.to_owned());
    }
    Ok(items)
}

fn parse_ts_glyph_map_json(block: &str) -> Result<String, String> {
    let mut entries = Vec::new();
    for raw_line in block.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with("//") {
            continue;
        }
        let Some((key, rest)) = line.split_once(':') else {
            continue;
        };
        let key = key.trim().trim_matches('"');
        let arr_raw = rest.trim().trim_end_matches(',');
        if !arr_raw.starts_with('[') || !arr_raw.ends_with(']') {
            continue;
        }
        let inner = &arr_raw[1..arr_raw.len() - 1];
        let mut normalized = Vec::new();
        for item in split_top_level_array_items(inner)? {
            if item.starts_with('"') {
                normalized.push(format!("{{\"d\":{item}}}"));
            } else if item.starts_with('{') {
                normalized.push(item);
            } else {
                return Err(format!("unexpected glyph item in `{key}`: {item}"));
            }
        }
        entries.push(format!("\"{key}\":[{}]", normalized.join(",")));
    }
    if entries.is_empty() {
        return Err("parsed zero glyphs from icon-glyphs.ts".into());
    }
    Ok(format!("{{{}}}", entries.join(",")))
}

fn generate_icon_glyphs_rs(manifest_dir: &Path, out_dir: &Path) -> Result<(), String> {
    let path = manifest_dir.join("../island-tauri/ui/island/components/icon-glyphs.ts");
    println!("cargo:rerun-if-changed={}", path.display());
    let src = fs::read_to_string(&path).map_err(|e| format!("read {}: {e}", path.display()))?;

    let extract_block = |marker: &str| -> Result<&str, String> {
        let start = src
            .find(marker)
            .ok_or_else(|| format!("missing `{marker}` in icon-glyphs.ts"))?;
        let brace = src[start..]
            .find('{')
            .ok_or_else(|| format!("missing opening brace after `{marker}`"))?
            + start
            + 1;
        let end = src[brace..]
            .find("\n};")
            .ok_or_else(|| format!("unterminated block for `{marker}`"))?
            + brace;
        Ok(&src[brace..end])
    };

    let glyphs_json = parse_ts_glyph_map_json(extract_block("export const GLYPHS:")?)?;
    let active_json = parse_ts_glyph_map_json(extract_block("export const ACTIVE_GLYPHS:")?)?;

    let mut code = String::new();
    code.push_str("// @generated by island-qml/build.rs from icon-glyphs.ts. Do not edit.\n");
    code.push_str(&format!(
        "pub const ICON_GLYPHS_JSON: &str = {glyphs_json:?};\n"
    ));
    code.push_str(&format!(
        "pub const ACTIVE_ICON_GLYPHS_JSON: &str = {active_json:?};\n"
    ));
    fs::write(out_dir.join("icon_glyphs_generated.rs"), code)
        .map_err(|e| format!("write icon_glyphs_generated.rs: {e}"))?;
    Ok(())
}

#[path = "src/terminal/build.rs"]
mod terminal_build;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let manifest_dir = PathBuf::from(env::var("CARGO_MANIFEST_DIR")?);
    let bindings_path = manifest_dir.join("../island-tauri/ui/ipc/bindings.ts");
    let lib_rs_path = manifest_dir.join("../island-tauri/src-tauri/src/lib.rs");

    let qml_files = [
        "qml/Main.qml",
        "qml/BridgeSelfTest.qml",
        "qml/ShellTest.qml",
        "qml/P11SProbe.qml",
        "qml/views/ButtonFeedback.qml",
        "qml/IslandIcon.qml",
        "qml/Topline.qml",
        "qml/SideControls.qml",
        "qml/ViewPager.qml",
        "qml/views/TerminalView.qml",
        "qml/views/TerminalGate.qml",
        "qml/IslandSurface.qml",
        "qml/views/ViewData.qml",
        "qml/views/Pill.qml",
        "qml/views/ViewHost.qml",
        "qml/views/LauncherView.qml",
        "qml/views/MusicView.qml",
        "qml/views/NotificationsView.qml",
        "qml/views/NotificationCard.qml",
        "qml/views/HoverNotice.qml",
        "qml/views/CommandPalette.qml",
        "qml/views/TimerView.qml",
        "qml/views/ScratchpadView.qml",
        "qml/views/ClipboardView.qml",
        "qml/views/AppScroll.qml",
        "qml/views/AppCard.qml",
        "qml/views/AppButton.qml",
        "qml/views/Segmented.qml",
        "qml/views/RangeBar.qml",
        "qml/views/Fader.qml",
        "qml/views/ToggleSwitch.qml",
        "qml/views/NumField.qml",
        "qml/views/Select.qml",
        "qml/views/ServiceNotice.qml",
        "qml/views/FileRow.qml",
        "qml/views/HotkeyField.qml",
        "qml/views/MixerView.qml",
        "qml/views/BrightnessView.qml",
        "qml/views/DownloadsView.qml",
        "qml/views/ShelfView.qml",
        "qml/views/ControlsView.qml",
        "qml/views/AutoclickerView.qml",
        "qml/views/P6Test.qml",
        // P7 Views B
        "qml/views/SchemePicker.qml",
        "qml/views/LayoutEditor.qml",
        "qml/views/SettingsView.qml",
        "qml/views/CalendarEventEditor.qml",
        "qml/views/CalendarView.qml",
        "qml/views/QuickInfoView.qml",
        "qml/views/VoiceControls.qml",
        "qml/views/P7Test.qml",
        "qml/views/settings/SettingsIpc.qml",
        "qml/views/settings/SettingsSwitch.qml",
        "qml/views/settings/SettingsRange.qml",
        "qml/views/settings/SettingsStepper.qml",
        "qml/views/settings/SettingsDropdown.qml",
        "qml/views/settings/SettingsSegmented.qml",
        "qml/views/settings/SettingsButton.qml",
        "qml/views/settings/SettingsSectionIcon.qml",
        "qml/views/settings/SettingsModel.qml",
        "qml/views/settings/SettingsColorField.qml",
        "qml/views/settings/SettingsFontPicker.qml",
        "qml/views/settings/SettingsSoundPicker.qml",
        "qml/views/settings/SettingsShortcutRecorder.qml",
        "qml/views/settings/SettingsAppRulesEditor.qml",
        "qml/views/settings/SettingsWeatherLocation.qml",
        "qml/views/settings/SettingsDesktopAppPicker.qml",
        "qml/views/settings/SettingsCompanionPicker.qml",
        "qml/views/settings/SettingsNotchControls.qml",
        "qml/views/MonitorView.qml",
        "qml/views/UpdatesView.qml",
        "qml/views/ProcessesView.qml",
        "qml/views/P8Poll.qml",
        "qml/views/P8Text.qml",
        "qml/views/P8Button.qml",
        "qml/views/P8Search.qml",
        "qml/views/P8Card.qml",
        "qml/views/P8Gauge.qml",
        "qml/views/P8ViewTest.qml",
        "qml/ParityCapture.qml",
        "qml/views/P8AgentHistory.qml",
        "qml/views/P8AgentLive.qml",
        "qml/views/P8ClaudeCode.qml",
        "qml/views/P8AiStats.qml",
        "qml/views/P8AiOverview.qml",
        "qml/views/P8AiSessions.qml",
        "qml/views/P8AgentRuns.qml",
        "qml/views/P8LiveBadge.qml",
        "qml/views/P8LiveCall.qml",
        "qml/views/P8LiveCard.qml",
        "qml/views/P8LiveDot.qml",
        "qml/views/P8LiveGlyph.qml",
        "qml/views/P8LiveHeader.qml",
        "qml/views/P8LiveKv.qml",
        "qml/views/P8LiveLink.qml",
        "qml/views/P8LiveMeter.qml",
        "qml/views/P8LivePoller.qml",
        "qml/views/P8LiveSpark.qml",
        "qml/views/P8LiveSteps.qml",
        "qml/views/P8LiveText.qml",
        "qml/notices/NoticeController.qml",
        "qml/notices/PreviewNotice.qml",
        "qml/notices/ErrorNotice.qml",
    ];

    println!("cargo:rerun-if-changed={}", bindings_path.display());
    println!("cargo:rerun-if-changed={}", lib_rs_path.display());
    println!("cargo:rerun-if-changed=src/qt_app.h");
    println!("cargo:rerun-if-changed=src/qt_app.cpp");
    for f in qml_files {
        println!("cargo:rerun-if-changed={f}");
    }

    let out_dir = PathBuf::from(env::var("OUT_DIR")?);
    generate_contract_rs(&out_dir, &bindings_path, &lib_rs_path)?;
    prepare_openrunde_fonts(&manifest_dir, &out_dir)?;
    generate_icon_glyphs_rs(&manifest_dir, &out_dir)?;

    let frag_src = PathBuf::from(&manifest_dir).join("qml/shaders/outer_shadow.frag");
    println!("cargo::rerun-if-changed={}", frag_src.display());
    let qsb_out = PathBuf::from(&out_dir).join("outer_shadow.frag.qsb");
    let qsb_bin = std::env::var("QT_QSB").unwrap_or_else(|_| "/usr/lib/qt6/bin/qsb".to_string());
    let qsb_status = std::process::Command::new(&qsb_bin)
        .args(["--qt6", "-o"])
        .arg(&qsb_out)
        .arg(&frag_src)
        .status()?;
    if !qsb_status.success() {
        return Err(format!("qsb failed with status {qsb_status}").into());
    }
    let qrc_out = PathBuf::from(&out_dir).join("shaders.qrc");
    fs::write(
        &qrc_out,
        format!(
            "<RCC><qresource prefix=\"/qt/qml/com/monolith/island\"><file alias=\"qml/shaders/outer_shadow.frag.qsb\">{}</file></qresource></RCC>\n",
            qsb_out.display()
        ),
    )?;

    let mut builder =
        CxxQtBuilder::new_qml_module(QmlModule::new("com.monolith.island").qml_files(qml_files))
            .qt_module("Gui")
            .qt_module("Quick")
            .qt_module("QuickControls2")
            .qt_module("Widgets")
            .file("src/bridge.rs")
            .qrc(&qrc_out)
            .qrc_resources([
                "qml/ThemeCache.js",
                "qml/IconMotion.js",
                "qml/views/P8Metrics.js",
                "qml/views/P8AgentLiveModel.js",
                "qml/views/P8AgentLiveStore.js",
                "qml/views/P8AiModel.js",
                "qml/views/P8Fixtures.js",
                "qml/views/P8ClaudeCodeModel.js",
                "qml/views/P8ClaudeCodeStore.js",
                "qml/views/P8LiveFormat.js",
                "qml/notices/NoticeModel.js",
            ])
            .cpp_file("src/qt_app.cpp");

    unsafe {
        builder = builder.cc_builder(|cc| {
            cc.include("src");
            cc.include("/usr/include/KF6/KWindowSystem");
            cc.include("/usr/include/LayerShellQt");
            cc.flag_if_supported("-Wno-overloaded-virtual");
        });
    }

    builder.build();

    terminal_build::build(&manifest_dir, &out_dir)?;
    println!("cargo:rustc-link-lib=KF6WindowSystem");
    println!("cargo:rustc-link-lib=LayerShellQtInterface");
    Ok(())
}
