//! Tauri ownership and toolkit effects; command policy lives in `shared`.
use super::shared::{ClipboardHost, CommandHost, GeometryHost};
use crate::{
    contract::{
        frontend::VisualChanged,
        island::{GeometryAck, GeometryReport},
        workspace::{LauncherChanged, LayoutChanged},
    },
    error::IslandError,
    integrations::{
        clipboard::Clipboard,
        notifications::hub::{Hub, Notifications},
        service_status::Reporter,
        system_services::SystemServices,
    },
    services::{frontend::VisualService, workspace::WorkspaceService, Services},
    state::{actor::Handle, host::IslandActor},
    window::{IslandRuntime, ISLAND_LABEL},
};
use std::sync::Arc;
use tauri::Manager;
use tauri_specta::Event;

#[derive(Clone)]
pub struct TauriHost(pub tauri::AppHandle);
impl CommandHost for TauriHost {
    fn services(&self) -> &Services {
        self.0.state::<Services>().inner()
    }
    fn actor(&self) -> &Handle {
        &self.0.state::<IslandActor>().inner().handle
    }
    fn workspace(&self) -> &Arc<WorkspaceService> {
        self.0.state::<Arc<WorkspaceService>>().inner()
    }
    fn visual(&self) -> &VisualService {
        self.0.state::<VisualService>().inner()
    }
    fn notifications(&self) -> Option<(Arc<Hub>, Arc<Reporter>)> {
        self.0
            .try_state::<Notifications>()
            .map(|n| (n.hub.clone(), n.status.clone()))
    }
    fn clipboard(&self) -> Option<Arc<Clipboard>> {
        self.0
            .try_state::<Arc<Clipboard>>()
            .map(|c| c.inner().clone())
    }
    fn system(&self) -> Option<Arc<SystemServices>> {
        self.0
            .try_state::<Arc<SystemServices>>()
            .map(|s| s.inner().clone())
    }
    fn set_skip_taskbar(&self, skip: bool) -> Result<(), IslandError> {
        // Tauri owns a taskbar-capable webview; the layer-shell host has no taskbar entry.
        if let Some(window) = self.0.get_webview_window(ISLAND_LABEL) {
            window
                .set_skip_taskbar(skip)
                .map_err(|e| IslandError::internal(format!("taskbar update failed: {e}")))?;
        }
        Ok(())
    }
    fn emit_visual(&self, snapshot: &VisualChanged) -> Result<(), IslandError> {
        snapshot
            .emit_to(&self.0, ISLAND_LABEL)
            .map_err(|_| IslandError::internal("Cannot publish appearance"))
    }
    fn emit_launcher(&self, snapshot: &LauncherChanged) -> Result<(), IslandError> {
        snapshot
            .emit_to(&self.0, ISLAND_LABEL)
            .map_err(|_| IslandError::internal("Cannot publish launcher snapshot"))
    }
    fn emit_layout(&self, snapshot: &LayoutChanged) -> Result<(), IslandError> {
        snapshot
            .emit_to(&self.0, ISLAND_LABEL)
            .map_err(|_| IslandError::internal("Cannot publish layout snapshot"))
    }
    fn scheme_changed(&self) {
        // Plasma consumes the Tauri status file; QML's native status integration is separate.
        crate::integrations::plasma::runtime::nudge_status(&self.0);
        crate::services::frontend::publish(&self.0);
    }
}

#[derive(Clone)]
pub struct TauriGeometry {
    pub app: tauri::AppHandle,
    pub region: Arc<
        std::sync::Mutex<
            crate::window::input_region::InputRegionController<
                crate::window::input_region::PlatformBackend,
            >,
        >,
    >,
    pub actor: Handle,
    pub actor_geometry: bool,
}
impl TauriGeometry {
    pub fn new(app: tauri::AppHandle, runtime: &IslandRuntime, actor: &IslandActor) -> Self {
        Self {
            app,
            region: runtime.region.clone(),
            actor: actor.handle.clone(),
            actor_geometry: runtime.actor_geometry,
        }
    }
}
pub struct TauriGeometryGuard<'a> {
    controller: std::sync::MutexGuard<
        'a,
        crate::window::input_region::InputRegionController<
            crate::window::input_region::PlatformBackend,
        >,
    >,
    host: &'a TauriGeometry,
}
impl super::shared::GeometryGuard for TauriGeometryGuard<'_> {
    fn state(&self) -> crate::contract::island::IslandState {
        self.host.actor.state()
    }
    fn actor_geometry(&self) -> bool {
        self.host.actor_geometry
    }
    fn applied_rows(&self) -> u16 {
        self.controller.applied_row_count()
    }
    fn apply(&mut self, report: &GeometryReport) -> Result<GeometryAck, IslandError> {
        self.controller.report(report)
    }
}
impl GeometryHost for TauriGeometry {
    type Guard<'a> = TauriGeometryGuard<'a>;
    fn lock_geometry(&self) -> Result<Self::Guard<'_>, IslandError> {
        // GTK's controller owns the input-region lock and its last applied row count.
        let controller = self
            .region
            .lock()
            .map_err(|_| IslandError::internal("input region controller is poisoned"))?;
        Ok(TauriGeometryGuard {
            controller,
            host: self,
        })
    }
    fn geometry_applied(&self) {
        crate::integrations::plasma::runtime::nudge_status(&self.app);
    }
}

impl ClipboardHost for tauri::WebviewWindow {
    async fn write_clipboard(self, text: String) -> Result<(), IslandError> {
        // GTK owns clipboard selection on its main thread, unlike Qt's clipboard queue.
        #[cfg(target_os = "linux")]
        {
            let (tx, rx) = tokio::sync::oneshot::channel();
            self.run_on_main_thread(move || {
                let result = gdk::Display::default()
                    .ok_or_else(|| IslandError::unavailable("clipboard display unavailable"))
                    .map(|display| {
                        gtk::Clipboard::for_display(&display, &gdk::SELECTION_CLIPBOARD)
                            .set_text(&text);
                    });
                let _ = tx.send(result);
            })
            .map_err(|_| IslandError::unavailable("clipboard main thread unavailable"))?;
            rx.await
                .map_err(|_| IslandError::unavailable("clipboard write interrupted"))?
        }
        #[cfg(not(target_os = "linux"))]
        {
            let _ = (self, text);
            Err(IslandError::unsupported("native terminal copy unavailable"))
        }
    }
}
