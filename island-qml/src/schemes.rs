//! Colour scheme presets matching `island-tauri/ui/island/tokens/schemes.ts`.
include!(concat!(env!("OUT_DIR"), "/icon_glyphs_generated.rs"));

use crate::core::contract::{frontend::Appearance, palette::Palette, settings::Settings};
use serde::Serialize;
use std::collections::HashMap;
use std::sync::OnceLock;

static GLYPH_PATHS: OnceLock<HashMap<String, String>> = OnceLock::new();
static ACTIVE_GLYPH_PATHS: OnceLock<HashMap<String, String>> = OnceLock::new();

fn build_glyph_lookup(raw: &str) -> HashMap<String, String> {
    let Ok(serde_json::Value::Object(map)) = serde_json::from_str::<serde_json::Value>(raw) else {
        return HashMap::new();
    };
    map.into_iter()
        .map(|(k, v)| {
            (
                k,
                serde_json::to_string(&v).unwrap_or_else(|_| "[]".to_owned()),
            )
        })
        .collect()
}

pub fn glyph_paths_json(name: &str, active: bool) -> &'static str {
    let base = GLYPH_PATHS.get_or_init(|| build_glyph_lookup(ICON_GLYPHS_JSON));
    if active {
        let act = ACTIVE_GLYPH_PATHS.get_or_init(|| build_glyph_lookup(ACTIVE_ICON_GLYPHS_JSON));
        if let Some(found) = act.get(name) {
            return found.as_str();
        }
    }
    if let Some(found) = base.get(name) {
        return found.as_str();
    }
    base.get("spark").map(String::as_str).unwrap_or("[]")
}

pub fn scheme_ansi16_json(scheme_id: &str) -> String {
    let Some(s) = SCHEMES.iter().find(|s| s.wire_id == scheme_id) else {
        return "[]".to_owned();
    };
    match s.ansi16 {
        Some(arr) => serde_json::to_string(&arr).unwrap_or_else(|_| "[]".to_owned()),
        None => "[]".to_owned(),
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SchemeRoles {
    pub background: String,
    pub surface: String,
    pub border: String,
    pub dim: String,
    pub text: String,
    pub primary: String,
    pub accent: String,
    pub error: String,
}

impl SchemeRoles {
    pub fn from_palette(p: &Palette) -> Self {
        Self {
            background: p.background.clone(),
            surface: p.surface.clone(),
            border: p.border.clone(),
            dim: p.dim.clone(),
            text: p.text.clone(),
            primary: p.primary.clone(),
            accent: p.accent.clone(),
            error: p.error.clone(),
        }
    }

    pub fn to_palette(&self, name: &str) -> Palette {
        Palette {
            name: name.to_owned(),
            background: self.background.clone(),
            accent: self.accent.clone(),
            text: self.text.clone(),
            primary: self.primary.clone(),
            dim: self.dim.clone(),
            border: self.border.clone(),
            surface: self.surface.clone(),
            error: self.error.clone(),
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct StaticScheme {
    pub id: Appearance,
    pub wire_id: &'static str,
    pub family: &'static str,
    pub name: &'static str,
    pub note: &'static str,
    pub dots: [&'static str; 3],
    pub palette: Option<StaticRoles>,
    pub ansi16: Option<[&'static str; 16]>,
}

#[derive(Debug, Clone, Copy)]
pub struct StaticRoles {
    pub background: &'static str,
    pub surface: &'static str,
    pub border: &'static str,
    pub dim: &'static str,
    pub text: &'static str,
    pub primary: &'static str,
    pub accent: &'static str,
    pub error: &'static str,
}

impl StaticRoles {
    pub fn to_owned_roles(self) -> SchemeRoles {
        SchemeRoles {
            background: self.background.to_owned(),
            surface: self.surface.to_owned(),
            border: self.border.to_owned(),
            dim: self.dim.to_owned(),
            text: self.text.to_owned(),
            primary: self.primary.to_owned(),
            accent: self.accent.to_owned(),
            error: self.error.to_owned(),
        }
    }
}

#[allow(clippy::too_many_arguments)]
const fn roles(
    background: &'static str,
    surface: &'static str,
    border: &'static str,
    dim: &'static str,
    text: &'static str,
    primary: &'static str,
    accent: &'static str,
    error: &'static str,
) -> StaticRoles {
    StaticRoles {
        background,
        surface,
        border,
        dim,
        text,
        primary,
        accent,
        error,
    }
}

pub const GREEN: StaticRoles = roles(
    "#080d0a", "#121c15", "#3d6243", "#8a9c8d", "#d8e2d7", "#e7eee4", "#80ff36", "#ff7272",
);
pub const NEUTRAL: StaticRoles = roles(
    "#000000", "#111111", "#303034", "#a0a0a5", "#eeeeef", "#ffffff", "#479dff", "#ff8b8b",
);

pub const SCHEMES: &[StaticScheme] = &[
    StaticScheme {
        id: Appearance::Skin,
        wire_id: "skin",
        family: "skin",
        name: "Hermes skin",
        note: "follows your Hermes skin",
        dots: ["#222222", "#dddddd", "#dddddd"],
        palette: None,
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Green,
        wire_id: "green",
        family: "monolith",
        name: "Green",
        note: "accent #80ff36 · gauss green",
        dots: ["#1c3a20", "#80ff36", "#d8e2d7"],
        palette: Some(GREEN),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Neutral,
        wire_id: "neutral",
        family: "monolith",
        name: "Neutral black",
        note: "accent #479dff",
        dots: ["#1c1c1e", "#479dff", "#ffffff"],
        palette: Some(NEUTRAL),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Ocean,
        wire_id: "ocean",
        family: "monolith",
        name: "Ocean",
        note: "accent #4aa8ff · deep navy",
        dots: ["#123a6b", "#2f86ff", "#d8ecff"],
        palette: Some(roles(
            "#050d18", "#0c1a2c", "#1b3150", "#8299b4", "#e3eefb", "#bfe0ff", "#4aa8ff", "#ff8b8b",
        )),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Dune,
        wire_id: "dune",
        family: "monolith",
        name: "Dune",
        note: "accent #f0a24a · warm sand",
        dots: ["#6b3410", "#f0883e", "#ffe2b8"],
        palette: Some(roles(
            "#120b06", "#20150c", "#3a2817", "#b09678", "#f6e8d6", "#ffd7a3", "#f0a24a", "#ff8b8b",
        )),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Dusk,
        wire_id: "dusk",
        family: "monolith",
        name: "Dusk",
        note: "accent #a77bff · violet hour",
        dots: ["#3a1f7a", "#b06bff", "#efe4ff"],
        palette: Some(roles(
            "#0c0918", "#18122c", "#2d2450", "#a097bd", "#eee8ff", "#dcc8ff", "#a77bff", "#ff8b8b",
        )),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Silk,
        wire_id: "silk",
        family: "monolith",
        name: "Silk",
        note: "monochrome · soft white",
        dots: ["#2a2a2d", "#9a9aa0", "#ffffff"],
        palette: Some(roles(
            "#0b0b0c", "#171719", "#2b2b2f", "#9a9aa0", "#f2f2f3", "#ffffff", "#e9e9ec", "#ff8b8b",
        )),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Aurora,
        wire_id: "aurora",
        family: "monolith",
        name: "Aurora",
        note: "accent #3ddc97 · polar green",
        dots: ["#0b4a39", "#22c98a", "#c6ffe6"],
        palette: Some(roles(
            "#03110d", "#0a2019", "#153d31", "#84b2a0", "#e1f7ee", "#a8f5d2", "#3ddc97", "#ff8b8b",
        )),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Ember,
        wire_id: "ember",
        family: "monolith",
        name: "Ember",
        note: "accent #ff6a3d · glowing coal",
        dots: ["#5a1408", "#ff5a2e", "#ffd2bf"],
        palette: Some(roles(
            "#130605", "#21100c", "#3d1d16", "#b58f86", "#f9e6e1", "#ffc9b8", "#ff6a3d", "#ff8b8b",
        )),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Rose,
        wire_id: "rose",
        family: "monolith",
        name: "Rose",
        note: "accent #ff6fa8 · night bloom",
        dots: ["#5c1037", "#ff4f97", "#ffd6e8"],
        palette: Some(roles(
            "#13060d", "#221019", "#3f1d30", "#b98fa6", "#fbe6f0", "#ffcde2", "#ff6fa8", "#ff8b8b",
        )),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Glacier,
        wire_id: "glacier",
        family: "monolith",
        name: "Glacier",
        note: "accent #7fd8f0 · ice blue",
        dots: ["#164356", "#56c6e6", "#e6faff"],
        palette: Some(roles(
            "#061015", "#0d1d25", "#1b3643", "#88a9b5", "#e4f4f8", "#c2f0fb", "#7fd8f0", "#ff8b8b",
        )),
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Custom,
        wire_id: "custom",
        family: "custom",
        name: "Custom",
        note: "your own colours",
        dots: ["#2a2a2d", "#9a9aa0", "#ffffff"],
        palette: None,
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::Album,
        wire_id: "album",
        family: "album",
        name: "Album",
        note: "from the playing artwork",
        dots: ["#222222", "#dddddd", "#dddddd"],
        palette: None,
        ansi16: None,
    },
    StaticScheme {
        id: Appearance::CatppuccinMocha,
        wire_id: "catppuccin-mocha",
        family: "catppuccin",
        name: "Mocha",
        note: "accent #cba6f7 · mauve",
        dots: ["#313244", "#cba6f7", "#cdd6f4"],
        palette: Some(roles(
            "#1e1e2e", "#313244", "#45475a", "#a6adc8", "#cdd6f4", "#b4befe", "#cba6f7", "#f38ba8",
        )),
        ansi16: Some([
            "#45475a", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#f5c2e7", "#94e2d5", "#a6adc8",
            "#585b70", "#f37799", "#89d88b", "#ebd391", "#74a8fc", "#f2aede", "#6bd7ca", "#bac2de",
        ]),
    },
    StaticScheme {
        id: Appearance::CatppuccinMacchiato,
        wire_id: "catppuccin-macchiato",
        family: "catppuccin",
        name: "Macchiato",
        note: "accent #c6a0f6 · mauve",
        dots: ["#363a4f", "#c6a0f6", "#cad3f5"],
        palette: Some(roles(
            "#24273a", "#363a4f", "#494d64", "#a5adcb", "#cad3f5", "#b7bdf8", "#c6a0f6", "#ed8796",
        )),
        ansi16: Some([
            "#494d64", "#ed8796", "#a6da95", "#eed49f", "#8aadf4", "#f5bde6", "#8bd5ca", "#a5adcb",
            "#5b6078", "#ec7486", "#8ccf7f", "#e1c682", "#78a1f6", "#f2a9dd", "#63cbc0", "#b8c0e0",
        ]),
    },
    StaticScheme {
        id: Appearance::CatppuccinFrappe,
        wire_id: "catppuccin-frappe",
        family: "catppuccin",
        name: "Frappé",
        note: "accent #ca9ee6 · mauve",
        dots: ["#414559", "#ca9ee6", "#c6d0f5"],
        palette: Some(roles(
            "#303446", "#414559", "#51576d", "#a5adce", "#c6d0f5", "#babbf1", "#ca9ee6", "#e78284",
        )),
        ansi16: Some([
            "#51576d", "#e78284", "#a6d189", "#e5c890", "#8caaee", "#f4b8e4", "#81c8be", "#a5adce",
            "#626880", "#e67172", "#8ec772", "#d9ba73", "#7b9ef0", "#f2a4db", "#5abfb5", "#b5bfe2",
        ]),
    },
    StaticScheme {
        id: Appearance::CatppuccinLatte,
        wire_id: "catppuccin-latte",
        family: "catppuccin",
        name: "Latte",
        note: "accent #8839ef · mauve · light",
        dots: ["#ccd0da", "#8839ef", "#4c4f69"],
        palette: Some(roles(
            "#eff1f5", "#ccd0da", "#bcc0cc", "#6c6f85", "#4c4f69", "#1e66f5", "#8839ef", "#d20f39",
        )),
        ansi16: Some([
            "#5c5f77", "#d20f39", "#40a02b", "#df8e1d", "#1e66f5", "#ea76cb", "#179299", "#acb0be",
            "#6c6f85", "#de293e", "#49af3d", "#eea02d", "#456eff", "#fe85d8", "#2d9fa8", "#bcc0cc",
        ]),
    },
    StaticScheme {
        id: Appearance::Dracula,
        wire_id: "dracula",
        family: "dracula",
        name: "Dracula",
        note: "accent #bd93f9 · purple",
        dots: ["#21222c", "#bd93f9", "#f8f8f2"],
        palette: Some(roles(
            "#282a36", "#21222c", "#44475a", "#6272a4", "#f8f8f2", "#ff79c6", "#bd93f9", "#ff5555",
        )),
        ansi16: Some([
            "#21222c", "#ff5555", "#50fa7b", "#f1fa8c", "#bd93f9", "#ff79c6", "#8be9fd", "#f8f8f2",
            "#6272a4", "#ff6e6e", "#69ff94", "#ffffa5", "#d6acff", "#ff92df", "#a4ffff", "#ffffff",
        ]),
    },
    StaticScheme {
        id: Appearance::Nord,
        wire_id: "nord",
        family: "nord",
        name: "Nord",
        note: "accent #88c0d0 · frost",
        dots: ["#3b4252", "#88c0d0", "#d8dee9"],
        palette: Some(roles(
            "#2e3440", "#3b4252", "#4c566a", "#a5abb6", "#d8dee9", "#eceff4", "#88c0d0", "#bf616a",
        )),
        ansi16: Some([
            "#3b4252", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#88c0d0", "#e5e9f0",
            "#4c566a", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#8fbcbb", "#eceff4",
        ]),
    },
    StaticScheme {
        id: Appearance::GruvboxDark,
        wire_id: "gruvbox-dark",
        family: "gruvbox",
        name: "Dark",
        note: "accent #fabd2f · yellow",
        dots: ["#3c3836", "#fabd2f", "#ebdbb2"],
        palette: Some(roles(
            "#282828", "#3c3836", "#504945", "#a89984", "#ebdbb2", "#fbf1c7", "#fabd2f", "#fb4934",
        )),
        ansi16: Some([
            "#282828", "#cc241d", "#98971a", "#d79921", "#458588", "#b16286", "#689d6a", "#a89984",
            "#928374", "#fb4934", "#b8bb26", "#fabd2f", "#83a598", "#d3869b", "#8ec07c", "#ebdbb2",
        ]),
    },
    StaticScheme {
        id: Appearance::GruvboxLight,
        wire_id: "gruvbox-light",
        family: "gruvbox",
        name: "Light",
        note: "accent #b57614 · yellow · light",
        dots: ["#ebdbb2", "#b57614", "#3c3836"],
        palette: Some(roles(
            "#fbf1c7", "#ebdbb2", "#d5c4a1", "#7c6f64", "#3c3836", "#282828", "#b57614", "#9d0006",
        )),
        ansi16: Some([
            "#fbf1c7", "#cc241d", "#98971a", "#d79921", "#458588", "#b16286", "#689d6a", "#7c6f64",
            "#928374", "#9d0006", "#79740e", "#b57614", "#076678", "#8f3f71", "#427b58", "#3c3836",
        ]),
    },
    StaticScheme {
        id: Appearance::TokyoNight,
        wire_id: "tokyo-night",
        family: "tokyonight",
        name: "Night",
        note: "accent #7aa2f7 · blue",
        dots: ["#292e42", "#7aa2f7", "#c0caf5"],
        palette: Some(roles(
            "#1a1b26", "#292e42", "#3b4261", "#737aa2", "#c0caf5", "#7dcfff", "#7aa2f7", "#f7768e",
        )),
        ansi16: Some([
            "#15161e", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#a9b1d6",
            "#414868", "#ff899d", "#9fe044", "#faba4a", "#8db0ff", "#c7a9ff", "#a4daff", "#c0caf5",
        ]),
    },
    StaticScheme {
        id: Appearance::TokyoStorm,
        wire_id: "tokyo-storm",
        family: "tokyonight",
        name: "Storm",
        note: "accent #7aa2f7 · blue",
        dots: ["#292e42", "#7aa2f7", "#c0caf5"],
        palette: Some(roles(
            "#24283b", "#292e42", "#3b4261", "#737aa2", "#c0caf5", "#7dcfff", "#7aa2f7", "#f7768e",
        )),
        ansi16: Some([
            "#1d202f", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#a9b1d6",
            "#414868", "#ff899d", "#9fe044", "#faba4a", "#8db0ff", "#c7a9ff", "#a4daff", "#c0caf5",
        ]),
    },
    StaticScheme {
        id: Appearance::RosePine,
        wire_id: "rose-pine",
        family: "rosepine",
        name: "Main",
        note: "accent #ebbcba · rose",
        dots: ["#1f1d2e", "#ebbcba", "#e0def4"],
        palette: Some(roles(
            "#191724", "#1f1d2e", "#403d52", "#908caa", "#e0def4", "#c4a7e7", "#ebbcba", "#eb6f92",
        )),
        ansi16: Some([
            "#26233a", "#eb6f92", "#31748f", "#f6c177", "#9ccfd8", "#c4a7e7", "#ebbcba", "#e0def4",
            "#6e6a86", "#eb6f92", "#31748f", "#f6c177", "#9ccfd8", "#c4a7e7", "#ebbcba", "#e0def4",
        ]),
    },
    StaticScheme {
        id: Appearance::RosePineMoon,
        wire_id: "rose-pine-moon",
        family: "rosepine",
        name: "Moon",
        note: "accent #ea9a97 · rose",
        dots: ["#2a273f", "#ea9a97", "#e0def4"],
        palette: Some(roles(
            "#232136", "#2a273f", "#44415a", "#908caa", "#e0def4", "#c4a7e7", "#ea9a97", "#eb6f92",
        )),
        ansi16: Some([
            "#393552", "#eb6f92", "#3e8fb0", "#f6c177", "#9ccfd8", "#c4a7e7", "#ea9a97", "#e0def4",
            "#6e6a86", "#eb6f92", "#3e8fb0", "#f6c177", "#9ccfd8", "#c4a7e7", "#ea9a97", "#e0def4",
        ]),
    },
    StaticScheme {
        id: Appearance::RosePineDawn,
        wire_id: "rose-pine-dawn",
        family: "rosepine",
        name: "Dawn",
        note: "accent #b4637a · love · light",
        dots: ["#f2e9e1", "#b4637a", "#464261"],
        palette: Some(roles(
            "#faf4ed", "#f2e9e1", "#cecacd", "#797593", "#464261", "#286983", "#b4637a", "#b4637a",
        )),
        ansi16: Some([
            "#f2e9e1", "#b4637a", "#286983", "#ea9d34", "#56949f", "#907aa9", "#d7827e", "#575279",
            "#9893a5", "#b4637a", "#286983", "#ea9d34", "#56949f", "#907aa9", "#d7827e", "#575279",
        ]),
    },
    StaticScheme {
        id: Appearance::OneDark,
        wire_id: "one-dark",
        family: "onedark",
        name: "One Dark",
        note: "accent #61afef · blue",
        dots: ["#2c323c", "#61afef", "#abb2bf"],
        palette: Some(roles(
            "#282c34", "#2c323c", "#3e4452", "#828997", "#abb2bf", "#c678dd", "#61afef", "#e06c75",
        )),
        ansi16: Some([
            "#282c34", "#e06c75", "#98c379", "#e5c07b", "#61afef", "#c678dd", "#56b6c2", "#abb2bf",
            "#3e4452", "#be5046", "#98c379", "#d19a66", "#61afef", "#c678dd", "#56b6c2", "#5c6370",
        ]),
    },
    StaticScheme {
        id: Appearance::SolarizedDark,
        wire_id: "solarized-dark",
        family: "solarized",
        name: "Dark",
        note: "accent #268bd2 · blue",
        dots: ["#073642", "#268bd2", "#93a1a1"],
        palette: Some(roles(
            "#002b36", "#073642", "#586e75", "#839496", "#93a1a1", "#eee8d5", "#268bd2", "#dc322f",
        )),
        ansi16: Some([
            "#073642", "#dc322f", "#859900", "#b58900", "#268bd2", "#d33682", "#2aa198", "#eee8d5",
            "#002b36", "#cb4b16", "#586e75", "#657b83", "#839496", "#6c71c4", "#93a1a1", "#fdf6e3",
        ]),
    },
    StaticScheme {
        id: Appearance::SolarizedLight,
        wire_id: "solarized-light",
        family: "solarized",
        name: "Light",
        note: "accent #268bd2 · blue · light",
        dots: ["#eee8d5", "#268bd2", "#073642"],
        palette: Some(roles(
            "#fdf6e3", "#eee8d5", "#93a1a1", "#586e75", "#073642", "#002b36", "#268bd2", "#dc322f",
        )),
        ansi16: Some([
            "#073642", "#dc322f", "#859900", "#b58900", "#268bd2", "#d33682", "#2aa198", "#eee8d5",
            "#002b36", "#cb4b16", "#586e75", "#657b83", "#839496", "#6c71c4", "#93a1a1", "#fdf6e3",
        ]),
    },
];

pub fn scheme_by_id(id: Appearance) -> &'static StaticScheme {
    SCHEMES.iter().find(|s| s.id == id).unwrap_or(&SCHEMES[0])
}

fn is_hex(s: &str) -> bool {
    s.len() == 7 && s.starts_with('#') && s[1..].bytes().all(|b| b.is_ascii_hexdigit())
}

fn parse_rgb(hex: &str) -> [u8; 3] {
    if !is_hex(hex) {
        return [0, 0, 0];
    }
    let r = u8::from_str_radix(&hex[1..3], 16).unwrap_or(0);
    let g = u8::from_str_radix(&hex[3..5], 16).unwrap_or(0);
    let b = u8::from_str_radix(&hex[5..7], 16).unwrap_or(0);
    [r, g, b]
}

/// sRGB mix matching `mixHex(a, b, amount)` in `schemes.ts`.
pub fn mix_hex(a: &str, b: &str, amount: f64) -> String {
    let x = parse_rgb(a);
    let y = parse_rgb(b);
    let mix = |u: u8, v: u8| -> u8 {
        (f64::from(u) + (f64::from(v) - f64::from(u)) * amount)
            .round()
            .clamp(0.0, 255.0) as u8
    };
    format!(
        "#{:02x}{:02x}{:02x}",
        mix(x[0], y[0]),
        mix(x[1], y[1]),
        mix(x[2], y[2])
    )
}

pub fn luma(hex: &str) -> f64 {
    let [r, g, b] = parse_rgb(hex);
    (0.2126 * f64::from(r) + 0.7152 * f64::from(g) + 0.0722 * f64::from(b)) / 255.0
}

pub fn is_light_hex(hex: &str) -> bool {
    is_hex(hex) && luma(hex) > 0.55
}

fn relative_luminance(hex: &str) -> f64 {
    let [r, g, b] = parse_rgb(hex).map(|value| {
        let s = f64::from(value) / 255.0;
        if s <= 0.04045 {
            s / 12.92
        } else {
            ((s + 0.055) / 1.055).powf(2.4)
        }
    });
    0.2126 * r + 0.7152 * g + 0.0722 * b
}

/// Limit light glass over the worst-case backdrop (black). `light-tone.css`
/// uses scheme ink at up to 12% for ordinary/selected fills and black at 64%
/// for hint text. Allow both that hint and the scheme's main text to remain
/// legible on the resulting fill, with a little headroom for RGB rounding.
/// A custom palette with insufficient contrast even when opaque gets no cut.
pub fn light_glass_strength(bg: &str, text: &str, requested: f64) -> f64 {
    let mut lo = 0.0;
    let mut hi = requested.min(0.32);
    let text_luma = relative_luminance(text);
    for _ in 0..12 {
        let cut = (lo + hi) * 0.5;
        let body = mix_hex(bg, "#000000", cut);
        let fill = mix_hex(&body, text, 0.12);
        let fill_luma = relative_luminance(&fill);
        let hint_luma = relative_luminance(&mix_hex(&fill, "#000000", 0.64));
        if (fill_luma + 0.05) >= 4.6 * (text_luma.max(hint_luma) + 0.05) {
            lo = cut;
        } else {
            hi = cut;
        }
    }
    lo
}

pub fn custom_palette(accent: &str, background: &str, text: &str) -> SchemeRoles {
    let pick = |v: &str, fallback: &str| {
        if is_hex(v) {
            v.to_ascii_lowercase()
        } else {
            fallback.to_owned()
        }
    };
    let bg = pick(background, GREEN.background);
    let ac = pick(accent, GREEN.accent);
    let light = luma(&bg) > 0.55;
    let tx = pick(
        text,
        &if light {
            mix_hex("#16181a", &ac, 0.06)
        } else if bg == GREEN.background && ac == GREEN.accent {
            GREEN.text.to_owned()
        } else {
            mix_hex("#eceef1", &ac, 0.06)
        },
    );
    SchemeRoles {
        surface: mix_hex(
            &mix_hex(&bg, &tx, if light { 0.05 } else { 0.065 }),
            &ac,
            0.035,
        ),
        border: mix_hex(&mix_hex(&bg, &tx, 0.16), &ac, 0.14),
        dim: mix_hex(&tx, &bg, 0.38),
        primary: mix_hex(&tx, if light { "#000000" } else { "#ffffff" }, 0.35),
        error: if light { "#c62828" } else { "#ff7272" }.to_owned(),
        background: bg,
        text: tx,
        accent: ac,
    }
}

pub fn scheme_palette(id: Appearance, settings: &Settings) -> Option<SchemeRoles> {
    if id == Appearance::Custom {
        return Some(custom_palette(
            &settings.custom_accent,
            &settings.custom_background,
            &settings.custom_text,
        ));
    }
    scheme_by_id(id).palette.map(StaticRoles::to_owned_roles)
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedTheme {
    pub id: Appearance,
    pub wire_id: String,
    pub is_light: bool,
    pub scheme_roles: Option<SchemeRoles>,
    pub effective: SchemeRoles,
    pub raised: String,
    pub notch_text: String,
    pub island_border: String,
    pub ansi16: Option<Vec<String>>,
}

pub fn resolve_theme(
    id: Appearance,
    settings: &Settings,
    skin_palette: &Palette,
    album_roles: Option<&SchemeRoles>,
) -> ResolvedTheme {
    let scheme = scheme_by_id(id);
    let scheme_roles = match id {
        Appearance::Album => album_roles.cloned(),
        _ => scheme_palette(id, settings),
    };
    let mut effective = scheme_roles
        .clone()
        .unwrap_or_else(|| SchemeRoles::from_palette(skin_palette));
    let notch_text = effective.text.clone();
    if is_hex(&settings.background) {
        effective.background = settings.background.clone();
    }
    if is_hex(&settings.accent) {
        effective.accent = settings.accent.clone();
    }
    let is_light = is_light_hex(&effective.background);
    let raised = mix_hex(&effective.surface, &effective.text, 0.04);
    let island_border = if settings.border_enabled {
        if is_hex(&settings.border_color) {
            settings.border_color.clone()
        } else {
            effective.border.clone()
        }
    } else {
        "transparent".to_owned()
    };
    ResolvedTheme {
        id,
        wire_id: scheme.wire_id.to_owned(),
        is_light,
        scheme_roles,
        effective,
        raised,
        notch_text,
        island_border,
        ansi16: scheme
            .ansi16
            .map(|arr| arr.iter().map(|s| (*s).to_owned()).collect()),
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct SchemeCatalogItem {
    id: &'static str,
    label: &'static str,
    family: &'static str,
    group: &'static str,
    note: &'static str,
    dots: [&'static str; 3],
    light: bool,
    background: &'static str,
    accent: &'static str,
    text: &'static str,
    surface: &'static str,
    border: &'static str,
    ansi16: Option<[&'static str; 16]>,
}

pub fn schemes_catalog_json() -> String {
    let community = [
        "catppuccin",
        "dracula",
        "nord",
        "gruvbox",
        "tokyonight",
        "rosepine",
        "onedark",
        "solarized",
    ];
    let items: Vec<SchemeCatalogItem> = SCHEMES
        .iter()
        .map(|s| {
            let (bg, ac, tx, sf, bd) = match s.palette {
                Some(p) => (p.background, p.accent, p.text, p.surface, p.border),
                None => ("#111111", "#dddddd", "#dddddd", "#222222", "#444444"),
            };
            SchemeCatalogItem {
                id: s.wire_id,
                label: s.name,
                family: s.family,
                group: if community.contains(&s.family) {
                    "community"
                } else {
                    "monolith"
                },
                note: s.note,
                dots: s.dots,
                light: is_light_hex(bg),
                background: bg,
                accent: ac,
                text: tx,
                surface: sf,
                border: bd,
                ansi16: s.ansi16,
            }
        })
        .collect();
    serde_json::to_string(&items).unwrap_or_else(|_| "[]".into())
}

#[cfg(test)]
#[allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::field_reassign_with_default
)]
mod tests {
    use super::*;

    #[test]
    fn all_29_schemes_match_schemes_ts_ids_and_light_tone() {
        assert_eq!(SCHEMES.len(), 29);
        for s in SCHEMES {
            let serialized = serde_json::to_string(&s.id).unwrap();
            assert_eq!(serialized, format!("\"{}\"", s.wire_id));
            if let Some(p) = s.palette {
                for c in [
                    p.background,
                    p.surface,
                    p.border,
                    p.dim,
                    p.text,
                    p.primary,
                    p.accent,
                    p.error,
                ] {
                    assert!(is_hex(c), "invalid hex {c} in {}", s.wire_id);
                }
            }
        }
        assert!(is_light_hex(
            scheme_by_id(Appearance::CatppuccinLatte)
                .palette
                .unwrap()
                .background
        ));
        assert!(is_light_hex(
            scheme_by_id(Appearance::GruvboxLight)
                .palette
                .unwrap()
                .background
        ));
        assert!(is_light_hex(
            scheme_by_id(Appearance::RosePineDawn)
                .palette
                .unwrap()
                .background
        ));
        assert!(is_light_hex(
            scheme_by_id(Appearance::SolarizedLight)
                .palette
                .unwrap()
                .background
        ));
        assert!(!is_light_hex(
            scheme_by_id(Appearance::Green).palette.unwrap().background
        ));
    }

    #[test]
    fn light_glass_keeps_body_and_hint_ink_readable_on_selected_fill() {
        for scheme in SCHEMES {
            let Some(roles) = scheme.palette.filter(|p| is_light_hex(p.background)) else {
                continue;
            };
            let cut = light_glass_strength(roles.background, roles.text, 0.55);
            assert!((0.0..=0.32).contains(&cut));
            assert!(cut > 0.0, "{} unnecessarily opaque", scheme.wire_id);
            let body = mix_hex(roles.background, "#000000", cut);
            let fill = mix_hex(&body, roles.text, 0.12);
            let light = relative_luminance(&fill) + 0.05;
            for ink in [roles.text.to_owned(), mix_hex(&fill, "#000000", 0.64)] {
                let ratio = light / (relative_luminance(&ink) + 0.05);
                assert!(ratio >= 4.5, "{}: {ratio}", scheme.wire_id);
            }
        }
        assert_eq!(light_glass_strength("#ffffff", "#000000", 0.0), 0.0);
        assert_eq!(light_glass_strength("#ffffff", "#cccccc", 0.55), 0.0);
    }

    #[test]
    fn custom_palette_and_overrides_match_island_tsx() {
        let def = custom_palette("", "", "");
        assert_eq!(def.background, GREEN.background);
        assert_eq!(def.accent, GREEN.accent);
        assert_eq!(def.text, GREEN.text);

        let light = custom_palette("#2255cc", "#f5f5f7", "");
        assert!(is_light_hex(&light.background));
        assert_eq!(light.error, "#c62828");

        let skin = Palette {
            name: "test".into(),
            background: "#111111".into(),
            accent: "#ff00ff".into(),
            text: "#eeeeee".into(),
            primary: "#ffffff".into(),
            dim: "#888888".into(),
            border: "#333333".into(),
            surface: "#222222".into(),
            error: "#ff4444".into(),
        };
        let mut settings = Settings::default();
        settings.accent = "#00ffaa".into();
        let resolved = resolve_theme(Appearance::Ocean, &settings, &skin, None);
        assert_eq!(resolved.effective.accent, "#00ffaa");
        assert_eq!(resolved.effective.background, "#050d18");
        assert_eq!(resolved.scheme_roles.unwrap().accent, "#4aa8ff");
    }
}
