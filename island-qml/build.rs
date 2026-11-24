use cxx_qt_build::{CxxQtBuilder, QmlModule};
use std::{
    collections::BTreeMap,
    env, fs,
    path::{Path, PathBuf},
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

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let manifest_dir = PathBuf::from(env::var("CARGO_MANIFEST_DIR")?);
    let bindings_path = manifest_dir.join("../island-tauri/ui/ipc/bindings.ts");
    let lib_rs_path = manifest_dir.join("../island-tauri/src-tauri/src/lib.rs");

    println!("cargo:rerun-if-changed={}", bindings_path.display());
    println!("cargo:rerun-if-changed={}", lib_rs_path.display());
    println!("cargo:rerun-if-changed=src/qt_app.h");
    println!("cargo:rerun-if-changed=src/qt_app.cpp");
    println!("cargo:rerun-if-changed=qml/Main.qml");
    println!("cargo:rerun-if-changed=qml/BridgeSelfTest.qml");

    let out_dir = PathBuf::from(env::var("OUT_DIR")?);
    generate_contract_rs(&out_dir, &bindings_path, &lib_rs_path)?;

    let mut builder = CxxQtBuilder::new_qml_module(
        QmlModule::new("com.monolith.island").qml_files(["qml/Main.qml", "qml/BridgeSelfTest.qml"]),
    )
    .qt_module("Gui")
    .qt_module("Quick")
    .qt_module("QuickControls2")
    .qt_module("Widgets")
    .file("src/bridge.rs")
    .cpp_file("src/qt_app.cpp");

    unsafe {
        builder = builder.cc_builder(|cc| {
            cc.include("src");
            cc.flag_if_supported("-Wno-overloaded-virtual");
        });
    }

    builder.build();
    Ok(())
}
