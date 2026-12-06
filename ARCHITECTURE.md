# Monolith architecture

A short map of how Monolith is put together. Install, rollback and the full test list live in
[`island-qml/INSTALL.md`](island-qml/INSTALL.md). Feature notes are in [`docs/`](docs/), and
[`docs/history/`](docs/history/) keeps the original specs and verification records.

## Layout

| Path | What it is |
| --- | --- |
| `core/` | Rust library crate (`monolith_core`): state machine, services, integrations, the IPC contract. No UI toolkit. |
| `island-qml/` | The app: a Qt 6 / QML front end on top of `core`, bridged with cxx-qt. |
| `island/plasma-anchor/` | The Plasma widget that draws the notch and tells the island where to sit. |
| `island/qmltests/` | Offscreen QML tests for the notch widget. |
| `scripts/` | `precheck.sh` (all local gates) and helpers. |

## The state path

Island state (`IslandState`: revision, mode, view, hover cause, DND, unread count, terminal
and game-mode flags) has one owner, and every change
flows through the same five stops:

1. **Reducer**: `core/src/state/machine.rs`. Pure: takes an `Intent`, the settings and a
   caller-injected clock, and returns `Effect`s. No I/O, no sleeping, no toolkit.
2. **Actor**: `core/src/state/actor.rs`. A bounded single-owner task that holds the
   `Machine`. Everything else talks to it through `Handle` (`dispatch`, `dispatch_ui`,
   `try_dispatch`, `settings`, `tick`, `state`).
3. **Effect sink**: `QmlActorSink` in `island-qml/src/host.rs`. Implements the actor's
   `Sink` trait and turns effects into actions: emit the state event, pause the clipboard,
   request focus, emit a cue, quit, restart the terminal.
4. **Event bus**: `island-qml/src/events.rs`. Routes events to the installed sink, or
   buffers up to 256 early ones until the QML `Backend` attaches.
5. **Qt bridge**: `island-qml/src/bridge.rs`. Installs the event sink that hops onto the Qt
   GUI thread, updates the `Shell` and `Theme` singletons, drives the shell animator
   (`island-qml/src/shell.rs`), and applies the input region and blur mask
   (`apply_region_via_qt`).

### Publish before effects

The actor publishes the new state to its `watch` channel **before** it hands the effects to
the sink (`publish(&latest, …)` runs before `sink.apply(…)` in both the request path and the
timer-tick path). So anyone who has seen an event carrying revision `rev` can call
`Handle::state()` and never get an older value. The actor test
`assert_eq!(handle.state(), changed.state, "published before the sink")` pins this down.

`publish` only sends when the state actually changed, because each publication rewrites the
status file and wakes its watchers.

If the sink fails, the actor logs it and returns the error to the caller, but keeps running:
a dead actor would freeze the island until a restart.

### Why `dispatch_ui` withholds `PlayClick`

`Handle::dispatch_ui` is `dispatch` with `ui_origin = true`. For those requests the actor
drops `Effect::PlayClick` before calling the sink (`effects.retain(|e| *e != Effect::PlayClick)`).
The reason: a click in the UI gives its own feedback, so a second cue from the actor would
double the sound. Intents that start in Rust (the panel socket, the tray) go through
`dispatch` or `try_dispatch` and keep their cue.

`dispatch_ui` is used by the `island_dispatch` command (`core/src/commands/shared.rs`, which
QML calls) and by the Do Not Disturb toggle in `core/src/integrations/toggles/service.rs`.

In the Qt app, the tick itself lives in `core/src/services/click_sound.rs`. `QmlActorSink`
plays it for `PlayClick` (and still emits the `island-cue` event). UI controls call
`Shell.play_click`: `ButtonFeedback`, `SettingsButton` and `SettingsSwitch` do it on press,
and Rust checks the `clickSounds` setting. Test instances never play it.

### Off the main path

- `Handle::try_dispatch` is a non-blocking enqueue for the panel socket thread. It never
  waits on the actor and returns `Busy` when the queue (`CAPACITY = 256`) is full.
- `apply_region_via_qt` keeps a single pending region (`PENDING_QT_REGION`): producers
  replace the payload instead of queueing frames, so the geometry worker never waits on Qt.
  On the GUI thread it applies the region synchronously, so the KWin blur arrives with the
  first visible frame rather than after it.

## The contract path

Commands, events and their types are declared once in Rust and shared with QML through
a generated JSON file:

1. `core/src/contract/registry.rs` is the canonical registry. `export_contract_json()`
   renders it as JSON.
2. `island-qml/assets/contract.json` is the checked-in output. **Do not edit it by hand.**
3. `island-qml/build.rs` reads that file and generates `contract_generated.rs` (included by
   `island-qml/src/events.rs`), which gives each event its `WIRE_NAME`.

To regenerate after changing a contract, run the ignored test:

```sh
cd core && cargo test --locked --lib export_contract_json_file -- --ignored
```

`contract_json_matches_core_types` in `island-qml/src/tests.rs` fails if the checked-in JSON
drifts from `core`.

## Tests and gates

- **Core**: `core/tests/units`, `core/tests/services`, plus in-crate `#[cfg(test)]` modules.
  Service tests use private sockets, `dbus-daemon` and PTYs under `TMPDIR=/tmp`.
- **island-qml**: `cargo test` (including the contract check above).
- **QML**: offscreen `qmltestrunner` over `island/qmltests` and `island-qml/qml/tests/views`.
- **JS / Python**: `island-qml/probe/p8live/run-model-tests.sh` and `island/tests`.

`scripts/precheck.sh` runs every gate in one pass, at low CPU/IO priority by default:

| Step | Command |
| --- | --- |
| `core-test` | `cargo test --features test-probes --lib --test units --test services` |
| `core-clippy` | `cargo clippy --features test-probes --all-targets -- -D warnings` |
| `qml-test` | `cargo test --features test-probes` in `island-qml` |
| `qml-clippy` | `cargo clippy --features test-probes --all-targets -- -D warnings` in `island-qml` |
| `node-models` | P8 JS model tests |
| `qml`, `qml-views` | offscreen `qmltestrunner` |
| `cutover` | fake-HOME install/rollback/status tests |
| `py-tests` | `island/tests` |
| `secrets` | `scripts/check-secrets.sh` on staged content |

`--fast` skips the four Rust steps. There is no CI workflow in this repository, so
`precheck.sh` is the gate. It does not run `cargo fmt --check`.

`core` and `island-qml` set `clippy::unwrap_used` and `clippy::expect_used` to `warn`, so
with `-D warnings` an unwrap in non-test code fails the clippy step. Test modules opt out
with `#[cfg(test)] #[allow(...)]`.

Checks that need the real desktop (blur pixels, refresh pacing, fractional scaling,
multi-monitor, the real `hermes` CLI in the terminal) are listed under "UNVERIFIED" in
[`island-qml/INSTALL.md`](island-qml/INSTALL.md).
