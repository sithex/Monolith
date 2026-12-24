//! Lifetime of the QML front end's native KWin/Plasma services. The scripts, D-Bus
//! endpoints, policy, and notch drawing live in `monolith_core`.
use monolith_qml_island::{
    core::{
        contract::settings::Settings,
        integrations::{
            agents::TurnWatch,
            plasma::{
                companion::CompanionBus,
                gamemode::{self, Desired, Event, GameModeHost},
            },
        },
        runtime,
        state::machine::Intent,
    },
    host::AppHost,
};
use std::sync::Arc;
use tokio::{sync::watch, task::JoinHandle};

pub struct KWinServices {
    stop: watch::Sender<bool>,
    tasks: [JoinHandle<()>; 2],
}

impl KWinServices {
    pub fn start(host: Arc<AppHost>) -> Option<Self> {
        // Private GUI fixtures must never claim these desktop names or load scripts.
        // Opt-in seam for the private-compositor gates only: both variables must be set, and the
        // gate points the session bus at its own private daemon.
        let private_gate = host.test_instance
            && std::env::var("MONOLITH_PRIVATE_KWIN_SERVICES").as_deref() == Ok("1")
            && std::env::var("HERMES_ISLAND_TEST").as_deref() == Ok("1");
        if (host.test_instance && !private_gate) || !host.services.overlay {
            return None;
        }
        let initial = match host.services.settings.get() {
            Ok(initial) => initial,
            Err(error) => {
                tracing::warn!(%error, "KWin integration unavailable: settings unreadable");
                return None;
            }
        };
        let (stop, stopped) = watch::channel(false);
        let game = runtime::spawn(run_game(host.clone(), initial.clone(), stopped.clone()));
        let companion = runtime::spawn(run_companion(host, initial, stopped));
        Some(Self {
            stop,
            tasks: [game, companion],
        })
    }

    pub fn shutdown(self) {
        self.stop.send_replace(true);
        // The shared services bound every D-Bus command. Drain in-flight installs
        // before unload so an install cannot race application shutdown.
        runtime::block_on(async {
            for task in self.tasks {
                if let Err(error) = task.await {
                    tracing::warn!(%error, "KWin integration worker failed");
                }
            }
        });
    }
}

fn game_desired(settings: &Settings) -> Desired {
    Desired::from_settings(settings)
}

async fn run_game(host: Arc<AppHost>, initial: Settings, mut stopped: watch::Receiver<bool>) {
    let mut settings = host.services.settings_topic.subscribe();
    let initial = settings.borrow_and_update().clone().unwrap_or(initial);
    let (tx, rx) = watch::channel(game_desired(&initial));
    let actor = host.actor.handle.clone();
    let sink = Arc::new(move |event| {
        if event == Event::Palette {
            let actor = actor.clone();
            runtime::spawn(async move {
                if let Err(error) = actor.dispatch(Intent::Pin).await {
                    tracing::warn!(%error, "Palette open refused");
                    return;
                }
                monolith_qml_island::bridge::queue_open_palette();
            });
            return;
        }
        let intent = match event {
            Event::Fullscreen(on) => Intent::Fullscreen(on),
            Event::Toggle => Intent::PanelPin,
            Event::Palette => return,
        };
        if let Err(error) = actor.try_dispatch(intent) {
            tracing::warn!(%error, "State actor refused a game mode event");
        }
    });
    let dir = match gamemode::runtime_script_dir() {
        Ok(dir) => dir.with_file_name("monolith-gamemode-focus"),
        Err(error) => {
            tracing::warn!(%error, "Game mode script directory unavailable");
            return;
        }
    };
    let game = match GameModeHost::start(None, dir, rx, sink).await {
        Ok(game) => game,
        Err(error) => {
            tracing::warn!(%error, "Game mode detection and the toggle shortcut are unavailable");
            return;
        }
    };
    loop {
        tokio::select! {
            biased;
            _ = stopped.changed() => break,
            next = settings.changed() => {
                if next.is_err() {
                    break;
                }
                if let Some(next) = settings.borrow_and_update().as_ref() {
                    tx.send_if_modified(|current| {
                        let next = game_desired(next);
                        if *current == next { return false; }
                        *current = next;
                        true
                    });
                }
            }
        }
    }
    game.shutdown().await;
}

async fn run_companion(host: Arc<AppHost>, initial: Settings, mut stopped: watch::Receiver<bool>) {
    let mut settings = host.services.settings_topic.subscribe();
    let shelf = host.system.as_ref().map(|system| system.apps.shelf.clone());
    let companion = match CompanionBus::start(shelf).await {
        Ok(companion) => companion,
        Err(error) => {
            tracing::warn!(%error, "Notch companion pointer relay unavailable");
            return;
        }
    };
    if let Some(system) = &host.system {
        companion.relay_copy_progress(system.apps.transfers.progress());
        companion.relay_clicking(system.apps.autoclicker.running());
        let state = || host.actor.handle.watch();
        companion.relay_timer_done(system.apps.timer_done.watch(), state());
        companion.relay_files_done(system.apps.files_done.watch(), state());
        companion.relay_event_soon(system.apps.agenda(), state());
    }
    if let Some(notifications) = &host.notifications {
        companion.relay_notifications(notifications.hub.arrived());
    }
    companion.relay_opened(host.actor.handle.watch());
    let turns = watch_turns(&host).await;
    if let Some(turns) = &turns {
        companion.relay_replies(turns.done(), turns.failed(), host.actor.handle.watch());
    }
    let mut attempted = None;
    loop {
        if *stopped.borrow() {
            break;
        }
        let enabled = settings
            .borrow_and_update()
            .as_ref()
            .map_or(initial.companion_enabled, |s| s.companion_enabled);
        if attempted != Some(enabled) {
            attempted = Some(enabled);
            reconcile_companion(&companion, enabled).await;
        }
        tokio::select! {
            biased;
            _ = stopped.changed() => break,
            next = settings.changed() => if next.is_err() { break; },
        }
    }
    if attempted == Some(true) {
        reconcile_companion(&companion, false).await;
    }
    drop(companion);
}

/// Reads the Hermes event log, so it runs off the async workers.
async fn watch_turns(host: &Arc<AppHost>) -> Option<TurnWatch> {
    let live = host.services.agent_live.clone();
    let started = runtime::spawn_blocking(move || TurnWatch::start(live.hermes_home())).await;
    match started {
        Ok(Ok(turns)) => Some(turns),
        Ok(Err(error)) => {
            tracing::warn!(%error, "Hermes reply cues unavailable");
            None
        }
        Err(error) => {
            tracing::warn!(%error, "Hermes reply cues unavailable");
            None
        }
    }
}

async fn reconcile_companion(companion: &CompanionBus, enabled: bool) {
    let result = if enabled {
        companion.load_script().await
    } else {
        companion.unload_script().await
    };
    if let Err(error) = result {
        tracing::warn!(%error, enabled, "Notch companion pointer script unavailable");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn game_desired_keeps_the_configured_palette_shortcut() {
        let settings = Settings {
            palette_shortcut: "Ctrl+Alt+P".into(),
            ..Settings::default()
        };
        assert_eq!(game_desired(&settings).palette_shortcut, "Ctrl+Alt+P");
    }

    #[test]
    fn game_desired_leaves_an_unset_palette_shortcut_empty() {
        assert_eq!(game_desired(&Settings::default()).palette_shortcut, "");
    }
}
