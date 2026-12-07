// View naming, labels, icons, and layout actions.

use super::{IslandState, IslandView, LayoutAction, LayoutModel, LiveQuickFlags, Settings};

pub fn view_wire_name(view: IslandView) -> &'static str {
    match view {
        IslandView::Terminal => "terminal",
        IslandView::Monitor => "monitor",
        IslandView::Ai => "ai",
        IslandView::Settings => "settings",
        IslandView::Notifications => "notifications",
        IslandView::Clipboard => "clipboard",
        IslandView::Music => "music",
        IslandView::QuickInfo => "quickInfo",
        IslandView::Timer => "timer",
        IslandView::Calendar => "calendar",
        IslandView::Scratchpad => "scratchpad",
        IslandView::Downloads => "downloads",
        IslandView::Controls => "controls",
        IslandView::Mixer => "mixer",
        IslandView::Brightness => "brightness",
        IslandView::Agents => "agents",
        IslandView::Updates => "updates",
        IslandView::Launcher => "launcher",
        IslandView::Shelf => "shelf",
        IslandView::Autoclicker => "autoclicker",
    }
}

pub fn parse_view(name: &str) -> Option<IslandView> {
    Some(match name {
        "terminal" => IslandView::Terminal,
        "monitor" => IslandView::Monitor,
        "ai" => IslandView::Ai,
        "settings" => IslandView::Settings,
        "notifications" => IslandView::Notifications,
        "clipboard" => IslandView::Clipboard,
        "music" => IslandView::Music,
        "quickInfo" => IslandView::QuickInfo,
        "timer" => IslandView::Timer,
        "calendar" => IslandView::Calendar,
        "scratchpad" => IslandView::Scratchpad,
        "downloads" => IslandView::Downloads,
        "controls" => IslandView::Controls,
        "mixer" => IslandView::Mixer,
        "brightness" => IslandView::Brightness,
        "agents" => IslandView::Agents,
        "updates" => IslandView::Updates,
        "launcher" => IslandView::Launcher,
        "shelf" => IslandView::Shelf,
        "autoclicker" => IslandView::Autoclicker,
        _ => return None,
    })
}

pub fn view_label(view: IslandView) -> &'static str {
    match view {
        IslandView::Terminal => "Hermes",
        IslandView::Monitor => "System monitor",
        IslandView::Ai => "AI Agents",
        IslandView::Settings => "Settings",
        IslandView::Launcher => "Apps",
        IslandView::Notifications => "Notifications",
        IslandView::Clipboard => "Clipboard",
        IslandView::Music => "Now playing",
        IslandView::QuickInfo => "Quick info",
        IslandView::Timer => "Timer",
        IslandView::Calendar => "Calendar",
        IslandView::Scratchpad => "Scratchpad",
        IslandView::Downloads => "Downloads",
        IslandView::Controls => "Controls",
        IslandView::Mixer => "Volume mixer",
        IslandView::Brightness => "Brightness",
        IslandView::Agents => "Agent runs",
        IslandView::Updates => "Package updates",
        IslandView::Shelf => "Shelf",
        IslandView::Autoclicker => "Autoclicker",
    }
}

pub fn view_icon(view: IslandView) -> &'static str {
    match view {
        IslandView::Terminal => "terminal",
        IslandView::Monitor => "monitor",
        IslandView::Ai | IslandView::Agents => "spark",
        IslandView::Settings => "settings",
        IslandView::Notifications => "bell",
        IslandView::Clipboard => "clipboard",
        IslandView::Music => "music",
        IslandView::Timer => "timer",
        IslandView::Calendar => "calendar",
        IslandView::Scratchpad => "note",
        IslandView::Downloads | IslandView::Updates => "download",
        IslandView::Controls => "controls",
        IslandView::Mixer => "volume",
        IslandView::Brightness => "sun",
        IslandView::QuickInfo => "weather",
        IslandView::Launcher => "grid",
        IslandView::Shelf => "shelf",
        IslandView::Autoclicker => "cursor",
    }
}

pub fn is_compact_view(view: IslandView) -> bool {
    matches!(
        view,
        IslandView::Launcher
            | IslandView::Agents
            | IslandView::Mixer
            | IslandView::Brightness
            | IslandView::Timer
            | IslandView::QuickInfo
            | IslandView::Downloads
            | IslandView::Clipboard
            | IslandView::Notifications
            | IslandView::Scratchpad
            | IslandView::Controls
            | IslandView::Shelf
            | IslandView::Autoclicker
    )
}

pub fn is_quick_action(action: &LayoutAction) -> bool {
    matches!(
        action,
        LayoutAction::PlayPause {}
            | LayoutAction::NextTrack {}
            | LayoutAction::PreviousTrack {}
            | LayoutAction::ToggleDnd {}
            | LayoutAction::MicMute {}
            | LayoutAction::CyclePowerProfile {}
            | LayoutAction::Screenshot {}
            | LayoutAction::PickColour {}
            | LayoutAction::KeepAwake {}
            | LayoutAction::ToggleGameMode {}
            | LayoutAction::CommandPalette {}
            | LayoutAction::ToggleAutoclicker {}
            | LayoutAction::Collapse {}
            | LayoutAction::LaunchDesktop { .. }
    )
}

pub fn layout_action_view(action: &LayoutAction) -> IslandView {
    match action {
        LayoutAction::OpenApp { view } => *view,
        LayoutAction::AppGrid {} => IslandView::Launcher,
        LayoutAction::Settings {} => IslandView::Settings,
        LayoutAction::Volume {} => IslandView::Mixer,
        LayoutAction::NowPlaying {}
        | LayoutAction::PlayPause {}
        | LayoutAction::NextTrack {}
        | LayoutAction::PreviousTrack {} => IslandView::Music,
        LayoutAction::Timer {} => IslandView::Timer,
        _ => IslandView::Launcher,
    }
}

pub fn action_icon(action: &LayoutAction) -> &'static str {
    match action {
        LayoutAction::PlayPause {} => "play",
        LayoutAction::NextTrack {} => "next",
        LayoutAction::PreviousTrack {} => "prev",
        LayoutAction::ToggleDnd {} => "moon",
        LayoutAction::MicMute {} => "mic",
        LayoutAction::CyclePowerProfile {} => "power",
        LayoutAction::KeepAwake {} => "coffee",
        LayoutAction::Screenshot {} => "camera",
        LayoutAction::PickColour {} => "picker",
        LayoutAction::CommandPalette {} => "spark",
        LayoutAction::ToggleAutoclicker {} => "cursor",
        LayoutAction::ToggleGameMode {} => "gamepad",
        LayoutAction::Collapse {} => "minimize",
        LayoutAction::LaunchDesktop { .. } => "spark",
        _ => view_icon(layout_action_view(action)),
    }
}

pub fn action_label(action: &LayoutAction) -> &'static str {
    match action {
        LayoutAction::PlayPause {} => "Play / pause",
        LayoutAction::NextTrack {} => "Next track",
        LayoutAction::PreviousTrack {} => "Previous track",
        LayoutAction::ToggleDnd {} => "Do Not Disturb",
        LayoutAction::MicMute {} => "Mute microphone",
        LayoutAction::CyclePowerProfile {} => "Cycle power profile",
        LayoutAction::KeepAwake {} => "Caffeine",
        LayoutAction::Screenshot {} => "Screenshot",
        LayoutAction::PickColour {} => "Colour picker",
        LayoutAction::CommandPalette {} => "Command palette",
        LayoutAction::ToggleAutoclicker {} => "Start / stop autoclicker",
        LayoutAction::ToggleGameMode {} => "Game mode",
        LayoutAction::Collapse {} => "Minimize island",
        LayoutAction::LaunchDesktop { .. } => "Launch desktop app",
        _ => view_label(layout_action_view(action)),
    }
}

pub fn quick_active(action: &LayoutAction, state: &IslandState, live: &LiveQuickFlags) -> bool {
    match action {
        LayoutAction::ToggleAutoclicker {} => live.clicking,
        LayoutAction::ToggleDnd {} => state.dnd,
        LayoutAction::ToggleGameMode {} => state.game_mode,
        LayoutAction::MicMute {} => live.mic_muted == Some(true),
        LayoutAction::KeepAwake {} => live.awake == Some(true),
        LayoutAction::PlayPause {} => live.playing,
        _ => false,
    }
}

pub fn side_back_for(
    action: &LayoutAction,
    current_view: IslandView,
    back_view: Option<IslandView>,
) -> Option<IslandView> {
    let back = back_view?;
    if back == current_view || is_quick_action(action) {
        return None;
    }
    (layout_action_view(action) == current_view).then_some(back)
}

pub fn visible_layout(layout: &LayoutModel, enabled_views: &[IslandView]) -> LayoutModel {
    let buttons = layout
        .buttons
        .iter()
        .filter(|b| {
            if is_quick_action(&b.action) {
                return true;
            }
            let view = layout_action_view(&b.action);
            matches!(
                view,
                IslandView::Launcher | IslandView::Terminal | IslandView::Settings
            ) || enabled_views.contains(&view)
        })
        .cloned()
        .collect();
    LayoutModel {
        version: layout.version,
        preset: layout.preset,
        button_diameter: layout.button_diameter,
        gap: layout.gap,
        buttons,
    }
}

pub fn visible_views(settings: &Settings) -> Vec<IslandView> {
    let base = [
        IslandView::Terminal,
        IslandView::Monitor,
        IslandView::Ai,
        IslandView::Settings,
    ];
    base.into_iter()
        .filter(|id| {
            if matches!(id, IslandView::Terminal | IslandView::Settings) {
                return true;
            }
            if *id == IslandView::Monitor && !settings.hardware_monitor {
                return false;
            }
            let wire = view_wire_name(*id);
            settings
                .module_registry
                .modules()
                .iter()
                .find(|m| {
                    serde_json::to_value(&m.id)
                        .ok()
                        .as_ref()
                        .and_then(|v| v.as_str())
                        == Some(wire)
                })
                .is_none_or(|m| m.enabled)
        })
        .collect()
}
