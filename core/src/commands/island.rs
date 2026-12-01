use crate::{contract::system::ServiceCapabilities, error::IslandError};
use std::sync::Arc;

/// The boot snapshot fields that come from the optional subsystems.
pub struct OptionalParts {
    pub apps: crate::contract::apps::AppsSnapshot,
    pub capabilities: ServiceCapabilities,
    pub power: Option<crate::contract::system::PowerState>,
    pub weather: Option<crate::contract::system::WeatherState>,
    pub media: Option<crate::contract::system::NowPlaying>,
    pub media_rev: u32,
    pub lyrics: Option<crate::contract::system::LyricsChanged>,
    pub bluetooth: Vec<crate::contract::system::BtDevice>,
    pub bluetooth_rev: u32,
    pub notifications: Vec<crate::contract::notify::IslandNotification>,
}

/// Everything in the boot snapshot that comes from the optional subsystems. A missing one
/// reads `available: false` with `start-failed`, an empty list or `null`.
pub fn optional_parts(
    notifications: Option<(
        Arc<crate::integrations::notifications::hub::Hub>,
        Arc<crate::integrations::service_status::Reporter>,
    )>,
    clipboard: Option<&crate::integrations::clipboard::Clipboard>,
    system: Option<Arc<crate::integrations::system_services::SystemServices>>,
) -> Result<OptionalParts, IslandError> {
    use crate::services::degraded::start_failed;
    let clipboard_status = match clipboard {
        Some(clipboard) => clipboard.status()?,
        None => crate::contract::clipboard::ClipboardStatus {
            detail: crate::services::degraded::START_FAILED.into(),
            ..Default::default()
        },
    };
    let (monitor, notifications_status, items) = match &notifications {
        Some((hub, status)) => (
            hub.monitor.status(),
            status.get(),
            hub.list()?.into_iter().take(50).collect(),
        ),
        None => (
            Default::default(),
            start_failed("notifications"),
            Vec::new(),
        ),
    };
    let mut snapshot = OptionalParts {
        apps: Default::default(),
        capabilities: ServiceCapabilities {
            notifications: notifications.is_some(),
            notifications_status,
            can_invoke_actions: false,
            system_notification_mirror: monitor.available,
            notification_monitor: monitor,
            clipboard: clipboard_status.available,
            clipboard_status,
            power_status: start_failed("power"),
            weather_status: start_failed("weather"),
            bluetooth_status: start_failed("bluetooth"),
            media_status: start_failed("media"),
            lyrics_status: start_failed("lyrics"),
            equalizer_status: start_failed("equalizer"),
            ..ServiceCapabilities::phase2()
        },
        power: None,
        weather: None,
        media: None,
        media_rev: 0,
        lyrics: None,
        bluetooth: Vec::new(),
        bluetooth_rev: 0,
        notifications: items,
    };
    if let Some(system) = system {
        let caps = &mut snapshot.capabilities;
        let (power_status, weather_status, bluetooth_status) = (
            system.power.status(),
            system.weather.status(),
            system.bluetooth.status(),
        );
        let (media_status, lyrics_status, equalizer_status) = (
            system.media.status(),
            system.lyrics.status(),
            system.equalizer.status(),
        );
        caps.power = power_status.available;
        caps.power_status = power_status;
        caps.weather = weather_status.available;
        caps.weather_status = weather_status;
        caps.bluetooth = bluetooth_status.available;
        caps.bluetooth_status = bluetooth_status;
        caps.media = media_status.available;
        caps.media_status = media_status;
        caps.lyrics_status = lyrics_status;
        caps.equalizer_status = equalizer_status;
        let bluetooth = system.bluetooth.current();
        let media = system.media.current();
        snapshot.apps = system.apps.snapshot()?;
        snapshot.power = Some(system.power.current());
        snapshot.weather = Some(system.weather.current());
        snapshot.media = media.now_playing;
        snapshot.media_rev = media.rev;
        snapshot.lyrics = Some(system.lyrics.current());
        snapshot.bluetooth = bluetooth.devices;
        snapshot.bluetooth_rev = bluetooth.rev;
    }
    Ok(snapshot)
}
