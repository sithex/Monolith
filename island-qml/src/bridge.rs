use crate::core::error::IslandError;
use crate::host::AppHost;
#[cfg(debug_assertions)]
use cxx_qt::CxxQtType;
use cxx_qt::Threading;
use cxx_qt_lib::QString;
use std::pin::Pin;
use std::sync::{
    atomic::{AtomicI32, Ordering},
    Arc, Mutex, OnceLock,
};
use std::time::Duration;

static INSTALLED_HOST: OnceLock<Arc<AppHost>> = OnceLock::new();
static INSTALLED_TEST_MODE: OnceLock<String> = OnceLock::new();
static QT_THREAD: Mutex<Option<cxx_qt::CxxQtThread<qobject::Backend>>> = Mutex::new(None);
static NEXT_REQ_ID: AtomicI32 = AtomicI32::new(1);

pub fn install_host(host: Arc<AppHost>, test_mode: Option<String>) {
    let _ = INSTALLED_HOST.set(host);
    if let Some(mode) = test_mode {
        let _ = INSTALLED_TEST_MODE.set(mode);
    }
}

pub fn set_clipboard_via_qt(text: &str) -> Result<(), IslandError> {
    let qt = QT_THREAD
        .lock()
        .map_err(|_| IslandError::internal("qt thread slot poisoned"))?
        .clone()
        .ok_or_else(|| IslandError::unavailable("Qt GUI thread not initialized"))?;
    let owned = text.to_owned();
    let (tx, rx) = std::sync::mpsc::channel();
    qt.queue(move |_| {
        let ok = qobject::set_clipboard_text(&owned);
        let _ = tx.send(if ok {
            Ok(())
        } else {
            Err(IslandError::unavailable("clipboard unavailable"))
        });
    })
    .map_err(|_| IslandError::unavailable("Qt GUI thread stopped"))?;
    rx.recv_timeout(Duration::from_secs(2))
        .map_err(|_| IslandError::timeout("clipboard write timed out"))?
}

pub fn request_qt_quit() {
    if let Ok(guard) = QT_THREAD.lock() {
        if let Some(qt) = guard.as_ref() {
            let _ = qt.queue(|_| qobject::exit_qapplication(0));
        }
    }
}

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    #[namespace = "monolith"]
    unsafe extern "C++" {
        include!("qt_app.h");
        pub fn create_qapplication() -> bool;
        pub fn exec_qapplication() -> i32;
        pub fn exit_qapplication(code: i32);
        pub fn destroy_qapplication();
        pub fn set_clipboard_text(text: &str) -> bool;
        pub fn current_thread_id_str() -> String;
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qml_singleton]
        #[qproperty(QString, version)]
        #[qproperty(QString, test_mode)]
        #[qproperty(QString, gui_thread_id)]
        type Backend = super::BackendRust;

        #[qsignal]
        fn result(self: Pin<&mut Backend>, request_id: i32, ok: bool, payload_json: QString);

        #[qsignal]
        fn event(self: Pin<&mut Backend>, name: QString, payload_json: QString);

        #[qinvokable]
        fn core_version(self: Pin<&mut Backend>) -> QString;

        #[qinvokable]
        fn invoke(self: Pin<&mut Backend>, command: QString, args_json: QString) -> i32;

        #[qinvokable]
        fn finish_test(self: Pin<&mut Backend>, ok: bool, summary: QString);
    }

    impl cxx_qt::Threading for Backend {}
    impl cxx_qt::Initialize for Backend {}
}

pub struct BackendRust {
    version: QString,
    test_mode: QString,
    gui_thread_id: QString,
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

impl cxx_qt::Initialize for qobject::Backend {
    fn initialize(mut self: Pin<&mut Self>) {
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
            // Thread-delivery diagnostics are debug/test only: release builds must not
            // clone, format or compare thread ids per event.
            #[cfg(debug_assertions)]
            let expected_tid = tid.clone();
            let sink_thread = qt_thread;
            host.events.install_sink(Arc::new(move |name, payload| {
                #[cfg(debug_assertions)]
                let expected_tid = expected_tid.clone();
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
