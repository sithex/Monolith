import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// Drizzle's own looks: his rain and when it rests, the hover sun, and what each
// desktop-event act shows.
TestCase {
    id: suite
    name: "CompanionDrizzle"
    width: 120
    height: 120
    visible: true
    when: windowShown

    Component {
        id: factory
        Panel.Companion {
            x: 40
            y: 40
            width: preferredSize
            height: preferredSize
            character: "drizzle"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "drizzle");
        compare(face.preferredSize, 26);
        return { face: face, art: face.art };
    }
    // Starts an act and holds it still, so a test can step it with `reactionFrame`.
    function start(s, kind) {
        s.face.react(kind);
        findChild(s.face, "companionReactionTimer").stop();
        compare(s.art.act, kind);
    }
    function part(s, name) {
        const item = findChild(s.face, name);
        verify(item, name);
        return item;
    }
    // The value of `read` on every frame of the running act; [0] is frame 1.
    function each(s, read) {
        const out = [];
        for (let f = 1; f <= s.face.events[s.art.act].frames; f++) {
            s.face.reactionFrame = f;
            out.push(read());
        }
        return out;
    }

    function test_rain_falls_on_the_shared_clock_and_rests() {
        const s = setup();
        s.face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        s.face.pointerAt = Date.now();
        compare(s.face.attended, true);
        s.face.settled = false;
        compare(s.art.clockWanted, true);
        const drop = part(s, "drizzleDrop0");
        s.face.frame = 0;
        const before = drop.y;
        s.face.frame = 1;
        compare(drop.y, before + 1);
        s.face.settled = true;
        compare(s.art.clockWanted, false, "a parked pointer stops the rain");
        const held = drop.y;
        s.face.frame = 2;
        compare(drop.y, held);
        compare(drop.visible, true, "held, not hidden");
    }

    function test_hover_brings_the_sun_out() {
        const s = setup();
        compare(part(s, "hoverMark").visible, false);
        s.face.happy = true;
        compare(part(s, "hoverMark").visible, true);
        compare(part(s, "drizzleDrop0").visible, false);
        compare(s.art.mouth, "smile");
        start(s, "done");
        compare(part(s, "hoverMark").visible, false, "an act wins over hover");
    }

    function test_done_paints_a_rainbow() {
        const s = setup();
        const rainbow = part(s, "drizzleRainbow");
        start(s, "done");
        const reach = each(s, () => rainbow.visible ? rainbow.rows[0].length : 0);
        compare(reach[0], 0);
        for (let i = 1; i < reach.length; i++) verify(reach[i] >= reach[i - 1], "only grows: " + reach);
        compare(reach[reach.length - 1], 26);
        compare(s.art.mouth, "smile");
    }

    function test_error_strikes_twice_on_alternate_sides() {
        const s = setup();
        const bolt = part(s, "drizzleBolt");
        start(s, "error");
        const strikes = each(s, () => bolt.visible ? bolt.x : -1).filter((x, i, all) => x >= 0 && x !== all[i - 1]);
        compare(strikes.length, 2);
        verify(strikes[0] < 13 && strikes[1] > 13);
    }

    function test_timer_floods_and_drains() {
        const s = setup();
        const flood = part(s, "drizzleFlood");
        start(s, "timer");
        const level = each(s, () => flood.level);
        compare(level[0], 0);
        compare(Math.max(...level), 11);
        compare(level[level.length - 1], 0);
        s.face.reactionFrame = 1;
        compare(part(s, "drizzleBurst").visible, true, "it pours from the first frame");
    }

    function test_soon_blows_without_pushing_him_out() {
        const s = setup();
        const cloud = part(s, "drizzleCloud"), wind = part(s, "drizzleWind");
        start(s, "soon");
        verify(each(s, () => wind.visible).filter(v => v).length >= 10);
        const sway = each(s, () => cloud.x);
        verify(new Set(sway).size > 1, "buffeted");
        verify(sway.every(x => x === 0 || x === 1), "but whole inside the slot: " + sway);
    }

    function test_files_snow_settles() {
        const s = setup();
        const drift = part(s, "drizzleDrift");
        start(s, "files");
        const depth = each(s, () => drift.depth);
        compare(depth[0], 0);
        compare(Math.max(...depth), 3);
        s.face.reactionFrame = 1;
        compare(part(s, "drizzleSnow").visible, true);
    }

    function test_drop_swallows_the_file() {
        const s = setup();
        const file = part(s, "drizzleFile"), cloud = part(s, "drizzleCloud");
        start(s, "drop");
        const shown = each(s, () => file.visible);
        compare(shown[0], true);
        compare(shown[shown.length - 1], false);
        s.face.reactionFrame = 4;
        verify(cloud.y > 0, "sinks under its weight");
    }

    function test_every_act_leaves_nothing_behind() {
        const s = setup();
        const extras = ["drizzleRainbow", "drizzleBolt", "drizzleBurst", "drizzleFlood", "drizzleWind", "drizzleSnow", "drizzleFile"];
        for (const kind of Object.keys(s.face.events)) {
            start(s, kind);
            each(s, () => 0);
            s.face.stopReaction();
            for (const name of extras) compare(part(s, name).visible, false, kind + ": " + name);
            compare(part(s, "drizzleCloud").x, 0, kind);
            compare(part(s, "drizzleCloud").y, 0, kind);
            compare(part(s, "drizzleDrop0").visible, true, kind + ": the rain is back");
        }
    }
}
