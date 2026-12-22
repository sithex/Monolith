# Monolith architecture

A short map of how Monolith is put together. Install and rollback live in
[`island-qml/INSTALL.md`](island-qml/INSTALL.md). Feature notes are in [`docs/`](docs/), and
[`docs/history/`](docs/history/) keeps the original specs and verification records.

## Layout

| Path | What it is |
| --- | --- |
| `core/` | Rust library crate (`monolith_core`): state machine, services, integrations, the IPC contract. No UI toolkit. |
| `island-qml/` | The app: a Qt 6 / QML front end on top of `core`, bridged with cxx-qt. |
| `island/plasma-anchor/` | The Plasma widget that draws the notch and tells the island where to sit. |
| `island/qmltests/` | Offscreen QML tests for the notch widget. |
| `hermes-plugin/habby-metrics/` | Optional Hermes plugin that writes the files the AI Agents Live page reads. Installed by hand. |
| `scripts/` | `precheck.sh` (the local gates) and helpers. |

## Start, stop and files

`island-qml/src/main.rs` resolves the paths, takes the instance locks, creates the Qt application
and `AppHost` (services, actor, region), loads `Main.qml`, then starts `NativeHost` (panel socket,
D-Bus, status file) and the KWin services (`island-qml/src/views/p8_kwin.rs`: game mode and the
companion's pointer feed). When the Qt loop ends it stops the KWin services first, then the QML
engine, then `AppHost`.

- Saved data: `~/.config/monolith` (`settings.json`, `layout.json`, `appearance.json`) and
  `~/.local/state/monolith` (everything else, and `status.json`). `core/src/data_dirs.rs` resolves
  them; absolute `XDG_CONFIG_HOME` / `XDG_STATE_HOME` move them. There is no fallback folder.
- Runtime files: `.island-data-overlay/` in the checkout holds the sockets, `click.wav` and the
  `island.lock` and `instance.lock` files. Another lock beside the state folder stops two
  checkouts from sharing the same saved data (`core/src/singleton.rs`).
- The notch widget calls the island over D-Bus (`local.hermes.Monolith`). Only when that name has
  no owner does a click run the anchor helper's `launch`, which starts the island and pins it
  (`island/plasma-anchor/contents/ui/AnchorClient.qml`,
  `island-qml/scripts/anchor-client-qml.py`).

## The state path

Island state (`IslandState`: revision, mode, view, hover cause, DND, unread count, terminal,
game-mode and fullscreen flags) has one owner, and every change
flows through the same five stops:

1. **Reducer**: `core/src/state/machine.rs`. Pure: takes an `Intent`, the settings and a
   caller-injected clock, and returns `Effect`s. No I/O, no sleeping, no toolkit.
2. **Actor**: `core/src/state/actor.rs`. A bounded single-owner task that holds the
   `Machine`. Everything else talks to it through `Handle` (`dispatch`, `dispatch_ui`,
   `try_dispatch`, `settings`, `tick`, `state`, `snapshot`, `watch`). A `Snapshot` is the state
   plus its `Presentation`.
3. **Effect sink**: `QmlActorSink` in `island-qml/src/host.rs`. Implements the actor's
   `Sink` trait and turns effects into actions: emit the state event (with what opened a side
   page), update the tray, pause the clipboard, request focus, play and emit a cue, quit,
   restart the terminal.
4. **Event bus**: `island-qml/src/events.rs`. Routes events to the installed sink, or
   buffers up to 256 early ones until the QML `Backend` attaches.
5. **Qt bridge**: `island-qml/src/bridge.rs` and `bridge/`. `backend.rs` installs the event sink
   that hops onto the Qt GUI thread and updates the `Shell` and `Theme` singletons. While the
   shell moves, `Main.qml` calls `Shell.step` once per frame; that advances the animator
   (`island-qml/src/shell.rs`) and hands its geometry to `AppHost::report_geometry`.

`AppHost::report_geometry` (`island-qml/src/host.rs`) is where every geometry report is applied.
It takes the region lock, refuses a report for another revision or mode than the current state,
applies the input region and blur mask (`apply_region_via_qt`), unlocks, and wakes the status
writer only if something changed. The `island_report_geometry` command calls the same method from
a worker thread.

### Publish before effects

The actor publishes the new state to its `watch` channel **before** it hands the effects to
the sink (`publish(&latest, …)` runs before `sink.apply(…)` in both the request path and the
timer-tick path). So anyone who has seen an event carrying revision `rev` can call
`Handle::state()` and never get an older value. No test checks that order from inside the sink:
the actor test with the message "published before the sink" looks after `dispatch` has returned.

`publish` only sends when the state actually changed, because each publication wakes its
watchers. One of them is the status writer (`island-qml/src/native_host.rs`), which merges bursts
into at most one write per 100 ms and also wakes every 2 s as a heartbeat.

If the sink fails, the actor keeps running, because a dead actor would freeze the island until a
restart. A failed request returns the error to its caller; a failed timer tick is only logged.

### Why `dispatch_ui` withholds `PlayClick`

`Handle::dispatch_ui` is `dispatch` with `ui_origin = true`. For those requests the actor
drops `Effect::PlayClick` before calling the sink (`effects.retain(|e| *e != Effect::PlayClick)`).
The reason: a click in the UI gives its own feedback, so a second cue from the actor would
double the sound. Intents that start in Rust (the panel socket, the tray) go through
`dispatch` or `try_dispatch` and keep their cue.

`dispatch_ui` is used by the `island_dispatch` command (`core/src/commands/shared.rs`) and by the
Do Not Disturb toggle in `core/src/integrations/toggles/service.rs`. The `Shell` methods QML calls
(`pin_island`, `collapse`, `select_view`) use plain `dispatch`.

In the Qt app, the tick itself lives in `core/src/services/click_sound.rs`. `QmlActorSink`
plays it for `PlayClick` (and still emits the `island-cue` event). UI controls call
`Shell.play_click`: `ButtonFeedback`, `SettingsButton` and `SettingsSwitch` do it on press,
and Rust checks the `clickSounds` setting unless the call passes `force`. Test instances never
play it.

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
   `island-qml/src/events.rs`): each event's `WIRE_NAME`, and the dispatch from command name to
   the adapters in `island-qml/src/commands.rs`.

Terminal output is outside it: it uses a hand-written event name (`TERMINAL_EVENT_NAME` in
`events.rs`).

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
- **Not in precheck or CI**, run by hand: `hermes-plugin/habby-metrics/tests/run_tests.py`,
  `island/plasma-anchor/tests`, `island-qml/qml/tests/p11m` and
  `island-qml/qml/notices/NoticeModel.test.mjs`.

`scripts/precheck.sh` runs these steps in one pass, at low CPU/IO priority by default:

| Step | Command |
| --- | --- |
| `fmt` | `cargo fmt --check` in `core`, `island-qml` and `island-qml/probe` |
| `core-test` | `cargo test --locked --features test-probes --lib --test units --test services` |
| `core-clippy` | `cargo clippy --locked --features test-probes --all-targets -- -D warnings` |
| `qml-test` | `cargo test --locked --features test-probes` in `island-qml` |
| `qml-clippy` | `cargo clippy --locked --features test-probes --all-targets -- -D warnings` in `island-qml` |
| `node-models` | P8 JS model tests |
| `qml`, `qml-views` | offscreen `qmltestrunner`, one process per file, eight at a time beside the other steps |
| `cutover` | fake-HOME install/rollback/status tests |
| `py-tests` | `island/tests` |
| `secrets` | `scripts/check-secrets.sh` on staged content |
| `secrets-all` | the same over the whole tree; a hit is a warning, not a failure |

`--only fmt,core-test` runs just those steps while iterating. `--fast` skips the four Rust
test and clippy steps.

CI (`.github/workflows/ci.yml`) runs `fmt`, the core clippy and tests (without the tests that need
a real PipeWire server) and the whole-tree secrets scan, where a hit fails. The Qt, QML and Plasma
checks run only in `precheck.sh`.

`core` and `island-qml` set `clippy::unwrap_used` and `clippy::expect_used` to `warn`, so
with `-D warnings` an unwrap in non-test code fails the clippy step. Tests opt out through
`core/clippy.toml` in `core` and with `#[allow(...)]` in `island-qml`.

Checks that need the real desktop (blur pixels, refresh pacing, fractional scaling,
multi-monitor, the real `hermes` CLI in the terminal) are listed under "UNVERIFIED" in
[`island-qml/INSTALL.md`](island-qml/INSTALL.md).
