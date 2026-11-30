pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// `--test-mode p8-render` with the scratch parity-plan.json: P9a parity capture driver (QML side). Runs only in the private harness.
//
// Reads the plan with a synchronous file XHR (needs QML_XHR_ALLOW_FILE_READ=1), then for every plan state:
//   1. resets the scene, injects fixtures (the P6 / P8 ones, no real helpers are involved), opens the view,
//   2. waits until the shell is settled and the view reports ready,
//   3. grabs the window to `<out>/<id>.png`, hides every text item (opacity 0) and grabs `<id>.notext.png`
//      so the real background behind each text can be reconstructed,
//   4. prints one `PARITY_META <json>` line (bbox, probes, scheme, ...). scripts/parity-qml.py collects them.
// Morph (`id: "morph"`) uses manual, fixed-step spring stepping (Main.qml `parityManual`) so the frames are
// deterministic: open-000.png ... open-600.png, close-000.png ... close-600.png.
// A failed state prints `{id, error}`; nothing is ever written under the wrong name.
Item {
    id: driver

    required property IslandSurface surface
    required property var noticeController
    required property var win

    property var plan: null
    property var captureStates: []
    property int index: -1
    property string phase: "boot"
    property int ticks: 0
    property int stable: 0
    property int rev: 1000
    property var cur: null
    property var recipe: null
    property var texts: []
    property var hidden: []

    property var viewData: null
    property var cmdPalette: null
    property var monitor: null
    property var processes: null
    property var updates: null
    property var ai: null
    property var live: null
    property var history: null
    property var settingsView: null
    property var syncedSettingsRef: null
    property var loadedSettings: null
    property var loadedLayout: null

    function refreshRefs() {
        cmdPalette = find(surface, it => it.fieldFocused !== undefined && typeof it.searchCommands === "function");
        monitor = byName("monitorView");
        processes = byName("processesView");
        updates = byName("updatesView");
        ai = byName("aiStatsView");
        live = byName("agentLiveCards");
        history = byName("agentHistoryCards");
        settingsView = find(surface, it => typeof it.jumpToSetting === "function");
        if (ai && plan.fixture && !ai.fixture)
            ai.fixture = plan.fixture.pull.ai_usage;
        if (settingsView && loadedSettings && syncedSettingsRef !== settingsView) {
            syncedSettingsRef = settingsView;
            settingsView.syncLocalFromSettings(loadedSettings);
        }
    }

    function inject() {
        refreshRefs();
        if (!plan.fixture)
            return;
        const agentRuns = byName("agentRunsView");
        for (const e of plan.fixture.events) {
            viewData.applyEvent(e.event, e.payload);
            if (e.event === "updates-changed" && updates)
                updates.apply(e.payload);
            if (e.event === "agents-changed" && agentRuns)
                agentRuns.apply(e.payload);
        }
        const pull = plan.fixture.pull;
        if (monitor) {
            for (const target of [monitor, processes]) {
                if (!target) continue;
                for (const it of target.children) {
                    if (it.command && pull[it.command] && it.samples !== undefined) {
                        it.active = false; // keep host hardware samples out of the capture
                        it.value = pull[it.command];
                        it.samples = 2;
                    }
                }
            }
        }
    }

    readonly property var morphTimes: [0, 80, 160, 240, 400, 600]

    function find(root, pred) {
        const stack = [root];
        while (stack.length) {
            const it = stack.pop();
            if (pred(it))
                return it;
            for (const c of it.children)
                stack.push(c);
        }
        return null;
    }
    function byName(name) {
        return find(surface, it => it.objectName === name);
    }
    function meta(obj) {
        console.log("PARITY_META " + JSON.stringify(obj));
    }
    function fail(message) {
        console.log("PARITY_FATAL " + message);
        win.parityManual = false;
        Backend.finish_test(false, "parity: " + message);
    }
    function outPath(name) {
        return plan.out + "/" + name;
    }
    function hex(c) {
        const h = v => ("0" + Math.round(v * 255).toString(16)).slice(-2);
        return "#" + h(c.r) + h(c.g) + h(c.b) + (c.a < 1 ? h(c.a) : "");
    }

    function readPlan() {
        const mode = String(Backend.test_mode);
        const path = mode.substring(mode.indexOf(":") + 1);
        const xhr = new XMLHttpRequest();
        xhr.open("GET", "file://" + path, false);
        xhr.send();
        if (!xhr.responseText)
            return null;
        return JSON.parse(xhr.responseText);
    }

    // ---- scene helpers ----------------------------------------------------------------------------------
    function bumpRev() {
        rev += 1;
        return rev;
    }
    function resetScene() {
        if (viewData) {
            viewData.popups = [];
            viewData.applyEvent("approval-changed", { rev: bumpRev(), waitingUnknown: false, prompt: null });
            if (viewData.launcher && viewData.launcher.editing)
                viewData.applyEvent("launcher-changed", { rev: bumpRev(), editing: false, items: viewData.launcher.items });
            viewData.autoclickerTab = "basic";
        }
        if (Shell.palette_open)
            Shell.report_palette_open(false);
        if (noticeController.errorText)
            noticeController.clearError();
        if (monitor && monitor.processes)
            monitor.processes = false;
        if (ai && ai.usage)
            ai.usage = false;
    }

    function openView(view, opts) {
        const o = opts || {};
        let applied = false;
        return {
            settle: o.settle || 3,
            setup: function () {
                applied = false;
                if (Shell.mode !== "large")
                    Shell.pin_island();
                if (Shell.view !== view)
                    Shell.select_view(view);
                driver.refreshRefs();
                if (Shell.view === view && (!o.needsRef || o.needsRef())) {
                    applied = true;
                    driver.inject();
                    if (o.setup)
                        o.setup();
                }
            },
            ready: function () {
                if (Shell.mode !== "large" || Shell.view !== view || Shell.animating)
                    return false;
                if (!applied) {
                    if (o.needsRef && !o.needsRef())
                        return false;
                    applied = true;
                    driver.inject();
                    if (o.setup)
                        o.setup();
                }
                return !o.ready || o.ready();
            }
        };
    }
    function appsView(view, tab) {
        return openView(view, {
            setup: function () {
                driver.inject();
                driver.viewData.autoclickerTab = tab || "basic";
            },
            ready: function () {
                return driver.viewData.mixer !== null || view !== "mixer";
            }
        });
    }
    function settingsJump(row) {
        return openView("settings", {
            settle: 6,
            needsRef: function () {
                return Boolean(driver.settingsView);
            },
            setup: function () {
                reinject.row = row;
                reinject.restart();
            },
            ready: function () {
                return !reinject.running;
            }
        });
    }

    function makeRecipe(st) {
        const id = st.id;
        const view = st.view || id;
        switch (id) {
        case "pill":
            return {
                settle: 6,
                setup: function () {
                    Shell.collapse();
                },
                ready: function () {
                    return Shell.mode === "still" && !Shell.animating;
                }
            };
        case "hover":
            return {
                settle: 6,
                setup: function () {
                    Shell.collapse();
                    driver.noticeController.dispatch({ type: "pointerEnter" });
                },
                ready: function () {
                    return Shell.mode === "hover" && !Shell.animating && driver.noticeController.target === "terminal";
                }
            };
        case "palette":
            return openView("terminal", {
                needsRef: function () {
                    Shell.report_palette_open(true);
                    return Boolean(driver.cmdPalette);
                },
                setup: function () {
                    Shell.report_palette_open(true);
                },
                ready: function () {
                    return driver.cmdPalette && driver.cmdPalette.open;
                }
            });
        case "side-buttons":
        case "topline":
            // side buttons / topline are shell chrome: captured over the launcher page
            return openView("launcher");
        case "notifications":
            return openView("notifications", {
                settle: 12,
                setup: function () {
                    reinject.row = "";
                    reinject.restart();
                },
                ready: function () {
                    return !reinject.running;
                }
            });
        case "mixer":
        case "brightness":
        case "downloads":
        case "shelf":
        case "controls":
            return appsView(id);
        case "autoclicker":
            return appsView("autoclicker", st.advanced ? "advanced" : "basic");
        case "settings":
            return openView("settings", { settle: 8 });
        case "layout-editor":
            return settingsJump("sideButtons");
        case "schemes":
            return settingsJump("scheme");
        case "monitor":
            return openView("monitor", {
                needsRef: function () {
                    return Boolean(driver.monitor);
                },
                ready: function () {
                    return driver.monitor && driver.monitor.hasSample;
                }
            });
        case "processes":
            return openView("monitor", {
                needsRef: function () {
                    return Boolean(driver.monitor);
                },
                setup: function () {
                    if (driver.monitor)
                        driver.monitor.processes = true;
                },
                ready: function () {
                    return driver.monitor && driver.monitor.hasSample && driver.processes && driver.processes.rows.length > 0 && driver.processes.active;
                }
            });
        case "updates":
            return openView("updates", {
                needsRef: function () {
                    return Boolean(driver.updates);
                },
                setup: function () {
                    if (!driver.updates)
                        return;
                    driver.updates.apply({ rev: 100, backend: "pacman", available: true, error: null, stale: false,
                        count: 2, repoCount: 1, aurCount: 1, ageSecs: 30, needsReboot: true, items: [
                            { name: "fixture-repo", oldVersion: "1.2.3", newVersion: "1.3.0", source: "repo", ignored: false, arch: null },
                            { name: "fixture-aur", oldVersion: "2.0.0", newVersion: "2.0.1", source: "aur", ignored: true, arch: null }
                        ] });
                },
                ready: function () {
                    return driver.updates && driver.updates.snapshot && driver.updates.snapshot.count === 2;
                }
            });
        case "ai":
            return openView("ai", {
                settle: 6,
                needsRef: function () {
                    return Boolean(driver.ai);
                },
                setup: function () {
                    if (driver.ai)
                        driver.ai.usage = true;
                },
                ready: function () {
                    return driver.history && driver.history.visible;
                }
            });
        case "agents":
            return openView("agents", { settle: 6 });
        case "claude-code":
            return openView("ai", {
                settle: 6,
                needsRef: function () {
                    return Boolean(driver.ai);
                },
                setup: function () {
                    if (driver.ai) {
                        driver.ai.usage = false;
                        driver.ai.scrollToEnd();
                    }
                },
                ready: function () {
                    return driver.live && driver.live.visible;
                }
            });
        case "error":
            return openView("launcher", {
                setup: function () {
                    driver.noticeController.fail({ message: "Fixture: Could not read the local snapshot" });
                },
                ready: function () {
                    return driver.noticeController.errorText.length > 0;
                }
            });
        case "terminal":
        case "voice":
            return openView("terminal", { settle: 30 });
        default:
            return openView(view);
        }
    }

    // ---- gathering --------------------------------------------------------------------------------------
    function clipRect(it, r) {
        // intersect r (scene coords) with every clipping ancestor
        let p = it.parent;
        while (p && r.w > 0 && r.h > 0) {
            if (p.clip === true) {
                const o = p.mapToItem(null, 0, 0);
                const x0 = Math.max(r.x, o.x);
                const y0 = Math.max(r.y, o.y);
                const x1 = Math.min(r.x + r.w, o.x + p.width);
                const y1 = Math.min(r.y + r.h, o.y + p.height);
                r = { x: x0, y: y0, w: Math.max(0, x1 - x0), h: Math.max(0, y1 - y0) };
            }
            p = p.parent;
        }
        return r;
    }
    function effOpacity(it) {
        let o = 1.0;
        for (let p = it; p; p = p.parent)
            o *= p.opacity;
        return o;
    }
    function collectTexts() {
        const probes = [];
        const items = [];
        const stack = [surface];
        const winW = win.width;
        const winH = win.height;
        while (stack.length) {
            const it = stack.pop();
            for (const c of it.children)
                stack.push(c);
            if (typeof it.contentWidth !== "number" || typeof it.text !== "string" || it.text.length === 0)
                continue;
            if (!it.visible || it.width <= 0 || it.height <= 0)
                continue;
            const eo = effOpacity(it);
            if (eo < 0.02)
                continue;
            const cw = Math.min(it.contentWidth, it.width);
            const ch = Math.min(it.contentHeight, it.height);
            const ha = it.horizontalAlignment;
            const va = it.verticalAlignment;
            const dx = ha === 4 ? (it.width - cw) / 2 : (ha === 2 ? it.width - cw : 0);
            const dy = va === 128 ? (it.height - ch) / 2 : (va === 64 ? it.height - ch : 0);
            const o = it.mapToItem(null, dx, dy);
            let r = clipRect(it, { x: o.x, y: o.y, w: cw, h: ch });
            r = { x: Math.max(0, r.x), y: Math.max(0, r.y), w: Math.min(r.x + r.w, winW) - Math.max(0, r.x), h: Math.min(r.y + r.h, winH) - Math.max(0, r.y) };
            if (r.w <= 0 || r.h <= 0)
                continue;
            const base = it.mapToItem(null, 0, it.baselineOffset);
            probes.push({
                x: Math.round(r.x * 10) / 10, y: Math.round(r.y * 10) / 10, w: Math.round(r.w * 10) / 10, h: Math.round(r.h * 10) / 10,
                baseline: Math.round(base.y * 10) / 10,
                text: it.text.length > 48 ? it.text.substring(0, 48) : it.text,
                color: driver.hex(it.color), opacity: Math.round(eo * 1000) / 1000,
                px: it.font.pixelSize > 0 ? it.font.pixelSize : Math.round(it.font.pointSize * 4 / 3 * 10) / 10,
                weight: it.font.weight, family: it.font.family,
                role: it.objectName !== "" ? it.objectName : (it.activeFocus !== undefined && it.readOnly !== undefined ? "input" : "text")
            });
            items.push(it);
            if (probes.length >= 2000)
                break;
        }
        // stable reading order
        const order = probes.map((p, i) => i).sort((a, b) => (probes[a].y - probes[b].y) || (probes[a].x - probes[b].x));
        return { probes: order.map(i => probes[i]), items: order.map(i => items[i]) };
    }
    function describe(st, fileName, texts) {
        const frame = Shell.frame_stats_json ? undefined : undefined;
        const m = {
            id: st.id,
            view: Shell.view,
            mode: Shell.mode,
            scheme: Theme.scheme_id,
            file: fileName,
            notext: st.id + ".notext.png",
            window: { w: win.width, h: win.height, dpr: win.screen ? win.screen.devicePixelRatio : 1, offset: null },
            bbox: [Math.round(Shell.panel_x), Math.round(Shell.panel_y), Math.round(Shell.panel_w), Math.round(Shell.panel_h)],
            panel: { x: Shell.panel_x, y: Shell.panel_y, w: Shell.panel_w, h: Shell.panel_h },
            probes: texts.probes,
            textCount: texts.probes.length
        };
        if (texts.probes.length)
            m.baseline = texts.probes[0].baseline;
        return m;
    }

    function capture() {
        const st = cur;
        const t = collectTexts();
        const m = describe(st, st.id + ".png", t);
        if (!Shell.grab_window_png(outPath(st.id + ".png"))) {
            meta({ id: st.id, error: "grab_window_png failed" });
            advance();
            return;
        }
        texts = t.items;
        hidden = texts.map(it => it.opacity);
        for (const it of texts)
            it.opacity = 0;
        capturePending.meta = m;
        capturePending.restart();
    }
    Timer {
        id: capturePending
        property var meta: null
        interval: 120
        onTriggered: {
            const ok = Shell.grab_window_png(driver.outPath(driver.cur.id + ".notext.png"));
            for (let i = 0; i < driver.texts.length; ++i)
                driver.texts[i].opacity = driver.hidden[i];
            driver.texts = [];
            driver.hidden = [];
            if (!ok)
                meta.notext = null;
            if (driver.plan.settingsRects === true && driver.cur.id === "settings") {
                settingsRectProbe.begin(meta);
            } else {
                driver.meta(meta);
                driver.advance();
            }
        }
    }

    // Opt-in, packaged Settings geometry readback. Never visits tabs in the
    // ordinary capture path. Wait for populated, unchanged layouts across frames.
    FrameAnimation {
        id: settingsRectProbe
        running: false
        readonly property var tabs: ["general", "appearance", "notch", "companion", "notifications", "apps", "terminal", "advanced"]
        property int page: 0
        property double deadline: 0
        property string previous: ""
        property var pages
        property var captureMeta

        function begin(m) {
            captureMeta = m;
            page = 0;
            pages = {};
            previous = "";
            deadline = Date.now() + 10000;
            driver.settingsView.selectTab(tabs[page]);
            running = true;
        }
        function rect(item) {
            const p = item.mapToItem(null, 0, 0);
            return [p.x - origin.x, p.y - origin.y, item.width, item.height];
        }
        property point origin
        readonly property var bespokeLabels: ({
            "Show notch on every monitor": "everyMonitor", "Notch monitors": "notchMonitors",
            "Pulse while waiting": "waitingPulse", "Hover peek": "hoverPeek", "File-copy progress": "copyProgress",
            "Drop shelf": "shelfEnabled", "Shelf size": "shelfMaxItems", "Remove after dragging out": "shelfRemoveAfterDrag",
            "Notch colour": "notchColor", "Notch width": "notchWidth", "Notch border": "notchBorder",
            "Notch border colour": "notchBorderColor", "Border opacity": "notchBorderOpacity", "Border thickness": "notchBorderWidth",
            "Companion": "companion", "Companion character": "companionCharacter", "Reactive companion": "companionReactive",
            "Companion monitor": "companionMonitor", "Export settings": "exportSettings", "Import settings": "importSettings"
        })
        function walk(item, result) {
            if (!item.visible) return;
            if (item.modelData?.tab === tabs[page] && item.item) {
                if (item.modelData.id === "layoutEditor") {
                    if (item.item.geometry) {
                        const cards = item.item.children.filter(c => c.visible && c.implicitHeight > 0);
                        const keys = [["Layout editor", "sideButtons"], ["Island size", "islandSize"]];
                        for (let i = 0; i < Math.min(cards.length, 2); ++i) {
                            const box = rect(cards[i]);
                            result.cards.push([keys[i][0], box]);
                            const controls = (cards[i].geometryParts ?? []).filter(c => c.visible)
                                .map(c => [c.objectName, rect(c)]);
                            result.rows[keys[i][1]] = {rect: box, label: null, controls};
                        }
                    }
                } else {
                    result.cards.push([item.modelData.title, rect(item.item)]);
                }
            }
            if (item.rId !== undefined && item.geometryLabel) {
                const controls = [];
                for (const child of item.geometryControls.filter(c => c.visible)) {
                    if (child.showOutput !== undefined) {
                        controls.push(["pill-range", rect(child.children[0])]);
                        if (child.showOutput) controls.push(["", rect(child.children[1])]);
                    } else {
                        controls.push([child.objectName, rect(child)]);
                    }
                }
                result.rows[item.rId] = {rect: rect(item), label: rect(item.geometryLabel), controls};
            } else if (item.rId !== undefined) {
                const body = item.rowSpec ? item.children.find(c => c.height > 1) : item;
                const inner = item.rowSpec ? body?.children.find(c => c.spacing !== undefined) : null;
                const line = inner?.children[0] ?? item;
                const label = line?.children[0], loader = line?.children[1];
                const control = item.rowSpec ? loader?.item : loader;
                const controls = [];
                if (control?.visible) {
                    if (control.showOutput !== undefined && control.children.length >= 2) {
                        controls.push(["pill-range", rect(control.children[0])]);
                        if (control.showOutput) controls.push(["", rect(control.children[1])]);
                    } else {
                        controls.push([String(control).split("(")[0], rect(control)]);
                    }
                } else if (inner && !line?.visible) {
                    const editor = inner.children.find(c => c.visible && c.item)?.item;
                    if (editor) controls.push([String(editor).split("(")[0], rect(editor)]);
                }
                result.rows[item.rId] = {rect: rect(item), label: label?.visible ? rect(label) : null, controls};
            }
            const children = item.children.filter(c => c.visible);
            const label = children[0];
            const bespokeKey = bespokeLabels[label?.text ?? label?.children[0]?.text];
            const looksLikeRow = String(item).startsWith("QQuickRowLayout") || bespokeKey === "companionCharacter";
            if (item.rId === undefined && looksLikeRow && bespokeKey && children.length >= 1 && !result.rows[bespokeKey]) {
                const controls = [];
                for (const child of children.slice(1)) {
                    if (child.showOutput !== undefined) {
                        controls.push(["pill-range", rect(child.children[0])]);
                        if (child.showOutput) controls.push(["", rect(child.children[1])]);
                    } else {
                        controls.push([child.objectName, rect(child)]);
                    }
                }
                result.rows[bespokeKey] = {rect: rect(item), label: rect(label), controls};
            }
            for (const child of item.children) walk(child, result);
        }
        onTriggered: {
            const view = driver.settingsView;
            if (Date.now() >= deadline) {
                running = false;
                driver.fail("Settings geometry did not settle: " + tabs[page]);
                return;
            }
            if (Shell.animating || !view || view.currentTab !== tabs[page] || !driver.loadedSettings) return;
            const p = view.mapToItem(null, 0, 0);
            // SettingsView starts after the app-stack's 6px horizontal / 4px top inset.
            origin = Qt.point(p.x + 6, p.y + 4);
            const result = {cards: [], rows: {}};
            walk(view, result);
            if (!result.cards.length || result.cards.some(c => c[1][3] <= 0) || !Object.keys(result.rows).length) return;
            if (view.currentTab === "appearance") {
                const scheme = driver.find(view, c => c.catalog !== undefined && c.communitySchemes !== undefined);
                if (!scheme?.catalog?.length || result.cards.length !== 6) return;
            }
            if (["notch", "companion", "advanced"].includes(view.currentTab)) {
                if (view.outputs === null) return;
                result.outputs = view.outputs;
            }
            if (view.currentTab === "terminal" && view.fonts === null) return;
            const snapshot = JSON.stringify(result);
            if (snapshot !== previous) {
                previous = snapshot;
                return;
            }
            pages[tabs[page]] = result;
            if (++page < tabs.length) {
                deadline = Date.now() + 10000;
                previous = "";
                view.selectTab(tabs[page]);
            } else {
                running = false;
                captureMeta.settingsRects = pages;
                driver.meta(captureMeta);
                driver.advance();
            }
        }
    }

    // ---- state machine ----------------------------------------------------------------------------------
    function advance() {
        index += 1;
        if (index >= captureStates.length) {
            phase = "measure";
            ticks = 0;
            measure.begin();
            return;
        }
        cur = captureStates[index];
        resetScene();
        if (cur.id === "morph") {
            phase = "morph-start";
            ticks = 0;
            morphTask.begin();
            return;
        }
        recipe = makeRecipe(cur);
        const missing = recipe.needs;
        recipe.setup();
        inject();
        phase = "wait";
        ticks = 0;
        stable = 0;
    }
    function bootReady() {
        viewData = find(surface, it => it.autoclickerTab !== undefined);
        refreshRefs();
        if (!viewData)
            return false;
        viewData.call("settings_get", {}, function(ok, data) {
            if (ok) driver.loadedSettings = data;
        });
        viewData.call("layout_get", {}, function(ok, data) {
            if (ok) driver.loadedLayout = data;
        });
        inject();
        if (ai && plan.fixture)
            ai.fixture = plan.fixture.pull.ai_usage;
        return true;
    }

    Timer {
        id: tick
        interval: 50
        repeat: true
        running: false
        onTriggered: {
            driver.ticks += 1;
            switch (driver.phase) {
            case "boot":
                if (driver.ticks === 1) {
                    if (driver.plan.scheme && Theme.scheme_id !== driver.plan.scheme)
                        Theme.select_scheme(driver.plan.scheme);
                }
                if (driver.ticks < 14)
                    return;
                if (Theme.scheme_id !== driver.plan.scheme && driver.ticks < 100)
                    return;
                if (!driver.viewData && !driver.bootReady()) {
                    driver.fail("shell objects not found (viewData)");
                    return;
                }
                if (!driver.loadedSettings || !driver.loadedLayout) {
                    if (driver.ticks > 80) driver.fail("settings/layout readback did not complete");
                    return;
                }
                driver.viewData.settings = driver.loadedSettings;
                driver.settingsView?.syncLocalFromSettings(driver.loadedSettings);
                console.log("PARITY_FIXTURE " + JSON.stringify([driver.loadedSettings, driver.loadedLayout]));
                console.log("PARITY_BOOT scheme=" + Theme.scheme_id + " window=" + driver.win.width + "x" + driver.win.height);
                driver.phase = "idle";
                driver.advance();
                break;
            case "wait":
                driver.refreshRefs();
                if (driver.recipe.ready() && !Shell.animating)
                    driver.stable += 1;
                else
                    driver.stable = 0;
                if (driver.stable >= driver.recipe.settle) {
                    driver.phase = "capture";
                    driver.capture();
                    driver.phase = "capturing";
                } else if (driver.ticks > 140) {
                    driver.meta({ id: driver.cur.id, error: "not ready after 7s (view=" + Shell.view + " mode=" + Shell.mode + " animating=" + Shell.animating + ")" });
                    driver.advance();
                }
                break;
            default:
                break;
            }
        }
    }

    // Row jumps in Settings are applied a beat after the view is open (the page loads its sections first).
    Timer {
        id: reinject
        property string row: ""
        interval: 700
        onTriggered: {
            driver.refreshRefs();
            if (row === "") {
                driver.inject();
            } else if (driver.settingsView) {
                if (typeof driver.settingsView.scrollToSetting === "function")
                    driver.settingsView.scrollToSetting(row, false);
                else
                    driver.settingsView.jumpToSetting(row); // compatibility until lane BC lands
            } else {
                restart();
            }
        }
    }

    // ---- morph ------------------------------------------------------------------------------------------
    QtObject {
        id: morphTask
        property string kind: "open"
        property int waited: 0
        property var startFrame: null
        property var out: ({ open: {}, close: {} })
        function begin() {
            kind = "open";
            out = { open: {}, close: {}, stepMs: 5 };
            morphStart.restart();
        }
    }
    Timer {
        // 1) bring the shell to the right start state (manual stepping, no wall clock)
        id: morphStart
        interval: 30
        repeat: true
        property int n: 0
        property bool issued: false
        function restart() {
            n = 0;
            issued = false;
            driver.surface.captureMorphMs = -1;
            driver.win.parityManual = true;
            if (morphTask.kind === "open") {
                resetOnce();
                Shell.select_view("terminal");
                Shell.collapse();
            } else {
                if (Shell.mode !== "large")
                    Shell.pin_island();
            }
            start();
        }
        function resetOnce() {
            if (Shell.palette_open)
                Shell.report_palette_open(false);
        }
        onTriggered: {
            n += 1;
            const open = morphTask.kind === "open";
            if (!issued) {
                Shell.step(0.016);
                // wait for the start state to settle, then fire the action
                const settled = open ? (Shell.mode === "still" && !Shell.animating) : (Shell.mode === "large" && !Shell.animating);
                if (settled && n > 6) {
                    const name = (open ? "open" : "close") + "-000.png";
                    morphTask.startFrame = {
                        file: Shell.grab_window_png(driver.outPath(name)) ? name : null,
                        actualMs: 0, mode: Shell.mode, view: Shell.view,
                        panel: [Math.round(Shell.panel_x), Math.round(Shell.panel_y), Math.round(Shell.panel_w), Math.round(Shell.panel_h)],
                        animating: false
                    };
                    issued = true;
                    n = 0;
                    if (open)
                        Shell.pin_island();
                    else
                        Shell.collapse();
                }
                if (n > 400) {
                    stop();
                    driver.win.parityManual = false;
                    driver.meta({ id: "morph", error: "start state never settled (" + morphTask.kind + ")" });
                    driver.advance();
                }
                return;
            }
            // action issued: wait until the animator reports it moving
            if (Shell.animating || n > 60) {
                stop();
                if (!Shell.animating) {
                    driver.win.parityManual = false;
                    driver.meta({ id: "morph", error: "shell never started animating (" + morphTask.kind + ")" });
                    driver.advance();
                    return;
                }
                driver.runMorph();
            }
        }
    }
    function runMorph() {
        const kind = morphTask.kind;
        const stepS = 0.005;
        let elapsedMs = 0;
        const files = { "0": morphTask.startFrame };
        const referenceTimes = driver.plan.morphTimes?.[kind] || ({});
        const ordered = morphTimes.filter(target => target > 0).map(target => ({ target: target,
            ms: Math.max(0, Math.round((referenceTimes[String(target)] ?? target) / 5) * 5) }));
        ordered.sort((a, b) => a.ms - b.ms);
        for (const sample of ordered) {
            const target = sample.target;
            while (elapsedMs < sample.ms) {
                Shell.step(stepS);
                elapsedMs += 5;
            }
            driver.surface.captureMorphMs = elapsedMs;
            const name = kind + "-" + ("000" + target).slice(-3) + ".png";
            const ok = Shell.grab_window_png(outPath(name));
            files[String(target)] = {
                file: ok ? name : null, actualMs: elapsedMs, mode: Shell.mode, view: Shell.view,
                panel: [Math.round(Shell.panel_x), Math.round(Shell.panel_y), Math.round(Shell.panel_w), Math.round(Shell.panel_h)],
                animating: Shell.animating
            };
        }
        morphTask.out[kind] = files;
        driver.surface.captureMorphMs = -1;
        // run it out so the next phase starts settled
        for (let i = 0; i < 600 && Shell.animating; ++i)
            Shell.step(0.016);
        if (kind === "open") {
            morphTask.kind = "close";
            morphStart.restart();
            return;
        }
        win.parityManual = false;
        // morph.png: the fully open frame, so the comparator has the id.png convention too
        const m = {
            id: "morph", file: "open-600.png", view: Shell.view, mode: Shell.mode, scheme: Theme.scheme_id,
            window: { w: win.width, h: win.height, dpr: win.screen ? win.screen.devicePixelRatio : 1, offset: null },
            bbox: morphTask.out.open["600"].panel, times: morphTimes, stepMs: 5, open: morphTask.out.open, close: morphTask.out.close,
            note: "fixed 5 ms spring steps (manual); frames are deterministic, not wall-clock"
        };
        meta(m);
        advance();
    }

    // ---- measurements: idle windows are sampled externally by scripts/parity-qml.py (PARITY_IDLE markers) -
    QtObject {
        id: measure
        property int step: 0
        property var frames: ({})
        function begin() {
            step = 0;
            if (driver.plan) {
                driver.plan.fixture = null;
                driver.plan.states = [];
            }
            driver.monitor = null;
            driver.processes = null;
            driver.updates = null;
            driver.ai = null;
            driver.live = null;
            driver.history = null;
            driver.settingsView = null;
            driver.syncedSettingsRef = null;
            driver.cmdPalette = null;
            driver.recipe = null;
            driver.cur = null;
            driver.texts = [];
            driver.hidden = [];
            driver.loadedSettings = null;
            driver.loadedLayout = null;
            if (!driver.plan.measure) {
                driver.finish();
                return;
            }
            driver.win.parityManual = false;
            Shell.collapse();
            measureTimer.restart();
        }
    }
    Timer {
        id: measureTimer
        interval: 1000
        repeat: true
        property int waited: 0
        property string name: ""
        onTriggered: {
            waited += 1;
            switch (measure.step) {
            case 0: // closed: wait to settle (10s after view tour so delayed release completes), then idle window
                if (Shell.mode === "still" && !Shell.animating) {
                    if (waited === 1 || (driver.captureStates.length > 0 && waited === 6))
                        Shell.release_caches();
                    if (waited >= (driver.captureStates.length > 0 ? 10 : 3)) {
                        measure.step = 1;
                        waited = 0;
                        console.log("PARITY_IDLE begin closed");
                    }
                }
                break;
            case 1:
                if (waited >= driver.plan.measure.idleSec) {
                    console.log("PARITY_IDLE end closed");
                    measure.step = 2;
                    waited = 0;
                    Shell.reset_frame_stats();
                    Shell.pin_island();
                    Shell.select_view("terminal");
                }
                break;
            case 2: // realtime open: frame times
                if (Shell.mode === "large" && !Shell.animating && waited >= 2) {
                    measure.frames.open = JSON.parse(Shell.frame_stats_json());
                    measure.step = 3;
                    waited = 0;
                    console.log("PARITY_IDLE begin open");
                }
                break;
            case 3:
                if (waited >= driver.plan.measure.idleSec) {
                    console.log("PARITY_IDLE end open");
                    measure.step = 4;
                    waited = 0;
                    Shell.reset_frame_stats();
                    Shell.collapse();
                }
                break;
            case 4: // realtime close: frame times
                if (Shell.mode === "still" && !Shell.animating && waited >= 2) {
                    measure.frames.close = JSON.parse(Shell.frame_stats_json());
                    measure.step = 5;
                    stop();
                    driver.finish();
                }
                break;
            default:
                break;
            }
        }
    }
    function finish() {
        const f = measure.frames;
        const sum = s => s ? { count: s.count, avgMs: s.avgDeltaMs, maxMs: s.maxDeltaMs, deltasMs: s.deltasMs } : null;
        console.log("PARITY_FRAMES " + JSON.stringify({ open: sum(f.open), close: sum(f.close) }));
        console.log("PARITY_DONE");
        Backend.finish_test(true, "parity capture complete");
    }

    Component.onCompleted: {
        if (!plan || !plan.out || !plan.states) {
            fail("plan unreadable (QML_XHR_ALLOW_FILE_READ=1 and parity-plan.json in cwd)");
            return;
        }
        captureStates = plan.states;
        tick.start();
    }
}
