// Backend singleton: the Rust backing struct, its Default, event sink installation, and the
// request/response invokables.
use super::shell_object::sync_shell_properties;
use super::theme::sync_theme_properties;
use super::{
    apply_geometry_on_qt_thread, page_transition_marker, qobject, take_nav_hint, INSTALLED_HOST,
    INSTALLED_TEST_MODE, LAST_STEP_TIME, QT_RUNNING, QT_THREAD, SHELL_ANIMATOR, SHELL_THREAD,
    THEME_THREAD,
};
use crate::core::contract::events::{IslandStateChanged, SettingsChanged};
use crate::core::contract::frontend::VisualChanged;
use crate::core::contract::island::IslandMode;
use crate::core::contract::workspace::{LauncherChanged, LayoutChanged};
use crate::core::error::IslandError;
use crate::events::ContractEvent;
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use std::pin::Pin;
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::Arc;
use std::time::Instant;

pub struct BackendRust {
    pub(super) version: QString,
    pub(super) test_mode: QString,
    pub(super) gui_thread_id: QString,
}

impl Default for BackendRust {
    fn default() -> Self {
        Self {
            version: QString::from(env!("CARGO_PKG_VERSION")),
            test_mode: QString::from(INSTALLED_TEST_MODE.get().map(String::as_str).unwrap_or("")),
            gui_thread_id: QString::from(""),
        }
    }
}

static NEXT_REQ_ID: AtomicI32 = AtomicI32::new(1);

impl cxx_qt::Initialize for qobject::Backend {
    fn initialize(mut self: Pin<&mut Self>) {
        QT_RUNNING.store(true, Ordering::Release);
        let tid = qobject::current_thread_id_str();
        self.as_mut().set_gui_thread_id(QString::from(&tid));
        if let Some(mode) = INSTALLED_TEST_MODE.get() {
            self.as_mut().set_test_mode(QString::from(mode));
        }

        let qt_thread = self.qt_thread();
        if let Ok(mut slot) = QT_THREAD.lock() {
            *slot = Some(qt_thread.clone());
        }

        if let Some(host) = INSTALLED_HOST.get() {
            #[cfg(debug_assertions)]
            let expected_tid = tid.clone();
            let sink_thread = qt_thread;
            host.events.install_sink(Arc::new(move |name, payload, side_page| {
                #[cfg(debug_assertions)]
                let expected_tid = expected_tid.clone();

                // Update Theme and Shell singletons reactively on every host event.
                if name == IslandStateChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        let onset = Instant::now();
                        let next = h.actor.handle.state();
                        if let Ok(t) = SHELL_THREAD.lock() {
                            if let Some(st) = t.as_ref() {
                                let _ = st.queue(move |mut obj| {
                                    let mut rep_to_send = None;
                                    let mut animating = false;
                                    let mut retargeted = false;
                                    if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                                        if let Some(anim) = slot.as_mut() {
                                            retargeted = anim.state.mode != next.mode;
                                            let was_large = anim.state.mode == IslandMode::Large;
                                            anim.set_state(next);
                                            let frame = anim.step(0.0);
                                            rep_to_send = frame.geometry_report.clone();
                                            animating = frame.animating;
                                            // Every view change while the island was already Large
                                            // is a navigation that may play the page transition.
                                            let view_changed =
                                                obj.rust().last_view != Some(anim.state.view);
                                            let hint = if was_large && view_changed {
                                                take_nav_hint()
                                            } else {
                                                None
                                            };
                                            let marker = page_transition_marker(
                                                was_large && view_changed,
                                                side_page,
                                                hint,
                                            );
                                            obj.as_mut().set_view_navigated(marker.is_some());
                                            if let Some(m) = marker {
                                                obj.as_mut().prepare_page_transition(
                                                    m.x,
                                                    m.y,
                                                    QString::from(m.kind),
                                                    m.dragged,
                                                );
                                            }
                                            let dragged_commit = marker.is_some_and(|m| m.dragged);
                                            sync_shell_properties(obj.as_mut(), anim, &frame);
                                            obj.as_mut().set_view_navigated(false);
                                            if dragged_commit {
                                                // The stage keeps the release offset until the page has changed.
                                                obj.as_mut().set_stage_offset_x(0.0);
                                            }
                                        }
                                    }
                                    if let (Some(rep), Some(h2)) =
                                        (rep_to_send.as_ref(), INSTALLED_HOST.get())
                                    {
                                        apply_geometry_on_qt_thread(h2, rep);
                                    }
                                    if retargeted && animating {
                                        if let Ok(mut previous) = LAST_STEP_TIME.lock() {
                                            *previous = Some(onset);
                                        }
                                    }
                                });
                            }
                        }
                        h.nudge_native();
                    }
                } else if name == SettingsChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        if let Ok(settings) = h.services.settings.get() {
                            let s1 = settings.clone();
                            let s2 = settings;
                            if let Ok(t) = SHELL_THREAD.lock() {
                                if let Some(st) = t.as_ref() {
                                    let _ = st.queue(move |mut obj| {
                                        let mut rep_to_send = None;
                                        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                                            if let Some(anim) = slot.as_mut() {
                                                anim.set_settings(s1);
                                                let frame = anim.step(0.0);
                                                rep_to_send = frame.geometry_report.clone();
                                                sync_shell_properties(obj.as_mut(), anim, &frame);
                                            }
                                        }
                                        if let (Some(rep), Some(h2)) =
                                            (rep_to_send.as_ref(), INSTALLED_HOST.get())
                                        {
                                            apply_geometry_on_qt_thread(h2, rep);
                                        }
                                    });
                                }
                            }
                            if let Ok(t) = THEME_THREAD.lock() {
                                if let Some(tt) = t.as_ref() {
                                    let _ = tt.queue(move |obj| {
                                        if let Some(h2) = INSTALLED_HOST.get() {
                                            if let Ok(vis) = h2.visual.snapshot(&h2.services, None) {
                                                let out = SHELL_ANIMATOR
                                                    .lock()
                                                    .ok()
                                                    .and_then(|g| g.as_ref().map(|a| a.native_output.clone()))
                                                    .unwrap_or_default();
                                                sync_theme_properties(obj, &vis, &s2, &out);
                                            }
                                        }
                                    });
                                }
                            }
                        }
                        h.nudge_native();
                    }
                } else if name == VisualChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        if let (Ok(vis), Ok(settings)) =
                            (h.visual.snapshot(&h.services, None), h.services.settings.get())
                        {
                            if let Ok(t) = THEME_THREAD.lock() {
                                if let Some(tt) = t.as_ref() {
                                    let _ = tt.queue(move |obj| {
                                        let out = SHELL_ANIMATOR
                                            .lock()
                                            .ok()
                                            .and_then(|g| g.as_ref().map(|a| a.native_output.clone()))
                                            .unwrap_or_default();
                                        sync_theme_properties(obj, &vis, &settings, &out);
                                    });
                                }
                            }
                        }
                        h.nudge_native();
                    }
                } else if name == LayoutChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        if let Ok(next) = h.workspace.layout_get() {
                            if let Ok(t) = SHELL_THREAD.lock() {
                                if let Some(st) = t.as_ref() {
                                    let _ = st.queue(move |mut obj| {
                                        let mut rep_to_send = None;
                                        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                                            if let Some(anim) = slot.as_mut() {
                                                anim.set_layout(next);
                                                let frame = anim.step(0.0);
                                                rep_to_send = frame.geometry_report.clone();
                                                sync_shell_properties(obj.as_mut(), anim, &frame);
                                            }
                                        }
                                        if let (Some(rep), Some(h2)) =
                                            (rep_to_send.as_ref(), INSTALLED_HOST.get())
                                        {
                                            apply_geometry_on_qt_thread(h2, rep);
                                        }
                                    });
                                }
                            }
                        }
                    }
                } else if name == LauncherChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        if let Ok(settings) = h.services.settings.get() {
                            if let Ok(next) = h.workspace.launcher_get(&settings.module_registry) {
                                if let Ok(t) = SHELL_THREAD.lock() {
                                    if let Some(st) = t.as_ref() {
                                        let _ = st.queue(move |mut obj| {
                                            let mut rep_to_send = None;
                                            if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                                                if let Some(anim) = slot.as_mut() {
                                                    anim.set_launcher(next);
                                                    let frame = anim.step(0.0);
                                                    rep_to_send = frame.geometry_report.clone();
                                                    sync_shell_properties(obj.as_mut(), anim, &frame);
                                                }
                                            }
                                            if let (Some(rep), Some(h2)) =
                                                (rep_to_send.as_ref(), INSTALLED_HOST.get())
                                            {
                                                apply_geometry_on_qt_thread(h2, rep);
                                            }
                                        });
                                    }
                                }
                            }
                        }
                    }
                }

                let _ = sink_thread.queue(move |mut obj| {
                    #[cfg(debug_assertions)]
                    {
                        let cur_tid = qobject::current_thread_id_str();
                        if cur_tid != expected_tid {
                            eprintln!(
                                "ERROR: event {name} delivered off GUI thread ({cur_tid} != {expected_tid})"
                            );
                        }
                    }
                    obj.as_mut()
                        .event(QString::from(name), QString::from(&payload));
                });
            }));
        }
    }
}

impl qobject::Backend {
    pub fn core_version(self: Pin<&mut Self>) -> QString {
        QString::from(env!("CARGO_PKG_VERSION"))
    }

    pub fn invoke(self: Pin<&mut Self>, command: QString, args_json: QString) -> i32 {
        let req_id = NEXT_REQ_ID
            .try_update(Ordering::Relaxed, Ordering::Relaxed, |cur| {
                Some(if cur == i32::MAX { 1 } else { cur + 1 })
            })
            .unwrap_or(1);
        let cmd = command.to_string();
        let args = args_json.to_string();
        let qt_thread = self.qt_thread();
        #[cfg(debug_assertions)]
        let expected_tid = self.rust().gui_thread_id.to_string();

        let Some(host) = INSTALLED_HOST.get().cloned() else {
            let err =
                serde_json::to_string(&IslandError::unavailable("Backend host is not initialized"))
                    .unwrap_or_else(|_| {
                        r#"{"code":"unavailable","message":"host missing"}"#.into()
                    });
            let _ = qt_thread.queue(move |mut obj| {
                obj.as_mut().result(req_id, false, QString::from(&err));
            });
            return req_id;
        };

        crate::core::runtime::spawn(async move {
            let outcome = host.invoke_json(&cmd, &args).await;
            let (ok, payload) = match outcome {
                Ok(json) => (true, json),
                Err(error) => (
                    false,
                    serde_json::to_string(&error).unwrap_or_else(|_| {
                        r#"{"code":"internal","message":"error serialization failed"}"#.into()
                    }),
                ),
            };
            let _ = qt_thread.queue(move |mut obj| {
                #[cfg(debug_assertions)]
                {
                    let cur_tid = qobject::current_thread_id_str();
                    if !expected_tid.is_empty() && cur_tid != expected_tid {
                        eprintln!(
                            "ERROR: invoke reply {req_id} delivered off GUI thread ({cur_tid} != {expected_tid})"
                        );
                    }
                }
                obj.as_mut()
                    .result(req_id, ok, QString::from(&payload));
            });
        });

        req_id
    }

    pub fn finish_test(self: Pin<&mut Self>, ok: bool, summary: QString) {
        println!("QML_TEST_DONE ok={ok} summary={summary}");
        qobject::exit_qapplication(if ok { 0 } else { 1 });
    }
}
