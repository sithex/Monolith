pub mod bridge;
pub mod region;
pub mod spring;

pub use hermes_island_lib as core;

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use crate::core::{
        contract::{
            island::{IslandMode, UiKind},
            modules::Registry,
            settings::{Settings, SettingsPatch},
        },
        error::ErrorCode,
        integrations::{
            clipboard::{ClipOutlet, Clipboard},
            notifications::{
                hub::{HubOutlet, Notifications, Outbound},
                NotificationInput,
            },
            pump::RestartPolicy,
        },
        services::{
            approvals::ApprovalService,
            desktop_apps,
            frontend::VisualService,
            terminal::{Terminal, TerminalConfig},
            workspace::WorkspaceService,
            ServiceConfig, Services,
        },
        state::{
            actor::{self, MonotonicClock, Sink, Snapshot},
            machine::{Effect, Intent},
        },
    };
    use std::{
        fs,
        path::PathBuf,
        sync::{Arc, Mutex},
    };

    fn scratch_dir(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "monolith-qml-p2-{tag}-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_nanos())
                .unwrap_or(0)
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    struct NoopSink;
    impl Sink for NoopSink {
        fn apply(
            &mut self,
            _: &[Effect],
            _: &Snapshot,
        ) -> Result<(), crate::core::error::IslandError> {
            Ok(())
        }
    }

    #[test]
    fn core_services_settings_and_actor_work_without_tauri() {
        let dir = scratch_dir("services");
        let cfg = ServiceConfig {
            repo_root: dir.join("repo"),
            data_dir: dir.join("data"),
            config_dir: dir.join("config"),
            home: dir.join("home"),
            overlay: true,
            test_instance: true,
            fixture_pty: false,
            ui: UiKind::Island,
            test_hooks: false,
        };
        fs::create_dir_all(&cfg.config_dir).unwrap();
        fs::create_dir_all(&cfg.data_dir).unwrap();

        let services = Services::new(&cfg);
        let initial = services.settings.get().unwrap();
        assert_eq!(initial.hover_delay, Settings::default().hover_delay);

        let patched = services
            .settings
            .patch(&SettingsPatch {
                hover_delay: Some(320.0),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(patched.hover_delay, 320.0);
        assert_eq!(services.settings.get().unwrap().hover_delay, 320.0);

        // Validation rules stay identical (test-instance refuses autostart).
        let bad_autostart = services
            .settings
            .patch(&SettingsPatch {
                autostart: Some(true),
                ..Default::default()
            })
            .unwrap_err();
        assert_eq!(bad_autostart.code, ErrorCode::Unsupported);

        // Visual & workspace services run without Tauri/GTK/WebKit.
        let visual = VisualService::new(cfg.config_dir.clone()).unwrap();
        assert!(visual.appearance().is_some());
        let workspace =
            WorkspaceService::new(cfg.config_dir.clone(), Registry::defaults()).unwrap();
        assert!(!workspace.layout_get().unwrap().layout.buttons.is_empty());

        // Desktop app ID validation & pure-Rust XDG listing work without GTK/GIO.
        assert!(desktop_apps::valid_desktop_id("org.kde.konsole"));
        assert!(!desktop_apps::valid_desktop_id("../escape"));
        let _ = desktop_apps::list();

        // State actor, approvals, terminal, notifications, and clipboard run without Tauri.
        let (handle, task) = crate::core::runtime::block_on(async {
            let (handle, task) = actor::spawn(
                patched.clone(),
                Arc::new(MonotonicClock::default()),
                NoopSink,
            );
            let snap = handle.dispatch(Intent::Pin).await.unwrap();
            assert_eq!(snap.state.mode, IslandMode::Large);
            (handle, task)
        });

        struct TestHubOutlet(Arc<Mutex<Vec<String>>>);
        impl HubOutlet for TestHubOutlet {
            fn send(&self, event: Outbound) -> Result<(), crate::core::error::IslandError> {
                self.0.lock().unwrap().push(format!("{event:?}"));
                Ok(())
            }
        }
        let hub_events = Arc::new(Mutex::new(Vec::new()));
        let notifications = Notifications::start_with(
            Arc::new(TestHubOutlet(hub_events)),
            handle.clone(),
            services.settings.clone(),
            &cfg.data_dir,
            String::new(),
            RestartPolicy::standard(),
        )
        .unwrap();
        notifications
            .hub
            .insert(NotificationInput::hermes("P2 core test"))
            .unwrap();
        assert_eq!(notifications.hub.list().unwrap().len(), 1);
        notifications.shutdown().unwrap();

        struct TestClipOutlet;
        impl ClipOutlet for TestClipOutlet {
            fn added(
                &self,
                _: &crate::core::contract::clipboard::ClipSummary,
            ) -> Result<(), crate::core::error::IslandError> {
                Ok(())
            }
            fn status(
                &self,
                _: &crate::core::contract::clipboard::ClipboardStatusChanged,
            ) -> Result<(), crate::core::error::IslandError> {
                Ok(())
            }
        }
        let mut clip_settings = patched;
        clip_settings.clipboard_history = false;
        let clipboard = Clipboard::new(cfg.data_dir.clone(), clip_settings).unwrap();
        clipboard
            .start_events_with(Arc::new(TestClipOutlet), RestartPolicy::standard())
            .unwrap();
        clipboard.shutdown().unwrap();

        let approvals = ApprovalService::new(Arc::new(|| false));
        assert!(approvals.snapshot().prompt.is_none());
        let terminal = Terminal::new(TerminalConfig::new(
            cfg.repo_root.clone(),
            cfg.home.clone(),
            true,
        ));
        assert!(terminal.pid().is_none());
        terminal.shutdown();

        handle.shutdown();
        crate::core::runtime::block_on(task).unwrap().unwrap();

        services.shutdown();
        fs::remove_dir_all(&dir).unwrap();
    }
}
