// Theme singleton: the Rust backing struct, its Default, the album palette cache, and the
// theme property sync driven by host events.
use super::{qobject, INITIAL_SHELL_CONFIG, INSTALLED_HOST, THEME_THREAD};
use crate::core::commands::shared;
use crate::core::contract::frontend::{Appearance, VisualChanged};
use crate::core::contract::settings::{PageTransition, Settings};
use crate::host::QmlCommandHost;
use crate::schemes::{glyph_paths_json, resolve_theme, schemes_catalog_json};
use crate::shell::companion_notch_slot;
use cxx_qt::Threading;
use cxx_qt_lib::QString;
use std::pin::Pin;
use std::sync::Mutex;

pub struct ThemeRust {
    pub(super) scheme_id: QString,
    pub(super) scheme_label: QString,
    pub(super) is_light: bool,
    pub(super) background: QString,
    pub(super) surface: QString,
    pub(super) raised: QString,
    pub(super) border: QString,
    pub(super) dim: QString,
    pub(super) text: QString,
    pub(super) primary: QString,
    pub(super) accent: QString,
    pub(super) error: QString,
    pub(super) island_border: QString,
    pub(super) notch_text: QString,
    pub(super) v_fill: QString,
    pub(super) v_fill_hi: QString,
    pub(super) v_fill_soft: QString,
    pub(super) v_stroke: QString,
    pub(super) v_stroke_hi: QString,
    pub(super) v_hover: QString,
    pub(super) v_track: QString,
    pub(super) text_secondary: QString,
    pub(super) text_hint: QString,
    pub(super) font_family: QString,
    pub(super) mono_family: QString,
    pub(super) translucent: bool,
    pub(super) glass_strength: f64,
    pub(super) reduce_motion: bool,
    pub(super) hermes_theme_sync: bool,
    pub(super) animation_speed: f64,
    pub(super) page_transition: QString,
    pub(super) page_transition_speed: f64,
    pub(super) show_date: bool,
    pub(super) hour_format: QString,
    pub(super) panel_clock_color: QString,
    pub(super) notch_border_enabled: bool,
    pub(super) notch_border_color: QString,
    pub(super) notch_border_opacity: f64,
    pub(super) notch_border_width: f64,
    pub(super) companion_shift: f64,
    pub(super) schemes_json: QString,
    pub(super) glyphs_json: QString,
    pub(super) active_glyphs_json: QString,
}

impl Default for ThemeRust {
    fn default() -> Self {
        Self {
            scheme_id: QString::from("green"),
            scheme_label: QString::from("Green"),
            is_light: false,
            background: QString::from("#050a08"),
            surface: QString::from("#0a1410"),
            raised: QString::from("#101b16"),
            border: QString::from("#193026"),
            dim: QString::from("#507862"),
            text: QString::from("#dceee4"),
            primary: QString::from("#eef8f2"),
            accent: QString::from("#1ed48a"),
            error: QString::from("#ff5c5c"),
            island_border: QString::from("#193026"),
            notch_text: QString::from("#dceee4"),
            v_fill: QString::from("#10ffffff"),
            v_fill_hi: QString::from("#1fffffff"),
            v_fill_soft: QString::from("#0cffffff"),
            v_stroke: QString::from("#10ffffff"),
            v_stroke_hi: QString::from("#29ffffff"),
            v_hover: QString::from("#17ffffff"),
            v_track: QString::from("#24ffffff"),
            text_secondary: QString::from("#b8ffffff"),
            text_hint: QString::from("#a3ffffff"),
            font_family: QString::from("OpenRunde"),
            mono_family: QString::from("DejaVu Sans Mono"),
            translucent: true,
            glass_strength: 0.55,
            reduce_motion: false,
            hermes_theme_sync: false,
            animation_speed: 100.0,
            page_transition: QString::from("iris"),
            page_transition_speed: 100.0,
            show_date: true,
            hour_format: QString::from("h24"),
            panel_clock_color: QString::from("#dceee4"),
            notch_border_enabled: true,
            notch_border_color: QString::from("#1ed48a"),
            notch_border_opacity: 0.1,
            notch_border_width: 0.8,
            companion_shift: 0.0,
            schemes_json: QString::from(&schemes_catalog_json()),
            glyphs_json: QString::from(""),
            active_glyphs_json: QString::from(""),
        }
    }
}

static ALBUM_ROLES: Mutex<Option<crate::schemes::SchemeRoles>> = Mutex::new(None);

fn rgba_from_hex_alpha(hex: &str, alpha: f64) -> String {
    let trimmed = hex.trim().trim_start_matches('#');
    if trimmed.len() == 6 && trimmed.chars().all(|c| c.is_ascii_hexdigit()) {
        let a = (alpha.clamp(0.0, 1.0) * 255.0).round() as u8;
        format!("#{a:02x}{trimmed}")
    } else {
        hex.to_owned()
    }
}

pub(super) fn sync_theme_properties(
    mut theme: Pin<&mut qobject::Theme>,
    visual: &VisualChanged,
    settings: &Settings,
    native_output: &str,
) {
    let album = ALBUM_ROLES.lock().ok().and_then(|g| g.clone());
    let resolved = resolve_theme(visual.appearance, settings, &visual.palette, album.as_ref());
    let eff = &resolved.effective;
    let label = crate::schemes::scheme_by_id(visual.appearance).name;
    let glass = settings.translucent;

    theme
        .as_mut()
        .set_scheme_id(QString::from(&resolved.wire_id));
    theme.as_mut().set_scheme_label(QString::from(label));
    theme.as_mut().set_is_light(resolved.is_light);
    theme
        .as_mut()
        .set_background(QString::from(&eff.background));
    theme.as_mut().set_surface(QString::from(&eff.surface));
    theme.as_mut().set_raised(QString::from(&resolved.raised));
    theme.as_mut().set_border(QString::from(&eff.border));
    theme.as_mut().set_dim(QString::from(&eff.dim));
    theme.as_mut().set_text(QString::from(&eff.text));
    theme.as_mut().set_primary(QString::from(&eff.primary));
    theme.as_mut().set_accent(QString::from(&eff.accent));
    theme.as_mut().set_error(QString::from(&eff.error));
    theme
        .as_mut()
        .set_island_border(QString::from(&resolved.island_border));
    theme
        .as_mut()
        .set_notch_text(QString::from(&resolved.notch_text));

    let overlay = if resolved.is_light {
        eff.text.as_str()
    } else {
        "#ffffff"
    };
    let ink = if resolved.is_light {
        "#000000"
    } else {
        "#ffffff"
    };
    let v_fill_soft = rgba_from_hex_alpha(overlay, 0.045);
    let v_fill_solid = rgba_from_hex_alpha(overlay, 0.065);
    theme.as_mut().set_v_fill(QString::from(if glass {
        &v_fill_soft
    } else {
        &v_fill_solid
    }));
    theme
        .as_mut()
        .set_v_fill_hi(QString::from(&rgba_from_hex_alpha(overlay, 0.12)));
    theme.as_mut().set_v_fill_soft(QString::from(&v_fill_soft));
    theme
        .as_mut()
        .set_v_stroke(QString::from(&rgba_from_hex_alpha(
            overlay,
            if resolved.is_light { 0.09 } else { 0.065 },
        )));
    theme
        .as_mut()
        .set_v_stroke_hi(QString::from(&rgba_from_hex_alpha(
            overlay,
            if resolved.is_light { 0.18 } else { 0.16 },
        )));
    theme
        .as_mut()
        .set_v_hover(QString::from(&rgba_from_hex_alpha(overlay, 0.09)));
    theme
        .as_mut()
        .set_v_track(QString::from(&rgba_from_hex_alpha(
            overlay,
            if resolved.is_light { 0.16 } else { 0.14 },
        )));
    theme
        .as_mut()
        .set_text_secondary(QString::from(&rgba_from_hex_alpha(ink, 0.72)));
    theme
        .as_mut()
        .set_text_hint(QString::from(&rgba_from_hex_alpha(ink, 0.64)));

    let font_name = if settings.ui_font == crate::core::contract::settings::UiFont::System {
        "Noto Sans"
    } else {
        "OpenRunde"
    };
    theme.as_mut().set_font_family(QString::from(font_name));
    theme.as_mut().set_translucent(glass);
    let strength = (settings.glass_strength / 100.0).clamp(0.0, 1.0);
    theme.as_mut().set_glass_strength(if resolved.is_light {
        crate::schemes::light_glass_strength(&eff.background, &eff.text, strength)
    } else {
        strength
    });
    theme.as_mut().set_reduce_motion(settings.reduce_motion);
    theme
        .as_mut()
        .set_hermes_theme_sync(settings.hermes_theme_sync);
    theme.as_mut().set_animation_speed(settings.animation_speed);
    theme
        .as_mut()
        .set_page_transition_speed(settings.page_transition_speed);
    theme
        .as_mut()
        .set_page_transition(QString::from(match settings.page_transition {
            PageTransition::Iris => "iris",
            PageTransition::Push => "push",
            PageTransition::Slide => "slide",
            PageTransition::Fade => "fade",
            PageTransition::Zoom => "zoom",
            PageTransition::Wipe => "wipe",
            PageTransition::Bands => "bands",
            PageTransition::Stack => "stack",
            PageTransition::Flow => "flow",
            PageTransition::Chop => "chop",
            PageTransition::Subtle => "subtle",
            PageTransition::None => "none",
        }));
    theme.as_mut().set_show_date(settings.show_date);
    theme.as_mut().set_hour_format(QString::from(
        if settings.hour_format == crate::core::contract::settings::HourFormat::H12 {
            "h12"
        } else {
            "h24"
        },
    ));
    let clock_col = if settings.panel_clock_color.trim().is_empty() {
        eff.surface.as_str()
    } else {
        settings.panel_clock_color.as_str()
    };
    theme
        .as_mut()
        .set_panel_clock_color(QString::from(clock_col));
    theme
        .as_mut()
        .set_notch_border_enabled(settings.notch_border_enabled);
    let nbc = if settings.notch_border_color.trim().is_empty() {
        eff.accent.as_str()
    } else {
        settings.notch_border_color.as_str()
    };
    theme.as_mut().set_notch_border_color(QString::from(nbc));
    theme
        .as_mut()
        .set_notch_border_opacity(settings.notch_border_opacity);
    theme
        .as_mut()
        .set_notch_border_width(settings.notch_border_width);

    let companion_here = settings.companion_enabled
        && (settings.companion_monitor.is_empty() || settings.companion_monitor == native_output);
    let shift = if !native_output.is_empty() && companion_here {
        (companion_notch_slot(settings.companion_character) - 20.0).max(0.0)
    } else {
        0.0
    };
    theme.as_mut().set_companion_shift(shift);
    theme.as_mut().theme_synced();
}

impl cxx_qt::Initialize for qobject::Theme {
    fn initialize(self: Pin<&mut Self>) {
        if let Ok(mut slot) = THEME_THREAD.lock() {
            *slot = Some(self.qt_thread());
        }
        if let Some(host) = INSTALLED_HOST.get() {
            if let (Ok(vis), Ok(settings)) = (
                host.visual.snapshot(&host.services, None),
                host.services.settings.get(),
            ) {
                let out = INITIAL_SHELL_CONFIG
                    .lock()
                    .ok()
                    .and_then(|c| c.as_ref().map(|x| x.native_output.clone()))
                    .unwrap_or_default();
                sync_theme_properties(self, &vis, &settings, &out);
            }
        }
    }
}

impl qobject::Theme {
    pub fn set_album_seed(self: Pin<&mut Self>, seed: QString) {
        let seed = seed.to_string();
        let roles = (!seed.is_empty()).then(|| crate::views::album::album_palette(&seed));
        if let Ok(mut slot) = ALBUM_ROLES.lock() {
            if slot.as_ref().map(|r| (&r.background, &r.accent))
                == roles.as_ref().map(|r| (&r.background, &r.accent))
            {
                return;
            }
            *slot = roles;
        }
        let Some(host) = INSTALLED_HOST.get() else {
            return;
        };
        if let (Ok(vis), Ok(settings)) = (
            host.visual.snapshot(&host.services, None),
            host.services.settings.get(),
        ) {
            let out = INITIAL_SHELL_CONFIG
                .lock()
                .ok()
                .and_then(|c| c.as_ref().map(|x| x.native_output.clone()))
                .unwrap_or_default();
            sync_theme_properties(self, &vis, &settings, &out);
        }
    }

    pub fn select_scheme(self: Pin<&mut Self>, scheme_id: QString) {
        let Some(host) = INSTALLED_HOST.get().cloned() else {
            return;
        };
        let raw = scheme_id.to_string();
        let Ok(appearance) = serde_json::from_value::<Appearance>(serde_json::Value::String(raw))
        else {
            return;
        };
        let cmd_host = QmlCommandHost(host);
        crate::core::runtime::spawn(async move {
            if let Err(error) = shared::appearance_set(cmd_host, appearance).await {
                tracing::warn!(%error, "select_scheme failed");
            }
        });
    }

    pub fn glyph_paths_json(self: Pin<&mut Self>, name: QString, active: bool) -> QString {
        QString::from(glyph_paths_json(&name.to_string(), active))
    }
}
