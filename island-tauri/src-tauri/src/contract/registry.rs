//! Canonical contract registry (commands, events, and Specta type schema) without Tauri.
//!
//! `island-qml/assets/contract.json` is generated from this module and verified by tests in
//! both `monolith-core` and `monolith-qml-island` so commands, events, and payload shapes cannot
//! drift silently.

use serde_json::{json, Map, Value};
use specta::{
    datatype::{DataType, Enum, Fields, NamedDataType, Primitive, Reference, Struct},
    Types,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CommandDef {
    pub name: &'static str,
    pub args: &'static [&'static str],
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EventDef {
    pub type_name: &'static str,
    pub wire_name: &'static str,
    pub rust_path: &'static str,
}

pub const COMMANDS: &[CommandDef] = &[
    CommandDef {
        name: "launcher_get",
        args: &[],
    },
    CommandDef {
        name: "launcher_command",
        args: &["op"],
    },
    CommandDef {
        name: "layout_get",
        args: &[],
    },
    CommandDef {
        name: "layout_command",
        args: &["op"],
    },
    CommandDef {
        name: "layout_geometry",
        args: &["query"],
    },
    CommandDef {
        name: "visual_get",
        args: &[],
    },
    CommandDef {
        name: "appearance_set",
        args: &["appearance"],
    },
    CommandDef {
        name: "island_bootstrap",
        args: &[],
    },
    CommandDef {
        name: "island_dispatch",
        args: &["intent"],
    },
    CommandDef {
        name: "island_report_geometry",
        args: &["report"],
    },
    CommandDef {
        name: "settings_get",
        args: &[],
    },
    CommandDef {
        name: "settings_patch",
        args: &["patch"],
    },
    CommandDef {
        name: "palette_get",
        args: &[],
    },
    CommandDef {
        name: "hermes_theme_sync",
        args: &["palette"],
    },
    CommandDef {
        name: "notch_scheme_set",
        args: &["palette"],
    },
    CommandDef {
        name: "settings_defaults",
        args: &[],
    },
    CommandDef {
        name: "display_outputs",
        args: &[],
    },
    CommandDef {
        name: "font_families",
        args: &[],
    },
    CommandDef {
        name: "desktop_apps_list",
        args: &[],
    },
    CommandDef {
        name: "desktop_app_launch",
        args: &["desktopId"],
    },
    CommandDef {
        name: "terminal_attach",
        args: &["onEvent"],
    },
    CommandDef {
        name: "terminal_input",
        args: &["data"],
    },
    CommandDef {
        name: "terminal_copy",
        args: &["text"],
    },
    CommandDef {
        name: "terminal_resize",
        args: &["cols", "rows"],
    },
    CommandDef {
        name: "terminal_restart",
        args: &[],
    },
    CommandDef {
        name: "terminal_ack",
        args: &["seq"],
    },
    CommandDef {
        name: "terminal_open_link",
        args: &["uri"],
    },
    CommandDef {
        name: "system_stats",
        args: &[],
    },
    CommandDef {
        name: "monolith_cost",
        args: &[],
    },
    CommandDef {
        name: "process_list",
        args: &[],
    },
    CommandDef {
        name: "process_kill",
        args: &["pid", "startTicks", "signal"],
    },
    CommandDef {
        name: "ai_usage",
        args: &[],
    },
    CommandDef {
        name: "ai_connect",
        args: &["provider"],
    },
    CommandDef {
        name: "agent_live_raw",
        args: &["req"],
    },
    CommandDef {
        name: "agent_live_blocks",
        args: &["op"],
    },
    CommandDef {
        name: "claude_code_raw",
        args: &["req"],
    },
    CommandDef {
        name: "voice_command",
        args: &["op"],
    },
    CommandDef {
        name: "voice_panel",
        args: &["op"],
    },
    CommandDef {
        name: "approval_get",
        args: &[],
    },
    CommandDef {
        name: "approval_answer",
        args: &["answer"],
    },
    CommandDef {
        name: "notifications_list",
        args: &[],
    },
    CommandDef {
        name: "notifications_dismiss",
        args: &["id"],
    },
    CommandDef {
        name: "notifications_clear",
        args: &[],
    },
    CommandDef {
        name: "notification_popup",
        args: &["op"],
    },
    CommandDef {
        name: "notification_sounds",
        args: &[],
    },
    CommandDef {
        name: "notification_sound_preview",
        args: &["id"],
    },
    CommandDef {
        name: "clipboard_list",
        args: &["query", "limit"],
    },
    CommandDef {
        name: "clipboard_get",
        args: &["id"],
    },
    CommandDef {
        name: "clipboard_copy",
        args: &["id"],
    },
    CommandDef {
        name: "clipboard_pin",
        args: &["id", "pinned"],
    },
    CommandDef {
        name: "clipboard_delete",
        args: &["id"],
    },
    CommandDef {
        name: "clipboard_clear",
        args: &[],
    },
    CommandDef {
        name: "clipboard_set_paused",
        args: &["paused"],
    },
    CommandDef {
        name: "weather_refresh",
        args: &[],
    },
    CommandDef {
        name: "weather_geocode",
        args: &["query"],
    },
    CommandDef {
        name: "media_control",
        args: &["cmd"],
    },
    CommandDef {
        name: "media_set_visible",
        args: &["visible"],
    },
    CommandDef {
        name: "timer_get",
        args: &[],
    },
    CommandDef {
        name: "timer_command",
        args: &["op"],
    },
    CommandDef {
        name: "scratchpad_get",
        args: &[],
    },
    CommandDef {
        name: "scratchpad_command",
        args: &["op"],
    },
    CommandDef {
        name: "downloads_get",
        args: &[],
    },
    CommandDef {
        name: "downloads_open",
        args: &["name", "op"],
    },
    CommandDef {
        name: "transfers_get",
        args: &[],
    },
    CommandDef {
        name: "transfer_reveal",
        args: &["id"],
    },
    CommandDef {
        name: "shelf_get",
        args: &[],
    },
    CommandDef {
        name: "shelf_command",
        args: &["op"],
    },
    CommandDef {
        name: "autoclicker_get",
        args: &[],
    },
    CommandDef {
        name: "autoclicker_command",
        args: &["op"],
    },
    CommandDef {
        name: "calendar_get",
        args: &["query"],
    },
    CommandDef {
        name: "calendar_command",
        args: &["op"],
    },
    CommandDef {
        name: "calendar_refresh",
        args: &[],
    },
    CommandDef {
        name: "calendar_set_subscription",
        args: &["url"],
    },
    CommandDef {
        name: "brightness_get",
        args: &[],
    },
    CommandDef {
        name: "brightness_command",
        args: &["op"],
    },
    CommandDef {
        name: "agents_get",
        args: &[],
    },
    CommandDef {
        name: "mixer_get",
        args: &[],
    },
    CommandDef {
        name: "mixer_command",
        args: &["op"],
    },
    CommandDef {
        name: "toggles_get",
        args: &[],
    },
    CommandDef {
        name: "toggles_command",
        args: &["op"],
    },
    CommandDef {
        name: "updates_get",
        args: &[],
    },
    CommandDef {
        name: "updates_refresh",
        args: &[],
    },
    CommandDef {
        name: "updates_install",
        args: &["manager"],
    },
    CommandDef {
        name: "tiles_get",
        args: &[],
    },
    CommandDef {
        name: "tiles_command",
        args: &["op"],
    },
    CommandDef {
        name: "test_probe_reply",
        args: &["id", "ok", "valueJson"],
    },
];

pub const EVENTS: &[EventDef] = &[
    EventDef {
        type_name: "AgentsChanged",
        wire_name: "agents-changed",
        rust_path: "contract::controls::AgentsChanged",
    },
    EventDef {
        type_name: "AnchorSignal",
        wire_name: "anchor-signal",
        rust_path: "contract::events::AnchorSignal",
    },
    EventDef {
        type_name: "ApprovalChanged",
        wire_name: "approval-changed",
        rust_path: "contract::approvals::ApprovalChanged",
    },
    EventDef {
        type_name: "AutoclickerChanged",
        wire_name: "autoclicker-changed",
        rust_path: "contract::apps::AutoclickerChanged",
    },
    EventDef {
        type_name: "BluetoothChanged",
        wire_name: "bluetooth-changed",
        rust_path: "contract::system::BluetoothChanged",
    },
    EventDef {
        type_name: "BrightnessChanged",
        wire_name: "brightness-changed",
        rust_path: "contract::controls::BrightnessChanged",
    },
    EventDef {
        type_name: "CalendarChanged",
        wire_name: "calendar-changed",
        rust_path: "contract::apps::CalendarChanged",
    },
    EventDef {
        type_name: "ClipboardAdded",
        wire_name: "clipboard-added",
        rust_path: "contract::clipboard::ClipboardAdded",
    },
    EventDef {
        type_name: "ClipboardStatusChanged",
        wire_name: "clipboard-status-changed",
        rust_path: "contract::clipboard::ClipboardStatusChanged",
    },
    EventDef {
        type_name: "DownloadsChanged",
        wire_name: "downloads-changed",
        rust_path: "contract::apps::DownloadsChanged",
    },
    EventDef {
        type_name: "EqualizerChanged",
        wire_name: "equalizer-changed",
        rust_path: "contract::system::EqualizerChanged",
    },
    EventDef {
        type_name: "IslandCue",
        wire_name: "island-cue",
        rust_path: "contract::events::IslandCue",
    },
    EventDef {
        type_name: "IslandStateChanged",
        wire_name: "island-state-changed",
        rust_path: "contract::events::IslandStateChanged",
    },
    EventDef {
        type_name: "LauncherChanged",
        wire_name: "launcher-changed",
        rust_path: "contract::workspace::LauncherChanged",
    },
    EventDef {
        type_name: "LayoutChanged",
        wire_name: "layout-changed",
        rust_path: "contract::workspace::LayoutChanged",
    },
    EventDef {
        type_name: "LyricsChanged",
        wire_name: "lyrics-changed",
        rust_path: "contract::system::LyricsChanged",
    },
    EventDef {
        type_name: "MediaChanged",
        wire_name: "media-changed",
        rust_path: "contract::system::MediaChanged",
    },
    EventDef {
        type_name: "MixerChanged",
        wire_name: "mixer-changed",
        rust_path: "contract::controls::MixerChanged",
    },
    EventDef {
        type_name: "NotificationClosed",
        wire_name: "notification-closed",
        rust_path: "contract::notify::NotificationClosed",
    },
    EventDef {
        type_name: "NotificationPopups",
        wire_name: "notification-popups",
        rust_path: "integrations::notifications::popups::NotificationPopups",
    },
    EventDef {
        type_name: "NotificationReceived",
        wire_name: "notification-received",
        rust_path: "contract::notify::NotificationReceived",
    },
    EventDef {
        type_name: "NotificationSnapshot",
        wire_name: "notification-snapshot",
        rust_path: "contract::notify::NotificationSnapshot",
    },
    EventDef {
        type_name: "PaletteChanged",
        wire_name: "palette-changed",
        rust_path: "contract::events::PaletteChanged",
    },
    EventDef {
        type_name: "PowerChanged",
        wire_name: "power-changed",
        rust_path: "contract::events::PowerChanged",
    },
    EventDef {
        type_name: "ScratchpadChanged",
        wire_name: "scratchpad-changed",
        rust_path: "contract::apps::ScratchpadChanged",
    },
    EventDef {
        type_name: "ServiceStatus",
        wire_name: "service-status",
        rust_path: "contract::system::ServiceStatus",
    },
    EventDef {
        type_name: "SettingsChanged",
        wire_name: "settings-changed",
        rust_path: "contract::events::SettingsChanged",
    },
    EventDef {
        type_name: "ShelfChanged",
        wire_name: "shelf-changed",
        rust_path: "contract::apps::ShelfChanged",
    },
    EventDef {
        type_name: "TilesChanged",
        wire_name: "tiles-changed",
        rust_path: "contract::tiles::TilesChanged",
    },
    EventDef {
        type_name: "TimerChanged",
        wire_name: "timer-changed",
        rust_path: "contract::apps::TimerChanged",
    },
    EventDef {
        type_name: "TogglesChanged",
        wire_name: "toggles-changed",
        rust_path: "contract::controls::TogglesChanged",
    },
    EventDef {
        type_name: "TransfersChanged",
        wire_name: "transfers-changed",
        rust_path: "contract::apps::TransfersChanged",
    },
    EventDef {
        type_name: "UpdatesChanged",
        wire_name: "updates-changed",
        rust_path: "contract::controls::UpdatesChanged",
    },
    EventDef {
        type_name: "VisualChanged",
        wire_name: "visual-changed",
        rust_path: "contract::frontend::VisualChanged",
    },
    EventDef {
        type_name: "WeatherChanged",
        wire_name: "weather-changed",
        rust_path: "contract::events::WeatherChanged",
    },
];

pub fn contract_types() -> Types {
    use crate::{
        commands::fonts::FontFamily,
        contract::{
            agent_live::{AgentLiveBlocks, AgentLiveBlocksOp, AgentLiveRaw, AgentLiveRequest},
            ai::{AiConnectResult, AiProvider, AiUsage, VoiceOp, VoicePanel, VoicePanelOp, VoiceStatus},
            approvals::{ApprovalAnswer, ApprovalChanged},
            apps::{
                AutoclickerChanged, AutoclickerOp, CalendarChanged, CalendarOp, CalendarQuery,
                DownloadsChanged, OpenDownload, ScratchpadChanged, ScratchpadOp, ShelfChanged,
                ShelfOp, TimerChanged, TimerOp, TransfersChanged,
            },
            claude_code::{ClaudeCodeRaw, ClaudeCodeRequest},
            clipboard::{ClipContent, ClipSummary, ClipboardAdded, ClipboardStatusChanged},
            controls::{
                AgentsChanged, BrightnessChanged, BrightnessOp, MixerChanged, MixerOp,
                TogglesChanged, TogglesOp, UpdateManager, UpdatesChanged,
            },
            desktop_apps::DesktopApp,
            events::{
                AnchorSignal, IslandCue, IslandStateChanged, PaletteChanged, PowerChanged,
                SettingsChanged, WeatherChanged,
            },
            frontend::{Appearance, VisualChanged},
            island::{
                BootstrapSnapshot, GeometryAck, GeometryReport, IslandState, UiIntent,
            },
            notify::{
                IslandNotification, NotificationClosed, NotificationReceived, NotificationSnapshot,
            },
            palette::Palette,
            settings::{Settings, SettingsPatch},
            system::{
                BluetoothChanged, DisplayInfo, EqualizerChanged, GeoPlace, KillSignal,
                LyricsChanged, MediaChanged, MediaCommand, MonolithCost, ProcessList,
                ServiceStatus, SystemStats,
            },
            terminal::{TerminalEvent, TerminalSnapshot},
            tiles::{TilesChanged, TilesOp},
            workspace::{
                LauncherChanged, LauncherOp, LayoutChanged, LayoutGeometry, LayoutGeometryQuery,
                LayoutOp,
            },
        },
        error::IslandError,
        integrations::notifications::{popup_commands::PopupOp, popups::NotificationPopups},
    };

    let mut types = Types::default();
    // Explicit roots
    types
        .register_mut::<UiIntent>()
        .register_mut::<ClipSummary>()
        .register_mut::<ClipContent>()
        .register_mut::<DisplayInfo>()
        .register_mut::<IslandError>()
        // Command arg & return types
        .register_mut::<LauncherOp>()
        .register_mut::<LayoutOp>()
        .register_mut::<LayoutGeometryQuery>()
        .register_mut::<LayoutGeometry>()
        .register_mut::<Appearance>()
        .register_mut::<BootstrapSnapshot>()
        .register_mut::<IslandState>()
        .register_mut::<GeometryReport>()
        .register_mut::<GeometryAck>()
        .register_mut::<Settings>()
        .register_mut::<SettingsPatch>()
        .register_mut::<Palette>()
        .register_mut::<Vec<FontFamily>>()
        .register_mut::<Vec<DesktopApp>>()
        .register_mut::<TerminalSnapshot>()
        .register_mut::<TerminalEvent>()
        .register_mut::<SystemStats>()
        .register_mut::<MonolithCost>()
        .register_mut::<ProcessList>()
        .register_mut::<KillSignal>()
        .register_mut::<AiUsage>()
        .register_mut::<AiProvider>()
        .register_mut::<AiConnectResult>()
        .register_mut::<AgentLiveRequest>()
        .register_mut::<AgentLiveRaw>()
        .register_mut::<AgentLiveBlocksOp>()
        .register_mut::<AgentLiveBlocks>()
        .register_mut::<ClaudeCodeRequest>()
        .register_mut::<ClaudeCodeRaw>()
        .register_mut::<VoiceOp>()
        .register_mut::<VoiceStatus>()
        .register_mut::<VoicePanelOp>()
        .register_mut::<VoicePanel>()
        .register_mut::<ApprovalAnswer>()
        .register_mut::<Vec<IslandNotification>>()
        .register_mut::<PopupOp>()
        .register_mut::<Vec<GeoPlace>>()
        .register_mut::<MediaCommand>()
        .register_mut::<TimerOp>()
        .register_mut::<ScratchpadOp>()
        .register_mut::<OpenDownload>()
        .register_mut::<ShelfOp>()
        .register_mut::<AutoclickerOp>()
        .register_mut::<CalendarQuery>()
        .register_mut::<CalendarOp>()
        .register_mut::<BrightnessOp>()
        .register_mut::<MixerOp>()
        .register_mut::<TogglesOp>()
        .register_mut::<UpdateManager>()
        .register_mut::<TilesOp>()
        // Events
        .register_mut::<AgentsChanged>()
        .register_mut::<AnchorSignal>()
        .register_mut::<ApprovalChanged>()
        .register_mut::<AutoclickerChanged>()
        .register_mut::<BluetoothChanged>()
        .register_mut::<BrightnessChanged>()
        .register_mut::<CalendarChanged>()
        .register_mut::<ClipboardAdded>()
        .register_mut::<ClipboardStatusChanged>()
        .register_mut::<DownloadsChanged>()
        .register_mut::<EqualizerChanged>()
        .register_mut::<IslandCue>()
        .register_mut::<IslandStateChanged>()
        .register_mut::<LauncherChanged>()
        .register_mut::<LayoutChanged>()
        .register_mut::<LyricsChanged>()
        .register_mut::<MediaChanged>()
        .register_mut::<MixerChanged>()
        .register_mut::<NotificationClosed>()
        .register_mut::<NotificationPopups>()
        .register_mut::<NotificationReceived>()
        .register_mut::<NotificationSnapshot>()
        .register_mut::<PaletteChanged>()
        .register_mut::<PowerChanged>()
        .register_mut::<ScratchpadChanged>()
        .register_mut::<ServiceStatus>()
        .register_mut::<SettingsChanged>()
        .register_mut::<ShelfChanged>()
        .register_mut::<TilesChanged>()
        .register_mut::<TimerChanged>()
        .register_mut::<TogglesChanged>()
        .register_mut::<TransfersChanged>()
        .register_mut::<UpdatesChanged>()
        .register_mut::<VisualChanged>()
        .register_mut::<WeatherChanged>();
    types
}

fn primitive_name(p: &Primitive) -> &'static str {
    match p {
        Primitive::i8 => "i8",
        Primitive::i16 => "i16",
        Primitive::i32 => "i32",
        Primitive::i64 => "i64",
        Primitive::i128 => "i128",
        Primitive::isize => "isize",
        Primitive::u8 => "u8",
        Primitive::u16 => "u16",
        Primitive::u32 => "u32",
        Primitive::u64 => "u64",
        Primitive::u128 => "u128",
        Primitive::usize => "usize",
        Primitive::f16 => "f16",
        Primitive::f32 => "f32",
        Primitive::f64 => "f64",
        Primitive::f128 => "f128",
        Primitive::bool => "bool",
        Primitive::char => "char",
        Primitive::str => "str",
    }
}

fn datatype_json(dt: &DataType, types: &Types) -> Value {
    match dt {
        DataType::Primitive(p) => json!(primitive_name(p)),
        DataType::List(l) => json!({
            "list": datatype_json(&l.ty, types),
            "length": l.length,
            "unique": l.unique,
        }),
        DataType::Map(m) => json!({
            "map": [datatype_json(m.key_ty(), types), datatype_json(m.value_ty(), types)],
        }),
        DataType::Struct(s) => struct_json(s, types),
        DataType::Enum(e) => enum_json(e, types),
        DataType::Tuple(t) => json!({
            "tuple": t.elements.iter().map(|el| datatype_json(el, types)).collect::<Vec<_>>(),
        }),
        DataType::Nullable(inner) => json!({
            "nullable": datatype_json(inner, types),
        }),
        DataType::Intersection(items) => json!({
            "intersection": items.iter().map(|it| datatype_json(it, types)).collect::<Vec<_>>(),
        }),
        DataType::Generic(g) => json!({ "generic": g.name().as_ref() }),
        DataType::Reference(Reference::Named(nr)) => {
            let name = types
                .get(nr)
                .map(|n| n.name.as_ref())
                .unwrap_or("<unresolved>");
            match &nr.inner {
                specta::datatype::NamedReferenceType::Reference { generics, .. } => {
                    if generics.is_empty() {
                        json!({ "ref": name })
                    } else {
                        json!({
                            "ref": name,
                            "generics": generics.iter().map(|(_, g)| datatype_json(g, types)).collect::<Vec<_>>(),
                        })
                    }
                }
                specta::datatype::NamedReferenceType::Inline { dt, .. } => {
                    json!({ "inline": datatype_json(dt, types) })
                }
                specta::datatype::NamedReferenceType::Recursive(_) => {
                    json!({ "recursive": name })
                }
            }
        }
        DataType::Reference(Reference::Opaque(op)) => json!({ "opaque": format!("{op:?}") }),
    }
}

fn fields_json(fields: &Fields, types: &Types) -> Value {
    match fields {
        Fields::Unit => json!("unit"),
        Fields::Unnamed(u) => json!({
            "unnamed": u.fields.iter().map(|f| json!({
                "optional": f.optional,
                "ty": f.ty.as_ref().map(|t| datatype_json(t, types)),
            })).collect::<Vec<_>>(),
        }),
        Fields::Named(n) => {
            let mut map = Map::new();
            for (name, f) in &n.fields {
                map.insert(
                    name.to_string(),
                    json!({
                        "optional": f.optional,
                        "ty": f.ty.as_ref().map(|t| datatype_json(t, types)),
                    }),
                );
            }
            json!({ "named": map })
        }
    }
}

fn struct_json(s: &Struct, types: &Types) -> Value {
    json!({ "struct": fields_json(&s.fields, types) })
}

fn enum_json(e: &Enum, types: &Types) -> Value {
    let variants: Vec<Value> = e
        .variants
        .iter()
        .filter(|(_, v)| !v.skip)
        .map(|(name, v)| {
            json!({
                "name": name.as_ref(),
                "fields": fields_json(&v.fields, types),
            })
        })
        .collect();
    json!({ "enum": variants })
}

fn named_type_json(ndt: &NamedDataType, types: &Types) -> Value {
    json!({
        "name": ndt.name.as_ref(),
        "generics": ndt.generics.iter().map(|g| g.name.as_ref()).collect::<Vec<_>>(),
        "ty": ndt.ty.as_ref().map(|dt| datatype_json(dt, types)),
    })
}

pub fn export_contract_json() -> String {
    let types = contract_types();
    let commands: Vec<Value> = COMMANDS
        .iter()
        .map(|c| json!({ "name": c.name, "args": c.args }))
        .collect();
    let events: Vec<Value> = EVENTS
        .iter()
        .map(|e| {
            json!({
                "typeName": e.type_name,
                "wireName": e.wire_name,
                "rustPath": e.rust_path,
            })
        })
        .collect();
    let mut named: Vec<Value> = types
        .into_sorted_iter()
        .map(|ndt| named_type_json(ndt, &types))
        .collect();
    named.sort_by(|a, b| a["name"].as_str().cmp(&b["name"].as_str()));

    let root = json!({
        "schemaVersion": 1,
        "commands": commands,
        "events": events,
        "types": named,
    });
    let mut out = serde_json::to_string_pretty(&root).unwrap_or_default();
    out.push('\n');
    out
}

fn is_64bit_int(p: &Primitive) -> bool {
    matches!(
        p,
        Primitive::i64 | Primitive::u64 | Primitive::i128 | Primitive::u128 | Primitive::isize | Primitive::usize
    )
}

fn is_numeric_primitive(p: &Primitive) -> bool {
    matches!(
        p,
        Primitive::i8
            | Primitive::i16
            | Primitive::i32
            | Primitive::i64
            | Primitive::i128
            | Primitive::isize
            | Primitive::u8
            | Primitive::u16
            | Primitive::u32
            | Primitive::u64
            | Primitive::u128
            | Primitive::usize
            | Primitive::f16
            | Primitive::f32
            | Primitive::f64
            | Primitive::f128
    )
}

fn visit_datatype_for_64bit(type_name: &str, dt: &DataType) -> Result<(), String> {
    match dt {
        DataType::Primitive(p) if is_64bit_int(p) => {
            Err(format!("64-bit integer `{}` in IPC type `{type_name}`", primitive_name(p)))
        }
        DataType::List(l) => visit_datatype_for_64bit(type_name, &l.ty),
        DataType::Map(m) => {
            visit_datatype_for_64bit(type_name, m.key_ty())?;
            visit_datatype_for_64bit(type_name, m.value_ty())
        }
        DataType::Struct(s) => visit_fields_for_64bit(type_name, &s.fields),
        DataType::Enum(e) => {
            for (_, v) in &e.variants {
                if !v.skip {
                    visit_fields_for_64bit(type_name, &v.fields)?;
                }
            }
            Ok(())
        }
        DataType::Tuple(t) => {
            for el in &t.elements {
                visit_datatype_for_64bit(type_name, el)?;
            }
            Ok(())
        }
        DataType::Nullable(inner) => visit_datatype_for_64bit(type_name, inner),
        DataType::Intersection(items) => {
            for it in items {
                visit_datatype_for_64bit(type_name, it)?;
            }
            Ok(())
        }
        DataType::Reference(Reference::Named(nr)) => match &nr.inner {
            specta::datatype::NamedReferenceType::Reference { generics, .. } => {
                for (_, g) in generics {
                    visit_datatype_for_64bit(type_name, g)?;
                }
                Ok(())
            }
            specta::datatype::NamedReferenceType::Inline { dt, .. } => {
                visit_datatype_for_64bit(type_name, dt)
            }
            specta::datatype::NamedReferenceType::Recursive(_) => Ok(()),
        },
        _ => Ok(()),
    }
}

fn visit_fields_for_64bit(type_name: &str, fields: &Fields) -> Result<(), String> {
    match fields {
        Fields::Unit => Ok(()),
        Fields::Unnamed(u) => {
            for f in &u.fields {
                if let Some(t) = &f.ty {
                    visit_datatype_for_64bit(type_name, t)?;
                }
            }
            Ok(())
        }
        Fields::Named(n) => {
            for (_, f) in &n.fields {
                if let Some(t) = &f.ty {
                    visit_datatype_for_64bit(type_name, t)?;
                }
            }
            Ok(())
        }
    }
}

fn to_camel_case(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut upper = false;
    for ch in s.chars() {
        if ch == '_' {
            upper = true;
        } else if upper {
            out.extend(ch.to_uppercase());
            upper = false;
        } else {
            out.push(ch);
        }
    }
    out
}

fn check_nullable_numeric_fields(
    type_name: &str,
    fields: &Fields,
    allowed: &[(&str, &str)],
) -> Result<(), String> {
    match fields {
        Fields::Named(n) => {
            for (field, f) in &n.fields {
                if let Some(DataType::Nullable(inner)) = &f.ty {
                    if let DataType::Primitive(p) = inner.as_ref() {
                        let camel = to_camel_case(field.as_ref());
                        if is_numeric_primitive(p)
                            && !allowed.contains(&(type_name, field.as_ref()))
                            && !allowed.contains(&(type_name, camel.as_str()))
                        {
                            return Err(format!(
                                "unexpected nullable numeric field {type_name}.{field} ({camel})"
                            ));
                        }
                    }
                }
            }
            Ok(())
        }
        _ => Ok(()),
    }
}

pub fn check_contract_types_clean() -> Result<(), String> {
    let types = contract_types();
    let allowed: &[(&str, &str)] = &[
        ("SystemStats", "cpu"),
        ("SystemStats", "memPct"),
        ("SystemStats", "memUsed"),
        ("SystemStats", "memTotal"),
        ("SystemStats", "uptime"),
        ("SystemStats", "cpuCount"),
        ("TerminalSnapshot", "pid"),
        ("TerminalEvent", "code"),
        ("PowerState", "percent"),
        ("PowerState", "timeToEmpty"),
        ("PowerState", "timeToFull"),
        ("WeatherState", "tempC"),
        ("WeatherState", "code"),
        ("WeatherState", "temp"),
        ("WeatherState", "updatedAt"),
        ("BtDevice", "batteryPercent"),
        ("NowPlaying", "positionMs"),
        ("NowPlaying", "durationMs"),
        ("NowPlaying", "volumePercent"),
        ("NowPlaying", "pid"),
        ("LyricsChanged", "activeIndex"),
        ("CalendarChanged", "ageMs"),
        ("CalendarChanged", "updatedAt"),
        ("BrightnessDisplay", "percent"),
        ("AgentChip", "apiCallCount"),
        ("MixerSink", "volumePercent"),
        ("MixerStream", "volumePercent"),
        ("MixerStream", "pid"),
        ("MixerApp", "volumePercent"),
        ("MixerApp", "sinkIndex"),
        ("UpdatesChanged", "count"),
        ("UpdatesChanged", "repoCount"),
        ("UpdatesChanged", "aurCount"),
        ("UpdatesChanged", "ageSecs"),
        ("KeepAwakeTile", "remainingMs"),
        ("TailscaleTile", "onlineCount"),
        ("TilesOp", "durationMs"),
        ("IslandNotification", "progress"),
        ("AgentLiveRaw", "terminalPid"),
        ("ClaudeCodeRequest", "budgetBytes"),
        ("ClaudeCodeFact", "at"),
        ("DbSession", "cost"),
        ("DbSession", "startedAt"),
        ("DbSession", "endedAt"),
        ("DbSession", "lastActivityAt"),
        ("DbSession", "lastSeen"),
        ("DbTask", "cost"),
        ("DbDelegation", "dispatchedAt"),
        ("DbDelegation", "completedAt"),
        ("DbData", "turns"),
        ("HistoryRaw", "savings"),
        ("Popup", "remainingMs"),
        ("MonolithCost", "cpu"),
        ("MonolithCost", "pssBytes"),
        ("MonolithCost", "wakeups"),
        ("MonolithCost", "plasmashellCpu"),
        ("MonolithCost", "kwinCpu"),
        ("ProcessRow", "cpu"),
        ("ProcessRow", "gpu"),
        ("ProcessRow", "vramBytes"),
    ];

    let mut saw_companion = false;
    let mut saw_geometry_scale = false;
    let mut saw_island_mode = false;

    for ndt in types.into_sorted_iter() {
        let name = ndt.name.as_ref();
        let Some(ty) = &ndt.ty else {
            continue;
        };
        visit_datatype_for_64bit(name, ty)?;
        match ty {
            DataType::Struct(s) => {
                check_nullable_numeric_fields(name, &s.fields, allowed)?;
                if name == "GeometryReport" {
                    if let Fields::Named(n) = &s.fields {
                        if let Some((_, f)) = n.fields.iter().find(|(k, _)| k == "scale") {
                            if matches!(f.ty, Some(DataType::Primitive(Primitive::f64))) {
                                saw_geometry_scale = true;
                            }
                        }
                    }
                }
            }
            DataType::Enum(e) => {
                for (vname, v) in &e.variants {
                    if !v.skip {
                        check_nullable_numeric_fields(name, &v.fields, allowed)?;
                    }
                    let vlower = vname.to_ascii_lowercase();
                    if name == "CompanionCharacter" && vlower == "salamander" {
                        return Err("removed companion must not be advertised".into());
                    }
                    if name == "CompanionCharacter" && vlower == "obelisk" {
                        return Err("legacy companion must not leak into public choices".into());
                    }
                }
                if name == "CompanionCharacter" {
                    let names: Vec<String> = e
                        .variants
                        .iter()
                        .filter(|(_, v)| !v.skip)
                        .map(|(k, _)| k.to_ascii_lowercase())
                        .collect();
                    for id in [
                        "blob",
                        "isaac",
                        "notchmimic",
                        "companioncube",
                        "nurgling",
                        "hollowknight",
                        "frog",
                        "necronwarrior",
                        "necronoverlord",
                        "canoptekscarab",
                        "eyeofsauron",
                        "mushroom",
                        "sonichu",
                    ] {
                        if !names.iter().any(|n| n == id) {
                            return Err(format!("CompanionCharacter missing `{id}`"));
                        }
                    }
                    saw_companion = true;
                }
                if name == "IslandMode" {
                    let names: Vec<String> = e
                        .variants
                        .iter()
                        .filter(|(_, v)| !v.skip)
                        .map(|(k, _)| k.to_ascii_lowercase())
                        .collect();
                    if names == ["still", "hover", "large"] {
                        saw_island_mode = true;
                    }
                }
            }
            _ => {}
        }
    }

    if !saw_companion {
        return Err("CompanionCharacter missing from contract types".into());
    }
    if !saw_geometry_scale {
        return Err("GeometryReport.scale f64 missing from contract types".into());
    }
    if !saw_island_mode {
        return Err("IslandMode [still, hover, large] mismatch".into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn registry_contract_types_are_clean() {
        check_contract_types_clean().unwrap();
    }

    #[test]
    #[ignore = "writes island-qml/assets/contract.json; run explicitly to regenerate"]
    fn export_contract_json_file() {
        let out_path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../island-qml/assets/contract.json");
        std::fs::write(out_path, export_contract_json()).unwrap();
    }

    #[cfg(feature = "tauri-app")]
    #[test]
    fn registry_matches_tauri_specta_surface() {
        use std::collections::BTreeSet;
        let tauri_build_rs = include_str!("../../build.rs");
        let list = tauri_build_rs
            .split("COMMANDS: &[&str] = &[")
            .nth(1)
            .and_then(|s| s.split("];").next())
            .unwrap();
        let build_cmds: Vec<String> = list
            .split('"')
            .skip(1)
            .step_by(2)
            .map(str::to_owned)
            .collect();
        let reg_cmds: Vec<String> = COMMANDS.iter().map(|c| c.name.to_owned()).collect();
        assert_eq!(reg_cmds, build_cmds);

        let bindings_ts = include_str!("../../../ui/ipc/bindings.ts");
        let ev_block = bindings_ts
            .split("export const events = {")
            .nth(1)
            .and_then(|s| s.split("\n};").next())
            .unwrap();
        let expected_events: BTreeSet<String> = ev_block
            .lines()
            .filter_map(|line| {
                let rest = line.split("makeEvent<").nth(1)?;
                let wire = rest.split('"').nth(1)?;
                Some(wire.to_owned())
            })
            .collect();
        let reg_events: BTreeSet<String> = EVENTS.iter().map(|e| e.wire_name.to_owned()).collect();
        assert_eq!(reg_events, expected_events);
    }
}
