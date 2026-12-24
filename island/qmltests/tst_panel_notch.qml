import QtQuick
import QtTest
import QtQuick.Window
import "../plasma-anchor/contents/ui" as Panel
import "../plasma-anchor/contents/ui/CopyProgress.js" as CopyProgress
import "../plasma-anchor/contents/ui/Shelf.js" as Shelf

TestCase {
    id: testCase
    name: "PanelNotch"
    width: 400
    height: 140
    visible: true
    when: windowShown
    Component {
        id: factory
        Panel.PanelPill { x: 100; y: 50; width: 144; height: 26; clockText: "11:59 PM"; dateText: "Sun, Nov 1" }
    }
    SignalSpy { id: clickSpy; signalName: "activated" }
    Component { id: anchorFactory; Panel.AnchorClient {} }

    function makeAnchor() {
        const calls = [];
        const launches = [];
        const appearances = [];
        const client = createTemporaryObject(anchorFactory, testCase, {
            callAnchor: (message, success, failure) => calls.push({message, success, failure}),
            sendLaunch: operation => launches.push(operation)
        });
        client.appearanceReceived.connect(reply => appearances.push(reply));
        return {client, calls, launches, appearances};
    }

    function test_anchor_late_success_cannot_replace_newer_appearance() {
        const anchor = makeAnchor();
        anchor.client.status();
        anchor.client.moved();
        const latest = {online: true, revision: 2};
        anchor.calls[1].success(JSON.stringify(latest));
        anchor.calls[0].success('{"online":true,"revision":1}');
        compare(anchor.appearances, [latest]);
        verify(anchor.client.online);
    }

    function test_anchor_late_pin_failure_keeps_status_and_launch() {
        const anchor = makeAnchor();
        anchor.client.pin("42");
        anchor.client.status();
        anchor.calls[1].success('{"online":true}');
        anchor.calls[0].failure({error: {name: "org.freedesktop.DBus.Error.NameHasNoOwner"}});
        compare(anchor.launches, ["launch 42"]);
        verify(anchor.client.online);
    }

    function test_anchor_loss_invalidates_pending_success() {
        const anchor = makeAnchor();
        anchor.client.online = true;
        anchor.client.status();
        anchor.client.serviceChanged(false);
        verify(!anchor.client.online);
        anchor.client.serviceChanged(true);
        anchor.calls[0].success('{"online":true}');
        verify(!anchor.client.online);
        compare(anchor.appearances, []);
    }

    function test_anchor_applies_single_string_reply() {
        const anchor = makeAnchor();
        anchor.client.pin("4294967295");
        compare(anchor.calls[0].message, {
            service: "local.hermes.Monolith", path: "/Anchor",
            iface: "local.hermes.Monolith.Anchor", member: "Pin", arguments: ["4294967295"]
        });
        const reply = {online: true, background: "#123456"};
        anchor.calls[0].success({isError: false, values: [{value: JSON.stringify(reply)}]});
        compare(anchor.client.online, true);
        compare(anchor.appearances, [reply]);
        compare(anchor.launches, []);
    }

    function test_anchor_launches_once_per_unowned_pin_in_order() {
        const anchor = makeAnchor();
        anchor.client.pin("42");
        anchor.calls[0].failure({error: {name: "org.freedesktop.DBus.Error.ServiceUnknown"}});
        compare(anchor.launches, ["launch 42"]);
        compare(anchor.client.online, false);

        anchor.client.pin("42");
        anchor.calls[1].failure({error: {name: "org.freedesktop.DBus.Error.NameHasNoOwner"}});
        compare(anchor.launches, ["launch 42"]);
        anchor.client.launchFinished('{"online":true}');
        compare(anchor.launches, ["launch 42", "launch 42"]);
        compare(anchor.client.online, true);
        anchor.client.launchFinished('{"ok":false}');
        compare(anchor.client.online, false);
        compare(anchor.launches, ["launch 42", "launch 42"]);
    }

    function test_anchor_late_launch_keeps_status_and_advances_queue_data() {
        return [
            {tag: "stale appearance", stdout: '{"online":true,"background":"#112233"}'},
            {tag: "failed helper", stdout: '{"online":false}'}
        ];
    }

    function test_anchor_late_launch_keeps_status_and_advances_queue(row) {
        const anchor = makeAnchor();
        const missing = {error: {name: "org.freedesktop.DBus.Error.NameHasNoOwner"}};
        anchor.client.pin("42");
        anchor.calls[0].failure(missing);
        anchor.client.pin("43");
        anchor.calls[1].failure(missing);
        compare(anchor.launches, ["launch 42"]);
        anchor.client.serviceChanged(true);
        anchor.client.status();
        const fresh = {online: true, background: "#123456"};
        anchor.calls[2].success(JSON.stringify(fresh));
        anchor.client.launchFinished(row.stdout);
        compare(anchor.launches, ["launch 42", "launch 43"]);
        compare(anchor.appearances, [fresh]);
        verify(anchor.client.online);
        const last = {online: true, background: "#abcdef"};
        anchor.client.launchFinished(JSON.stringify(last));
        compare(anchor.appearances, [fresh, last]);
    }

    function test_anchor_late_launch_cannot_revive_lost_owner() {
        const anchor = makeAnchor();
        anchor.client.pin("42");
        anchor.calls[0].failure({error: {name: "org.freedesktop.DBus.Error.ServiceUnknown"}});
        anchor.client.serviceChanged(true);
        anchor.client.serviceChanged(false);
        anchor.client.launchFinished('{"online":true}');
        verify(!anchor.client.online);
        compare(anchor.appearances, []);
    }

    function test_anchor_owned_pin_errors_do_not_launch_data() {
        return [
            {tag: "timeout", name: "org.freedesktop.DBus.Error.Timeout"},
            {tag: "no reply", name: "org.freedesktop.DBus.Error.NoReply"},
            {tag: "unknown method", name: "org.freedesktop.DBus.Error.UnknownMethod"},
            {tag: "missing name", name: undefined}
        ];
    }

    function test_anchor_owned_pin_errors_do_not_launch(row) {
        const anchor = makeAnchor();
        anchor.client.online = true;
        anchor.client.pin("42");
        anchor.calls[0].failure({error: {name: row.name, message: "org.freedesktop.DBus.Error.ServiceUnknown"}});
        compare(anchor.client.online, false);
        compare(anchor.launches, []);
    }

    function test_anchor_bad_pin_replies_do_not_launch_data() {
        return [
            {tag: "bad JSON", value: "{"},
            {tag: "missing online", value: '{"ok":false}'},
            {tag: "online is a string", value: '{"online":"false"}'},
            {tag: "null", value: "null"}
        ];
    }

    function test_anchor_bad_pin_replies_do_not_launch(row) {
        const anchor = makeAnchor();
        anchor.client.online = true;
        anchor.client.pin("42");
        anchor.calls[0].success({value: row.value});
        compare(anchor.client.online, false);
        compare(anchor.appearances, []);
        compare(anchor.launches, []);
    }

    function test_anchor_status_and_moved_errors_do_not_launch() {
        const anchor = makeAnchor();
        for (const member of ["Status", "Moved"]) {
            anchor.client.online = true;
            anchor.client[member.toLowerCase()]();
            const call = anchor.calls.pop();
            compare(call.message.member, member);
            compare(call.message.arguments, []);
            call.failure({error: {name: "org.freedesktop.DBus.Error.ServiceUnknown"}});
            compare(anchor.client.online, false);
            compare(anchor.launches, []);
        }
    }

    function test_border_controls_respect_disabled_zero_and_thickness() {
        const notch = createTemporaryObject(factory, testCase);
        compare(notch.borderEnabled, true);
        notch.borderWidth = 4; notch.borderOpacity = .6; notch.borderColor = "#abcdef";
        const outline = findChild(notch, "notchOutline");
        compare(outline.strokeWidth, 4); fuzzyCompare(outline.strokeColor.a, .6, .01);
        notch.borderOpacity = 0; fuzzyCompare(outline.strokeColor.a, 0, .001);
        notch.borderEnabled = false; compare(outline.strokeWidth, 0);
    }
    function test_companion_eyes_follow_the_pointer_and_stay_clear() {
        const notch = createTemporaryObject(factory, testCase);
        const face = findChild(notch, "notchCompanion");
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        const eye = findChild(notch, "companionEye0");
        const clock = findChild(notch, "panelClock");
        // Off by default in the bare pill; main.qml turns it on from the island's settings.
        verify(!face.visible);
        notch.companion = true;
        tryCompare(face, "opacity", 1);
        verify(face.x + face.width < clock.mapToItem(notch, 0, 0).x);
        const restX = eye.x, restY = eye.y;
        // Pointer far to the right and below: the eyes go right and down, within the face.
        const centre = face.mapToGlobal(face.width / 2, face.height / 2);
        notch.pointerX = centre.x + 2000; notch.pointerY = centre.y + 900; notch.pointerAt = Date.now();
        tryVerify(function() { return eye.x > restX + 1 && eye.y > restY; }, 2000, eye.x + "," + eye.y);
        verify(eye.x + eye.width <= face.width);
        // Far to the left and above: the other way.
        notch.pointerX = centre.x - 2000; notch.pointerY = centre.y - 900; notch.pointerAt = Date.now() + 1;
        tryVerify(function() { return eye.x < restX - 1 && eye.y < restY; }, 2000, eye.x + "," + eye.y);
        verify(eye.x >= 0);
        // The mic mark moves past the face and both stay clear of the clock.
        const mic = findChild(notch, "notchMicMuted");
        notch.micMuted = true;
        tryCompare(mic, "opacity", .85);
        verify(face.visible);
        verify(face.x + face.width <= mic.x);
        verify(mic.x + mic.width < clock.mapToItem(notch, 0, 0).x);
        // A narrow notch gives the mic mark the companion's room.
        notch.width = 120;
        tryCompare(face, "opacity", 0);
        notch.companion = false; notch.micMuted = false; notch.width = 144;
        tryCompare(face, "opacity", 0);
    }
    function test_companion_ignores_moves_it_could_not_show() {
        const notch = createTemporaryObject(factory, testCase);
        notch.companion = true;
        const face = findChild(notch, "notchCompanion");
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        const centre = face.mapToGlobal(face.width / 2, face.height / 2);
        notch.pointerX = centre.x + 2500; notch.pointerY = centre.y + 900; notch.pointerAt = Date.now();
        tryVerify(function() { return face.shownX > 1.5; }, 1000);
        wait(200);
        const x = face.shownX, y = face.shownY;
        // On the grid, so nothing in between gets drawn.
        compare(x * 4, Math.round(x * 4)); compare(y * 4, Math.round(y * 4));
        // Far away, a 40 px move cannot visibly turn an eye: nothing changes, nothing animates.
        let changes = 0;
        const count = function() { changes++; };
        face.shownXChanged.connect(count); face.shownYChanged.connect(count);
        notch.pointerX = centre.x + 2540; notch.pointerAt = Date.now() + 1;
        notch.pointerY = centre.y + 930; notch.pointerAt = Date.now() + 2;
        compare(changes, 0);
        // A small step near the notch lands at once, without a glide.
        notch.pointerX = centre.x + 40; notch.pointerY = centre.y; notch.pointerAt = Date.now() + 3;
        tryVerify(function() { return face.shownX < 1.25; }, 1000);
        wait(200); // let that long glide land first
        const before = face.shownX;
        notch.pointerX = centre.x + 46; notch.pointerAt = Date.now() + 4;
        // Lands at once: no glide left in flight toward the target.
        compare(face.shownX, face.targetX);
        verify(face.shownX - before <= .5);
        face.shownXChanged.disconnect(count); face.shownYChanged.disconnect(count);
    }
    function test_companion_characters_switch_and_isaac_cries() {
        const notch = createTemporaryObject(factory, testCase);
        notch.companion = true;
        const face = findChild(notch, "notchCompanion");
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        const clock = findChild(notch, "panelClock");
        compare(face.shownCharacter, "blob");
        compare(face.width, 16);
        notch.companionCharacter = "isaac";
        compare(face.shownCharacter, "isaac");
        compare(face.width, 26);
        verify(findChild(face, "isaacMouth"));
        // His eyes and attached tear streams follow the pointer, and stay inside his head.
        const eye = findChild(face, "companionEye0");
        const stream = findChild(face, "isaacStream");
        const restX = eye.x;
        const restStreamX = stream.x;
        const centre = face.mapToGlobal(face.width / 2, face.height / 2);
        notch.pointerX = centre.x + 2500; notch.pointerY = centre.y; notch.pointerAt = Date.now();
        tryVerify(function() { return eye.x > restX; }, 1000);
        verify(stream.x > restStreamX, "tears follow the gaze offset");
        verify(eye.x + eye.width <= face.width);
        // Always crying; the tears dry and he smiles while the pointer is on the notch.
        verify(stream.visible);
        verify(findChild(face, "isaacMouth").visible);
        face.happy = true;
        tryVerify(function() { return !stream.visible; }, 1000);
        tryVerify(function() { return findChild(face, "hoverMark").visible; }, 1000);
        verify(!findChild(face, "isaacMouth").visible);
        face.happy = false;
        tryVerify(function() { return stream.visible; }, 1000);
        // Choppy pixel flow: bands step down at 8 ticks a second (<= 8 steps), and stop on hover.
        notch.pointerX = centre.x; notch.pointerY = centre.y + 40; notch.pointerAt = Date.now() + 5;
        verify(face.attended);
        const art = face.art;
        verify(art.flowSteps <= 8);
        const streamBefore = JSON.stringify(stream.rows);
        let ticks = 0;
        const tick = function() { ticks++; };
        art.flowFrameChanged.connect(tick);
        wait(1000);
        art.flowFrameChanged.disconnect(tick);
        verify(ticks >= 6 && ticks <= 9, "flow ticked " + ticks + " times in a second");
        art.flowFrame = (art.flowFrame + 1) % art.flowSteps;
        if (JSON.stringify(stream.rows) === streamBefore)
            art.flowFrame = (art.flowFrame + 1) % art.flowSteps;
        verify(JSON.stringify(stream.rows) !== streamBefore, "tear flow updates stream pixels");
        face.happy = true;
        const frame = art.flowFrame;
        wait(400);
        compare(art.flowFrame, frame);
        face.happy = false;
        // Doze: eyes become closed lines and tears stop.
        face.sleepy = true;
        verify(!stream.visible);
        compare(eye.rows.length, 1);
        compare(art.clockWanted, false);
        face.sleepy = false;
        // Pointer on another monitor: this notch's flow rests (one panel redraws, not all).
        const eyeBefore = findChild(face, "companionEye0").x;
        notch.pointerX = 150000; notch.pointerAt = Date.now() + 10;
        verify(!face.attended);
        const still = art.flowFrame;
        // The whole face holds still: no gaze, no blink, no flow.
        let changed = 0;
        const any = function() { changed++; };
        face.shownXChanged.connect(any); face.shownYChanged.connect(any); face.blinkChanged.connect(any);
        notch.pointerX = 150900; notch.pointerY = -300; notch.pointerAt = Date.now() + 12;
        wait(400);
        compare(art.flowFrame, still);
        compare(changed, 0);
        compare(findChild(face, "companionEye0").x, eyeBefore);
        verify(!findChild(face, "isaacShot").visible);
        face.shownXChanged.disconnect(any); face.shownYChanged.disconnect(any); face.blinkChanged.disconnect(any);
        notch.pointerX = centre.x + 10; notch.pointerY = centre.y + 10; notch.pointerAt = Date.now() + 11;
        verify(face.attended);
        tryVerify(function() { return art.flowFrame !== still; }, 1000);
        // Idle shot: a tear flies, splashes and is gone, nothing left running.
        const shot = findChild(face, "isaacShot");
        verify(!shot.visible);
        face.art.shoot();
        verify(shot.visible);
        tryVerify(function() { return findChild(face, "isaacSplash").visible; }, 1000);
        tryVerify(function() { return !shot.visible && !findChild(face, "isaacSplash").visible; }, 2000);
        // The mute mark moves past the bigger head and stays clear of the clock.
        const mic = findChild(notch, "notchMicMuted");
        notch.micMuted = true;
        tryCompare(mic, "opacity", .85);
        verify(face.x + face.width <= mic.x);
        verify(mic.x + mic.width < clock.mapToItem(notch, 0, 0).x);
        // An unknown character (older or newer settings) falls back to the blob.
        notch.companionCharacter = "ghost";
        compare(face.shownCharacter, "blob");
        compare(face.width, 16);
        verify(findChild(face, "companionBody"));
    }
    function test_main_component_compiles() {
        const component = Qt.createComponent("../plasma-anchor/contents/ui/main.qml");
        compare(component.status, Component.Ready, component.errorString());
    }
    function test_live_states_timer_working_and_mic() {
        const notch = createTemporaryObject(factory, testCase);
        const date = findChild(notch, "panelDate");
        const outline = findChild(notch, "notchOutline");
        const mic = findChild(notch, "notchMicMuted");
        compare(date.text, "Sun, Nov 1");
        // Running countdown replaces the date line and ticks down in mm:ss.
        notch.timerEndsAt = Date.now() + 65500;
        tryVerify(function() { return /^1:0[56]$/.test(date.text); }, 2000, date.text);
        compare(date.color, notch.accent);
        // Paused: static remaining time with a pause mark.
        notch.timerEndsAt = 0; notch.timerPausedMs = 3723000;
        compare(date.text, "❚❚ 1:02:03");
        notch.timerPausedMs = -1;
        compare(date.text, "Sun, Nov 1");
        // Timer still shows with the date hidden.
        notch.showDate = false; notch.timerEndsAt = Date.now() + 9000;
        verify(date.visible);
        notch.timerEndsAt = 0;
        verify(!date.visible);
        // Hermes working: accent breath on the border, gone when it stops.
        const idleStroke = outline.strokeColor;
        notch.working = true;
        tryVerify(function() { return notch.workPulse > .3; }, 2500);
        verify(outline.strokeWidth >= 1);
        notch.working = false;
        compare(outline.strokeColor, idleStroke);
        // Mic muted mark stays clear of the clock and the music bars.
        notch.micMuted = true;
        tryCompare(mic, "opacity", .85);
        verify(mic.x + mic.width < findChild(notch, "panelClock").mapToItem(notch, 0, 0).x);
        notch.micMuted = false;
        tryCompare(mic, "opacity", 0);
        compare(notch.width, 144); compare(notch.height, 26);
    }
    function test_copy_progress_takes_the_date_line_after_a_timer_and_holds_still_elsewhere() {
        const notch = createTemporaryObject(factory, testCase);
        const date = findChild(notch, "panelDate");
        compare(date.text, "Sun, Nov 1");
        let texts = [];
        const record = function() { texts.push(date.text); };
        date.textChanged.connect(record);
        notch.copyPercent = 40;
        date.textChanged.disconnect(record);
        compare(texts, ["⇣ 40%"], "one change per step, never a stale number in between");
        compare(date.text, "⇣ 40%");
        compare(date.color, notch.copyColor, "copy text is the fixed teal, not the accent");
        verify(!Qt.colorEqual(notch.copyColor, notch.accent));
        verify(/Copying files, 40 percent/.test(notch.Accessible.description));
        // A timer keeps the line; the copy comes back when it ends.
        notch.timerPausedMs = 60000;
        compare(date.text, "❚❚ 1:00");
        compare(date.color, notch.accent, "a timer on the line keeps the accent");
        notch.timerPausedMs = -1;
        compare(date.text, "⇣ 40%");
        // Shown even with the date switched off.
        notch.showDate = false;
        verify(date.visible);
        // Companion on and the pointer on another monitor: this notch holds still.
        notch.companion = true;
        const face = findChild(notch, "notchCompanion");
        face.screenArea = Qt.rect(0, 0, 100, 100);
        notch.pointerX = 5000; notch.pointerY = 5000; notch.pointerAt = Date.now();
        verify(!face.attended);
        compare(date.text, "⇣ copying");
        let changes = 0;
        const count = function() { changes++; };
        date.textChanged.connect(count);
        notch.copyPercent = 50;
        notch.copyPercent = 60;
        date.textChanged.disconnect(count);
        compare(changes, 0, "steps elsewhere repaint nothing here");
        notch.pointerX = 50; notch.pointerY = 50; notch.pointerAt = Date.now() + 1;
        verify(face.attended);
        compare(date.text, "⇣ 60%");
        notch.companionFrozen = true;
        compare(date.text, "⇣ copying", "game mode freezes the number too");
        notch.companionFrozen = false;
        notch.copyPercent = -1;
        verify(!date.visible, "copy over, date still off");
    }
    function test_autoclicker_takes_the_date_line_after_a_timer_and_before_a_copy() {
        const notch = createTemporaryObject(factory, testCase);
        const date = findChild(notch, "panelDate");
        let changes = 0;
        const count = function() { changes++; };
        date.textChanged.connect(count);
        notch.clicking = true;
        date.textChanged.disconnect(count);
        compare(changes, 1, "starting is one repaint");
        compare(date.text, "● clicking");
        compare(date.color, notch.clickColor);
        verify(/Autoclicker is clicking/.test(notch.Accessible.description));
        notch.copyPercent = 40;
        compare(date.text, "● clicking", "a copy waits behind the autoclicker");
        notch.timerPausedMs = 60000;
        compare(date.text, "❚❚ 1:00", "a timer wins");
        notch.timerPausedMs = -1;
        notch.clicking = false;
        compare(date.text, "⇣ 40%");
        notch.copyPercent = -1;
        notch.showDate = false;
        notch.clicking = true;
        verify(date.visible, "shown with the date switched off");
        notch.clicking = false;
        verify(!date.visible);
    }
    function test_copy_bar_follows_the_percent_in_teal_and_holds_still_elsewhere() {
        const notch = createTemporaryObject(factory, testCase, { width: 300, height: 32 });
        const bar = findChild(notch, "notchCopyBar");
        const fill = findChild(notch, "notchCopyFill");
        const track = findChild(notch, "notchCopyTrack");
        verify(bar && fill && track);
        verify(!bar.visible, "no copy, no bar");
        compare(fill.width, 0);
        notch.copyPercent = 0;
        verify(bar.visible, "a copy at 0 % shows the track");
        compare(fill.width, 0);
        compare(fill.color, notch.copyColor);
        compare(track.color.r, notch.copyColor.r);
        verify(track.color.a < .5, "the track is faint");
        // Along the flat bottom edge: clear of the rounded corners (s 6 + r 10 = 16 px) and of
        // the 0.8 px border, below the date line, inside the notch.
        compare(bar.x, 16);
        compare(bar.width, 268);
        verify(bar.y + bar.height <= notch.height - 1.5, "clear of the drop-shelf outline");
        const date = findChild(notch, "panelDate");
        notch.copyPercent = 40;
        const datePos = date.mapToItem(notch, 0, 0);
        verify(bar.y >= datePos.y + date.baselineOffset + 2, "bar sits under the date text and its descenders");
        notch.borderWidth = 4;
        verify(bar.y + bar.height <= notch.height - 4, "clear of the widest border stroke");
        notch.borderWidth = 0.8;
        compare(fill.width, Math.round(268 * .4));
        let widths = [];
        const record = function() { widths.push(fill.width); };
        fill.widthChanged.connect(record);
        notch.copyPercent = 100;
        fill.widthChanged.disconnect(record);
        compare(widths, [268], "one change per step, nothing in between");
        // Clock and date do not move when the bar appears.
        const clock = findChild(notch, "panelClock");
        const clockY = clock.mapToItem(notch, 0, 0).y;
        notch.copyPercent = -1;
        compare(clock.mapToItem(notch, 0, 0).y, clockY);
        verify(!bar.visible, "copy over, bar gone");
        notch.copyPercent = 50;
        // Pointer on another monitor: the bar keeps the bare track and steps change nothing.
        notch.companion = true;
        const face = findChild(notch, "notchCompanion");
        face.screenArea = Qt.rect(0, 0, 100, 100);
        notch.pointerX = 5000; notch.pointerY = 5000; notch.pointerAt = Date.now();
        verify(!face.attended);
        verify(bar.visible);
        compare(fill.width, 0);
        let changes = 0;
        const count = function() { changes++; };
        fill.widthChanged.connect(count);
        notch.copyPercent = 60;
        notch.copyPercent = 70;
        fill.widthChanged.disconnect(count);
        compare(changes, 0, "steps elsewhere repaint nothing here");
        notch.companion = false;
        compare(fill.width, Math.round(268 * .7));
        notch.companionFrozen = true;
        compare(fill.width, 0, "game mode holds the bar still");
    }
    function test_copy_and_timer_colours_survive_a_panel_recolourer() {
        // Panel Colorizer walks visibleChildren and assigns one colour to every Text it finds,
        // which breaks colour bindings. The date line must not be one of them.
        const notch = createTemporaryObject(factory, testCase, { accent: "#ca9ee6", textColor: "#c6d0f5" });
        const recolour = function(item) {
            for (const child of item.visibleChildren) {
                if (child instanceof Text) child.color = "#c6d0f5";
                recolour(child);
            }
        };
        recolour(notch);
        const date = findChild(notch, "panelDate");
        verify(!(date instanceof Text), "the date line is out of a recolourer's reach");
        notch.copyPercent = 40;
        recolour(notch);
        compare(date.text, "⇣ 40%");
        compare(date.color, notch.copyColor, "copy text stays teal after a recolour");
        notch.timerPausedMs = 60000;
        compare(date.color, notch.accent, "timer keeps the accent after a recolour");
        notch.timerPausedMs = -1;
        notch.copyPercent = -1;
        compare(date.color, notch.textColor);
        verify(!date.activeFocusOnPress && date.readOnly && !date.enabled, "the line takes no input");
    }
    Component {
        id: refDate
        Text { font.pixelSize: 10; font.weight: Font.DemiBold; font.features: { "tnum": 1 }; height: 12; verticalAlignment: Text.AlignVCenter }
    }
    function test_date_line_draws_where_a_text_would() {
        // The island's replica clock is matched to the pixel to this line; the TextEdit must put
        // its glyphs exactly where the former Text did.
        const notch = createTemporaryObject(factory, testCase, { width: 300, height: 32 });
        const date = findChild(notch, "panelDate");
        const ref = createTemporaryObject(refDate, notch, { text: date.text, color: date.color });
        // The item's own box (mapToItem from the item itself would include its Translate).
        const pos = date.parent.mapToItem(notch, date.x, date.y);
        ref.x = pos.x; ref.y = pos.y;
        compare(ref.width, date.width);
        ref.visible = false;
        waitForRendering(notch);
        const rows = function(img, x0) {
            let out = [];
            for (let y = Math.max(0, pos.y - 3); y < Math.min(32, pos.y + 15); y++) {
                let n = 0;
                for (let x = 0; x < date.width; x++) { const c = img.pixel(x0 + x, y); if (c.r + c.g + c.b > 1.2) n++; }
                out.push(n);
            }
            return out;
        };
        const withDate = grabImage(notch);
        const a = rows(withDate, Math.round(pos.x));
        date.opacity = 0;   // still laid out, so the clock does not move
        ref.visible = true;
        waitForRendering(notch);
        const b = rows(grabImage(notch), Math.round(pos.x));
        ref.visible = false; date.opacity = 1;
        verify(a.reduce((p, q) => p + q, 0) > 20, "the date line drew something");
        compare(a, b, "same rows as a Text with AlignVCenter");
    }
    function test_copy_bar_has_no_animation() {
        const notch = createTemporaryObject(factory, testCase);
        const bar = findChild(notch, "notchCopyBar");
        const walk = function(item) {
            const kids = (item.resources || []).concat(item.data || []);
            for (const k of kids) {
                const s = String(k);
                verify(!/Animation|Behavior|Timer/.test(s), "no animation under the copy bar: " + s);
                if (k !== item && k.data !== undefined) walk(k);
            }
        };
        walk(bar);
        // A Behavior on width would leave the width mid-way right after a step.
        notch.copyPercent = 0;
        const fill = findChild(notch, "notchCopyFill");
        notch.copyPercent = 100;
        compare(fill.width, bar.width, "the fill jumps in one frame");
    }
    function test_copy_progress_accepts_every_reply_shape_and_rejects_junk() {
        compare(CopyProgress.percent(40), 40);
        compare(CopyProgress.percent([70]), 70);
        compare(CopyProgress.percent({value: 20}), 20);
        compare(CopyProgress.percent({values: [{value: 30}]}), 30);
        // The pending reply Plasma's module hands to the resolve callback (seen on a private bus).
        compare(CopyProgress.percent({objectName: "", isFinished: true, isError: false, isValid: true,
            error: {isValid: false, message: "", name: ""}, value: {value: 30}, values: [{value: 30}]}), 30);
        compare(CopyProgress.percent({isError: true, value: {value: 30}}), -1);
        compare(CopyProgress.percent(-1), -1);
        compare(CopyProgress.percent(101), -1);
        compare(CopyProgress.percent("x"), -1);
        compare(CopyProgress.percent(null), -1);
        compare(CopyProgress.percent(undefined), -1);
        compare(CopyProgress.percent(true), -1);
        compare(CopyProgress.percent({}), -1);
    }
    function test_shelf_drop_takes_only_local_files_as_a_copy_and_only_when_on() {
        const notch = createTemporaryObject(factory, testCase);
        const area = findChild(notch, "notchDropArea");
        compare(area.enabled, false, "off until main.qml says online and on");
        notch.shelfEnabled = true;
        compare(area.enabled, true);
        const drag = (urls, actions) => ({urls: urls, supportedActions: actions});
        verify(area.wanted(drag(["file:///data/user/a b.txt"], Qt.CopyAction | Qt.MoveAction)));
        verify(area.wanted(drag(["file://localhost/tmp/x"], Qt.LinkAction)));
        compare(area.action(drag(["file:///a"], Qt.CopyAction | Qt.MoveAction)), Qt.CopyAction);
        compare(area.action(drag(["file:///a"], Qt.LinkAction | Qt.MoveAction)), Qt.LinkAction);
        verify(!area.wanted(drag(["file:///a"], Qt.MoveAction)), "never a move: the source would delete the file");
        verify(!area.wanted(drag(["https://example.com/a"], Qt.CopyAction)));
        verify(!area.wanted(drag(["file:///a", "smb://host/b"], Qt.CopyAction)), "one foreign URL refuses the drop");
        verify(!area.wanted(drag([], Qt.CopyAction)));
        const many = []; for (let i = 0; i < 65; i++) many.push("file:///f" + i);
        verify(!area.wanted(drag(many, Qt.CopyAction)), "more than the island takes");
        compare(Shelf.fileUrls(["file:///a b"]), ["file:///a b"]);
        compare(Shelf.count({isFinished: true, isError: false, value: {value: 2}, values: [{value: 2}]}), 2);
        compare(Shelf.count({isError: true, value: {value: 2}}), 0);
        compare(Shelf.count(-3), 0);
        compare(Shelf.count("x"), 0);
    }
    function test_shelf_drop_feedback_is_two_static_states_and_steps_back() {
        const notch = createTemporaryObject(factory, testCase);
        const outline = findChild(notch, "notchOutline");
        notch.shelfEnabled = true;
        const rest = outline.strokeColor.toString();
        let changes = 0;
        outline.strokeColorChanged.connect(() => changes++);
        notch.dropHover = true;
        compare(outline.strokeColor.toString(), Qt.color(notch.accent).toString());
        notch.dropHover = false;
        compare(outline.strokeColor.toString(), rest);
        compare(changes, 2, "enter and leave: one repaint each");
        notch.shelfResult(1);
        compare(outline.strokeColor.toString(), Qt.color(notch.accent).toString());
        tryCompare(notch, "dropFlash", 0, 2000);
        compare(outline.strokeColor.toString(), rest);
        notch.shelfResult(0);
        compare(outline.strokeColor.toString(), Qt.color(notch.alertColor).toString(), "nothing parked: amber");
        notch.shelfEnabled = false;
        compare(notch.dropFlash, 0, "turning it off clears the feedback");
        compare(outline.strokeColor.toString(), rest);
        verify(!findChild(notch, "dropFlashHold").running || notch.dropFlash === 0);
    }
    function test_waiting_pulse_is_amber_slower_and_wins_over_working() {
        const notch = createTemporaryObject(factory, testCase);
        const outline = findChild(notch, "notchOutline");
        const stepper = findChild(notch, "notchStepper");
        const idleStroke = outline.strokeColor;
        notch.working = true;
        compare(notch.pulseColor, notch.accent);
        notch.waiting = true;
        compare(notch.pulseColor, notch.alertColor, "waiting takes precedence");
        verify(stepper.running, "same stepped clock, no new timer");
        verify(/waiting for you/.test(notch.Accessible.description));
        tryVerify(function() { return notch.workPulse > .3; }, 3000);
        // Amber stroke: red > green > blue, whatever the accent.
        const c = outline.strokeColor;
        verify(c.r > c.g && c.g > c.b, String(c));
        // Slower breath: half the working rate, one step per two ticks (odd ticks draw nothing).
        notch.frame = 18;
        compare(notch.workPulse, 1);
        let changes = 0;
        const count = function() { changes++; };
        notch.workPulseChanged.connect(count);
        notch.frame = 19;
        notch.workPulseChanged.disconnect(count);
        compare(changes, 0);
        notch.frame = 9;
        notch.waiting = false;
        compare(notch.workPulse, 1, "working peaks at step 9");
        // Pulse switched off in settings: waiting falls back to plain working.
        notch.waitingPulse = false; notch.waiting = true;
        compare(notch.pulseColor, notch.accent);
        notch.working = false;
        compare(notch.pulsing, false);
        compare(outline.strokeColor, idleStroke);
        compare(stepper.running, false);
    }
    function test_companion_moods_react_to_hermes_and_doze() {
        const notch = createTemporaryObject(factory, testCase);
        notch.companion = true;
        const face = findChild(notch, "notchCompanion");
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        const mark = findChild(face, "moodMark");
        const drowsy = findChild(face, "companionDrowsy");
        tryCompare(face, "opacity", 1);
        compare(face.mood, "idle");
        verify(!mark.visible);
        compare(drowsy.interval, 600000, "dozes after ten minutes");
        verify(drowsy.running);
        notch.working = true;
        compare(face.mood, "working");
        verify(!drowsy.running, "never dozes during a turn");
        notch.waiting = true;
        compare(face.mood, "waiting", "waiting wins over working");
        verify(mark.visible); compare(mark.text, "!");
        // Waiting looks straight at you: pointer moves don't redraw the eyes.
        const centre = face.mapToGlobal(face.width / 2, face.height / 2);
        notch.pointerX = centre.x + 3000; notch.pointerAt = Date.now();
        wait(250);
        let moved = 0;
        const count = function() { moved++; };
        face.shownXChanged.connect(count); face.shownYChanged.connect(count);
        notch.pointerX = centre.x - 3000; notch.pointerAt = Date.now() + 1;
        wait(200);
        face.shownXChanged.disconnect(count); face.shownYChanged.disconnect(count);
        compare(moved, 0);
        notch.waiting = false; notch.working = false;
        verify(drowsy.running);
        face.sleepy = true;
        compare(face.mood, "sleeping");
        compare(mark.text, "z");
        // Any pointer move wakes every notch, even one the pointer isn't on.
        notch.pointerX = 150000; notch.pointerAt = Date.now() + 2;
        verify(!face.attended);
        compare(face.sleepy, false);
        // Hermes asking also wakes it.
        face.sleepy = true; notch.waiting = true;
        compare(face.sleepy, false);
        notch.waiting = false;
        // Reactive off: no moods, no doze, just the gaze.
        notch.companionReactive = false;
        notch.working = true; notch.waiting = true;
        compare(face.mood, "idle");
        verify(!mark.visible);
        verify(!drowsy.running);
    }
    function test_every_character_shows_the_moods_without_new_timers() {
        const notch = createTemporaryObject(factory, testCase);
        notch.companion = true;
        const face = findChild(notch, "notchCompanion");
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        tryCompare(face, "opacity", 1);
        const expectedCharacters = ["blob", "isaac", "companioncube", "nurgling", "hollowknight", "frog", "necronwarrior", "necronwarriorhooded", "necronoverlord", "canoptekscarab", "eyeofsauron", "mushroom", "sonichu", "drizzle"];
        compare(Object.keys(face.characters).slice().sort(), expectedCharacters.slice().sort());
        for (const name of expectedCharacters) {
            notch.companionCharacter = name;
            compare(face.shownCharacter, name);
            notch.waiting = true;
            verify(findChild(face, "moodMark").visible, name);
            if (face.art.habitRunning !== undefined)
                compare(face.art.allowed, false, name + " holds still while Hermes waits");
            if (name === "companioncube")
                compare(face.art.heartColors.H, String(notch.alertColor));
            notch.waiting = false;
            face.sleepy = true;
            compare(findChild(face, "moodMark").text, "z", name);
            face.sleepy = false;
        }
    }
    function test_settled_pointer_rests_the_constant_flow() {
        const notch = createTemporaryObject(factory, testCase);
        notch.companion = true;
        notch.companionCharacter = "isaac";
        const face = findChild(notch, "notchCompanion");
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        const settle = findChild(face, "companionSettle");
        const centre = face.mapToGlobal(face.width / 2, face.height / 2);
        notch.pointerX = centre.x; notch.pointerY = centre.y + 40; notch.pointerAt = Date.now();
        verify(settle.running); compare(settle.interval, 60000);
        const art = face.art;
        tryVerify(function() { return art.flowFrame > 0; }, 1000);
        face.settled = true;
        const frame = art.flowFrame;
        wait(400);
        compare(art.flowFrame, frame, "no ticks with the pointer parked");
        notch.pointerY = centre.y + 44; notch.pointerAt = Date.now() + 1;
        compare(face.settled, false);
        tryVerify(function() { return art.flowFrame !== frame; }, 1000);
    }
    function test_hover_peek_shows_track_or_timer_after_the_hover_delay() {
        const notch = createTemporaryObject(factory, testCase);
        const peek = findChild(notch, "notchPeek");
        const clock = findChild(notch, "panelClock");
        notch.hoverDelay = 250;
        notch.playing = true;
        notch.peekTrack = "A Very Long Song Title That Cannot Fit — Some Artist";
        mouseMove(notch, 72, 13);
        tryCompare(notch, "hovered", true);
        compare(notch.peeking, false, "waits for the hover delay");
        tryCompare(notch, "peeking", true, 1000);
        tryCompare(peek, "opacity", 1);
        compare(peek.text, notch.peekTrack);
        compare(peek.elide, Text.ElideRight);
        verify(peek.truncated, "ellipsized, never a marquee");
        verify(peek.x >= 0 && peek.x + peek.width <= findChild(notch, "notchMusicIndicator").x);
        tryVerify(function() { return clock.parent.opacity === 0; }, 1000);
        mouseMove(testCase, 5, 5);
        tryCompare(notch, "peeking", false);
        tryCompare(peek, "opacity", 0);
        // A timer when nothing plays.
        notch.playing = false;
        notch.timerEndsAt = Date.now() + 65500;
        mouseMove(notch, 72, 13);
        tryCompare(notch, "peeking", true, 1000);
        verify(/^Timer 1:0[56] left$/.test(peek.text), peek.text);
        mouseMove(testCase, 5, 5);
        // Nothing to say: no peek, the clock stays.
        notch.timerEndsAt = 0;
        mouseMove(notch, 72, 13);
        wait(400);
        compare(notch.peeking, false);
        compare(clock.parent.opacity, 1);
        mouseMove(testCase, 5, 5);
        // Setting off.
        notch.hoverPeek = false; notch.playing = true;
        mouseMove(notch, 72, 13);
        wait(400);
        compare(notch.peeking, false);
        mouseMove(testCase, 5, 5);
    }
    function test_companion_shows_only_on_the_chosen_monitor() {
        const notch = createTemporaryObject(factory, testCase);
        notch.companion = true;
        notch.screenName = "DP-1";
        const face = findChild(notch, "notchCompanion");
        tryCompare(face, "opacity", 1);
        notch.companionMonitor = "DP-2";
        compare(notch.companionShown, false);
        tryCompare(face, "opacity", 0);
        verify(!face.visible);
        notch.companionMonitor = "DP-1";
        tryCompare(face, "opacity", 1);
        notch.companionMonitor = "";
        compare(notch.companionShown, true);
    }
    function test_motion_is_stepped_and_only_where_the_pointer_is() {
        const notch = createTemporaryObject(factory, testCase);
        const stepper = findChild(notch, "notchStepper");
        compare(stepper.running, false, "nothing ticks while idle");
        notch.playing = true;
        verify(stepper.running);
        verify(stepper.interval >= 100, "a stepped clock, not frame rate");
        const start = notch.frame;
        tryVerify(function() { return notch.frame > start + 2; }, 1500);
        for (let i = 0; i < 4; ++i)
            verify(Number.isInteger(findChild(notch, "notchMusicBar" + i).height), "bars move in whole pixels");
        // Companion on and the pointer on another monitor: hold a still frame here.
        notch.companion = true;
        notch.pointerX = -50000; notch.pointerY = -50000; notch.pointerAt = Date.now();
        compare(stepper.running, false);
        notch.working = true;
        compare(notch.workPulse, .6, "a still, visible working tint");
        notch.working = false; notch.playing = false;
        compare(notch.workPulse, 0);
    }
    function test_music_indicator_only_animates_while_playing_without_resizing() {
        const notch = createTemporaryObject(factory, testCase);
        const indicator = findChild(notch, "notchMusicIndicator");
        compare(indicator.opacity, 0); compare(indicator.animating, false);
        notch.playing = true;
        tryCompare(indicator, "opacity", 1);
        verify(indicator.animating);
        compare(notch.width, 144); compare(notch.height, 26);
        verify(indicator.x >= 0 && indicator.x + indicator.width <= notch.width);
        for (const name of ["panelClock", "panelDate"]) {
            const text = findChild(notch, name);
            verify(text.mapToItem(notch, 0, 0).x + text.width < indicator.x, "clock/date must not overlap bars");
        }
        notch.playing = false;
        compare(indicator.animating, false);
        tryCompare(indicator, "opacity", 0);
        compare(findChild(notch, "notchMusicBar0").height, 2);
    }
    function test_hover_animates_inside_fixed_panel_bounds() {
        const notch = createTemporaryObject(factory, testCase);
        verify(notch !== null);
        mouseMove(testCase, 5, 5);
        wait(300);
        compare(notch.hoverProgress, 0);
        const surface = findChild(notch, "notchSurface");
        verify(surface !== null, "the native panel must draw a notch, not a rounded Rectangle");
        const oldWidth = surface.width;
        mouseMove(notch, 72, 13);
        tryCompare(notch, "hovered", true);
        tryVerify(function() { return notch.hoverProgress > .99; });
        compare(surface.width, oldWidth); // Static outline is shared with the withdrawal endpoint.
        compare(notch.width, 144); compare(notch.height, 26);
        verify(surface.x >= 0 && surface.y >= 0);
        verify(surface.x + surface.width <= notch.width + .01);
        verify(surface.y + surface.height <= notch.height + .01);
        mouseMove(testCase, 5, 5);
        tryCompare(notch, "hovered", false);
        tryCompare(notch, "hoverProgress", 0);
    }
    function test_clock_and_date_fit_the_26px_taskbar_slot() {
        const notch = createTemporaryObject(factory, testCase);
        for (const name of ["panelClock", "panelDate"]) {
            const text = findChild(notch, name);
            const pos = text.mapToItem(notch, 0, 0);
            verify(pos.x >= 0 && pos.y >= 0, name + " begins inside the notch");
            verify(pos.x + text.width <= notch.width && pos.y + text.height <= notch.height, name + " ends inside the notch");
        }
    }
    function test_click_and_keyboard_still_activate_once() {
        const notch = createTemporaryObject(factory, testCase);
        clickSpy.target = notch; clickSpy.clear();
        mouseClick(notch, 72, 13);
        compare(clickSpy.count, 1);
        notch.forceActiveFocus();
        keyClick(Qt.Key_Space);
        compare(clickSpy.count, 2);
        clickSpy.target = null;
    }
}
