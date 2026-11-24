use std::os::fd::AsRawFd;
use std::path::Path;
use std::time::{Duration, Instant};

use smithay_client_toolkit::compositor::{CompositorHandler, CompositorState};
use smithay_client_toolkit::output::{OutputHandler, OutputState};
use smithay_client_toolkit::registry::{ProvidesRegistryState, RegistryState};
use smithay_client_toolkit::seat::keyboard::{
    KeyEvent, KeyboardHandler, Keysym, Modifiers, RawModifiers,
};
use smithay_client_toolkit::seat::pointer::{PointerEvent, PointerEventKind, PointerHandler};
use smithay_client_toolkit::seat::{Capability, SeatHandler, SeatState};
use smithay_client_toolkit::shell::wlr_layer::{
    Anchor, KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface,
    LayerSurfaceConfigure,
};
use smithay_client_toolkit::shell::WaylandSurface;
use smithay_client_toolkit::shm::slot::{Buffer, SlotPool};
use smithay_client_toolkit::shm::{Shm, ShmHandler};
use smithay_client_toolkit::{delegate_registry, registry_handlers};
use wayland_client::globals::{registry_queue_init, GlobalListContents};
use wayland_client::protocol::{
    wl_keyboard, wl_output, wl_pointer, wl_registry, wl_seat, wl_shm, wl_surface,
};
use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols_plasma::fake_input::client::org_kde_kwin_fake_input::OrgKdeKwinFakeInput;

const BTN_LEFT: u32 = 0x110;

fn check_private_env() -> Result<(), String> {
    let xdg = std::env::var("XDG_RUNTIME_DIR")
        .map_err(|_| "refusing: XDG_RUNTIME_DIR not set".to_string())?;
    let uid = unsafe { libc::geteuid() };
    let forbidden = format!("/run/user/{uid}");
    if xdg == forbidden || xdg.starts_with(&format!("{forbidden}/")) {
        return Err(format!(
            "refusing: XDG_RUNTIME_DIR={xdg} is live user runtime"
        ));
    }
    let runtime = std::env::var("MONOLITH_PRIVATE_RUNTIME")
        .map_err(|_| "refusing: MONOLITH_PRIVATE_RUNTIME not set".to_string())?;
    let scratch = std::env::var("MONOLITH_SCRATCH")
        .map_err(|_| "refusing: MONOLITH_SCRATCH not set".to_string())?;
    if !Path::new(&runtime).starts_with(&scratch) {
        return Err(format!(
            "refusing: runtime {runtime} not under scratch {scratch}"
        ));
    }
    let token_env = std::env::var("MONOLITH_SEAT_TOKEN")
        .map_err(|_| "refusing: MONOLITH_SEAT_TOKEN not set".to_string())?;
    let token_file = std::fs::read_to_string(Path::new(&runtime).join("seat-token"))
        .map_err(|e| format!("refusing: cannot read seat-token: {e}"))?;
    if token_env != token_file.trim() {
        return Err("refusing: seat token mismatch".to_string());
    }
    Ok(())
}

struct Underlay {
    qh: QueueHandle<Self>,
    shm: Shm,
    layer: LayerSurface,
    registry_state: RegistryState,
    seat_state: SeatState,
    output_state: OutputState,
    pool: Option<SlotPool>,
    buffer: Option<Buffer>,
    logical_w: u32,
    logical_h: u32,
    ready_sent: bool,
    exit: bool,
    presses: Vec<(i32, i32)>,
    keys: Vec<u32>,
    kbd_enters: u32,
    pointer: Option<wl_pointer::WlPointer>,
    keyboard: Option<wl_keyboard::WlKeyboard>,
}

impl CompositorHandler for Underlay {
    fn scale_factor_changed(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: i32,
    ) {
    }
    fn transform_changed(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: wl_output::Transform,
    ) {
    }
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: u32) {}
    fn surface_enter(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: &wl_output::WlOutput,
    ) {
    }
    fn surface_leave(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: &wl_output::WlOutput,
    ) {
    }
}

impl OutputHandler for Underlay {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.output_state
    }
    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
}

impl LayerShellHandler for Underlay {
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &LayerSurface) {
        self.exit = true;
    }

    fn configure(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        layer: &LayerSurface,
        configure: LayerSurfaceConfigure,
        _: u32,
    ) {
        let w = configure.new_size.0.max(1);
        let h = configure.new_size.1.max(1);
        self.logical_w = w;
        self.logical_h = h;

        let stride = w as i32 * 4;
        let needed = (w * h * 4) as usize;
        if self.pool.as_ref().map_or(true, |p| p.len() < needed) {
            self.pool = Some(SlotPool::new(needed.max(4096), &self.shm).expect("shm pool"));
            self.buffer = None;
        }
        let pool = self.pool.as_mut().unwrap();
        let (buf, canvas) = pool
            .create_buffer(w as i32, h as i32, stride, wl_shm::Format::Argb8888)
            .expect("shm buffer");
        for px in canvas.chunks_exact_mut(4) {
            px.copy_from_slice(&[0x18, 0x18, 0x18, 0x80]);
        }
        buf.attach_to(layer.wl_surface()).expect("attach");
        layer.wl_surface().damage_buffer(0, 0, w as i32, h as i32);
        layer.commit();
        self.buffer = Some(buf);

        if !self.ready_sent {
            self.ready_sent = true;
            println!("UNDERLAY_READY logical={},{}", w, h);
        }
    }
}

impl SeatHandler for Underlay {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seat_state
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
    fn new_capability(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        seat: wl_seat::WlSeat,
        cap: Capability,
    ) {
        if cap == Capability::Pointer && self.pointer.is_none() {
            if let Ok(ptr) = self.seat_state.get_pointer(qh, &seat) {
                self.pointer = Some(ptr);
            }
        } else if cap == Capability::Keyboard && self.keyboard.is_none() {
            if let Ok(kbd) = self.seat_state.get_keyboard(qh, &seat, None) {
                self.keyboard = Some(kbd);
            }
        }
    }
    fn remove_capability(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: wl_seat::WlSeat,
        cap: Capability,
    ) {
        if cap == Capability::Pointer {
            if let Some(ptr) = self.pointer.take() {
                ptr.release();
            }
        } else if cap == Capability::Keyboard {
            if let Some(kbd) = self.keyboard.take() {
                kbd.release();
            }
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl PointerHandler for Underlay {
    fn pointer_frame(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_pointer::WlPointer,
        events: &[PointerEvent],
    ) {
        for ev in events {
            if let PointerEventKind::Press { button, .. } = ev.kind {
                let x = ev.position.0.round() as i32;
                let y = ev.position.1.round() as i32;
                self.presses.push((x, y));
                println!("UNDERLAY_PRESS button={button} x={x} y={y}");
            }
        }
    }
}

impl KeyboardHandler for Underlay {
    fn enter(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: &wl_surface::WlSurface,
        _: u32,
        _: &[u32],
        _: &[Keysym],
    ) {
        self.kbd_enters += 1;
        println!("UNDERLAY_KBD_ENTER count={}", self.kbd_enters);
    }

    fn leave(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: &wl_surface::WlSurface,
        _: u32,
    ) {
        println!("UNDERLAY_KBD_LEAVE");
    }

    fn press_key(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: u32,
        event: KeyEvent,
    ) {
        self.keys.push(event.raw_code);
        println!("UNDERLAY_KEY code={}", event.raw_code);
    }

    fn release_key(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: u32,
        _: KeyEvent,
    ) {
    }

    fn repeat_key(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: u32,
        _: KeyEvent,
    ) {
    }

    fn update_modifiers(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: u32,
        _: Modifiers,
        _: RawModifiers,
        _: u32,
    ) {
    }
}

impl ShmHandler for Underlay {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

impl ProvidesRegistryState for Underlay {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry_state
    }
    registry_handlers![OutputState, SeatState];
}

delegate_registry!(Underlay);
smithay_client_toolkit::delegate_dispatch2!(Underlay);

fn run_underlay(dur_ms: u64, on_demand_kbd: bool) -> Result<(), String> {
    let conn = Connection::connect_to_env().map_err(|e| format!("connect: {e}"))?;
    let (globals, mut queue) =
        registry_queue_init::<Underlay>(&conn).map_err(|e| format!("registry: {e}"))?;
    let qh = queue.handle();

    let compositor =
        CompositorState::bind(&globals, &qh).map_err(|e| format!("compositor: {e:?}"))?;
    let shm = Shm::bind(&globals, &qh).map_err(|e| format!("shm: {e:?}"))?;
    let layer_shell = LayerShell::bind(&globals, &qh).map_err(|e| format!("layer_shell: {e:?}"))?;

    let surface = compositor.create_surface(&qh);
    let layer =
        layer_shell.create_layer_surface(&qh, surface, Layer::Bottom, Some("underlay"), None);
    layer.set_anchor(Anchor::TOP | Anchor::BOTTOM | Anchor::LEFT | Anchor::RIGHT);
    layer.set_exclusive_zone(-1);
    layer.set_keyboard_interactivity(if on_demand_kbd {
        KeyboardInteractivity::OnDemand
    } else {
        KeyboardInteractivity::None
    });
    layer.commit();

    let mut state = Underlay {
        qh: qh.clone(),
        shm,
        layer,
        registry_state: RegistryState::new(&globals),
        seat_state: SeatState::new(&globals, &qh),
        output_state: OutputState::new(&globals, &qh),
        pool: None,
        buffer: None,
        logical_w: 0,
        logical_h: 0,
        ready_sent: false,
        exit: false,
        presses: Vec::new(),
        keys: Vec::new(),
        kbd_enters: 0,
        pointer: None,
        keyboard: None,
    };

    let start = Instant::now();
    let dur = Duration::from_millis(dur_ms);
    let _ = &state.qh;
    let _ = &state.layer;
    while !state.exit && start.elapsed() < dur {
        queue.flush().map_err(|e| format!("flush: {e}"))?;
        if let Some(guard) = queue.prepare_read() {
            let fd = guard.connection_fd().as_raw_fd();
            let mut pfd = libc::pollfd {
                fd,
                events: libc::POLLIN,
                revents: 0,
            };
            let rem = dur.saturating_sub(start.elapsed()).as_millis().min(100) as i32;
            unsafe { libc::poll(&mut pfd, 1, rem) };
            if pfd.revents & libc::POLLIN != 0 {
                let _ = guard.read();
            } else {
                drop(guard);
            }
        }
        queue
            .dispatch_pending(&mut state)
            .map_err(|e| format!("dispatch: {e}"))?;
    }

    let joined: Vec<String> = state
        .presses
        .iter()
        .map(|(x, y)| format!("{x},{y}"))
        .collect();
    let key_joined: Vec<String> = state.keys.iter().map(|k| k.to_string()).collect();
    println!("UNDERLAY_PRESS_COUNT={}", state.presses.len());
    println!("UNDERLAY_PRESS_POSITIONS={}", joined.join("|"));
    println!("UNDERLAY_KEY_COUNT={}", state.keys.len());
    println!("UNDERLAY_KEYS={}", key_joined.join(","));
    Ok(())
}

struct FakeClient;

impl Dispatch<OrgKdeKwinFakeInput, smithay_client_toolkit::globals::GlobalData> for FakeClient {
    fn event(
        _: &mut Self,
        _: &OrgKdeKwinFakeInput,
        _: <OrgKdeKwinFakeInput as Proxy>::Event,
        _: &smithay_client_toolkit::globals::GlobalData,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for FakeClient {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: <wl_registry::WlRegistry as Proxy>::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

fn connect_fake() -> Result<
    (
        Connection,
        wayland_client::EventQueue<FakeClient>,
        OrgKdeKwinFakeInput,
    ),
    String,
> {
    check_private_env()?;
    let conn = Connection::connect_to_env().map_err(|e| format!("connect: {e}"))?;
    let (globals, mut queue) =
        registry_queue_init::<FakeClient>(&conn).map_err(|e| format!("registry: {e}"))?;
    let qh = queue.handle();
    let fake = globals
        .bind::<OrgKdeKwinFakeInput, _, _>(&qh, 1..=5, smithay_client_toolkit::globals::GlobalData)
        .map_err(|e| format!("fake_input bind: {e:?}"))?;
    if fake.version() < 3 {
        return Err(format!("fake_input v{} < 3", fake.version()));
    }
    fake.authenticate("monolith-qml-probe".into(), "private P4 test".into());
    queue
        .roundtrip(&mut FakeClient)
        .map_err(|e| format!("auth roundtrip: {e}"))?;
    Ok((conn, queue, fake))
}

fn run_pointer_inject(spec: &str) -> Result<(), String> {
    let (conn, mut queue, fake) = connect_fake()?;
    for entry in spec.split(';').filter(|s| !s.trim().is_empty()) {
        let (label, coords) = entry
            .split_once(':')
            .ok_or_else(|| format!("bad spec {entry}"))?;
        let (xs, ys) = coords
            .split_once(',')
            .ok_or_else(|| format!("bad coords {coords}"))?;
        let x: f64 = xs.trim().parse().map_err(|_| format!("bad x {xs}"))?;
        let y: f64 = ys.trim().parse().map_err(|_| format!("bad y {ys}"))?;
        fake.pointer_motion_absolute(x, y);
        conn.flush().map_err(|e| format!("flush: {e}"))?;
        queue
            .roundtrip(&mut FakeClient)
            .map_err(|e| format!("motion rt: {e}"))?;
        fake.button(BTN_LEFT, 1);
        conn.flush().map_err(|e| format!("flush: {e}"))?;
        queue
            .roundtrip(&mut FakeClient)
            .map_err(|e| format!("press rt: {e}"))?;
        fake.button(BTN_LEFT, 0);
        conn.flush().map_err(|e| format!("flush: {e}"))?;
        queue
            .roundtrip(&mut FakeClient)
            .map_err(|e| format!("release rt: {e}"))?;
        println!("POINTER_INJECTED label={label} x={x} y={y}");
    }
    std::thread::sleep(Duration::from_millis(120));
    Ok(())
}

fn run_key_inject(spec: &str) -> Result<(), String> {
    let (conn, mut queue, fake) = connect_fake()?;
    for entry in spec.split(';').filter(|s| !s.trim().is_empty()) {
        let code: u32 = entry
            .trim()
            .parse()
            .map_err(|_| format!("bad keycode {entry}"))?;
        fake.keyboard_key(code, 1);
        conn.flush().map_err(|e| format!("flush: {e}"))?;
        queue
            .roundtrip(&mut FakeClient)
            .map_err(|e| format!("key down rt: {e}"))?;
        fake.keyboard_key(code, 0);
        conn.flush().map_err(|e| format!("flush: {e}"))?;
        queue
            .roundtrip(&mut FakeClient)
            .map_err(|e| format!("key up rt: {e}"))?;
        println!("KEY_INJECTED code={code}");
    }
    std::thread::sleep(Duration::from_millis(120));
    Ok(())
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        eprintln!("usage: monolith-qml-probe --underlay [--duration-ms N] [--kbd] | --pointer-inject <spec> | --key-inject <code;...>");
        std::process::exit(2);
    }
    match args[1].as_str() {
        "--underlay" => {
            let dur_ms = args
                .windows(2)
                .find(|w| w[0] == "--duration-ms")
                .and_then(|w| w[1].parse().ok())
                .unwrap_or(8000);
            let kbd = args.iter().any(|a| a == "--kbd");
            if let Err(e) = run_underlay(dur_ms, kbd) {
                eprintln!("underlay error: {e}");
                std::process::exit(1);
            }
        }
        "--pointer-inject" => {
            let spec = args.get(2).map(String::as_str).unwrap_or("");
            if let Err(e) = run_pointer_inject(spec) {
                eprintln!("pointer-inject error: {e}");
                std::process::exit(1);
            }
        }
        "--key-inject" => {
            let spec = args.get(2).map(String::as_str).unwrap_or("");
            if let Err(e) = run_key_inject(spec) {
                eprintln!("key-inject error: {e}");
                std::process::exit(1);
            }
        }
        other => {
            eprintln!("unknown arg: {other}");
            std::process::exit(2);
        }
    }
}
