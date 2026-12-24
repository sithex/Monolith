import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The Canoptek Scarab's own looks: shell, legs and jaws around one lens, and what each
// desktop-event act shows.
TestCase {
    id: suite
    name: "CompanionCanoptekScarab"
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
            character: "canoptekscarab"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "canoptekscarab");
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
    // A run of equal values counts once.
    function changes(list) {
        return list.filter((v, i) => i === 0 || v !== list[i - 1]);
    }

    function test_a_machine_with_shell_legs_and_jaws() {
        const s = setup();
        for (const i of [0, 1]) {
            compare(part(s, "scarabShell" + i).visible, true);
            compare(part(s, "scarabMandible" + i).visible, true);
            const legs = part(s, "scarabLegs" + i);
            const foot = legs.rows[6].split(/\.+/).filter(r => r).length;
            compare(foot, 2, "two separate legs on side " + i);
        }
        const eye = part(s, "companionEye0");
        verify(eye.rows.length >= 2 && eye.rows.join("").includes("W"), "a lens with a glow core");
        compare(part(s, "scarabLift").visible, true, "it hovers");
        for (const name of ["scarabMeal", "scarabCore", "scarabEdge", "scarabCargo", "scarabling0", "scarabSpark", "hoverMark"])
            compare(part(s, name).visible, false, name);
    }

    function test_hover_lights_the_seam_and_an_act_wins() {
        const s = setup();
        s.face.happy = true;
        compare(s.art.lens, "flood");
        compare(part(s, "hoverMark").visible, true);
        start(s, "drop");
        s.face.reactionFrame = 1;
        compare(s.art.lens, "point");
        compare(part(s, "hoverMark").visible, false);
    }

    function test_habit_sparks_between_parted_jaws() {
        const s = setup();
        const jaw = part(s, "scarabMandible0"), spark = part(s, "scarabSpark");
        const shut = jaw.x;
        s.art.habitFrame = 3;
        compare(spark.visible, true);
        compare(jaw.x, shut - 1);
        s.art.habitFrame = 0;
        compare(spark.visible, false);
        compare(jaw.x, shut);
    }

    function test_done_clicks_the_shell_open_twice() {
        const s = setup();
        start(s, "done");
        compare(changes(each(s, () => s.art.shellOpen)), [false, true, false, true, false]);
        s.face.reactionFrame = 3;
        compare(part(s, "scarabCore").visible, true);
        const low = part(s, "scarabBody").y;
        s.face.reactionFrame = 9;
        verify(part(s, "scarabBody").y < low, "the second click lifts it");
    }

    function test_error_kicks_on_its_back_then_rights_itself() {
        const s = setup();
        const legs = part(s, "scarabLegs0"), shell = part(s, "scarabShell0");
        start(s, "error");
        compare(changes(each(s, () => s.art.over)), [false, true, false]);
        verify(each(s, () => s.art.over && s.art.legsUp === 0).filter(v => v).length >= 4, "the legs kick");
        s.face.reactionFrame = 6;
        verify(legs.y < shell.y, "legs in the air, shell on the floor");
        s.face.reactionFrame = 16;
        verify(legs.y > shell.y);
    }

    function test_timer_brood_swarms_out_and_back() {
        const s = setup();
        start(s, "timer");
        const brood = [0, 1, 2, 3, 4, 5].map(i => part(s, "scarabling" + i));
        const out = each(s, () => brood.filter(b => b.visible).length);
        compare(out[0], 0);
        compare(Math.max(...out), 6);
        compare(out[out.length - 1], 0);
        s.face.reactionFrame = 10;
        for (let i = 0; i < 6; i++) {
            const a = brood[i];
            verify(a.x >= 0 && a.y >= 0 && a.x + a.implicitWidth <= 26 && a.y + a.implicitHeight <= 26, "inside the slot");
            for (let j = 0; j < i; j++) {
                const b = brood[j];
                verify(Math.abs(a.x - b.x) >= 5 || Math.abs(a.y - b.y) >= 4, "each one apart: " + i + ", " + j);
            }
        }
    }

    function test_soon_blinks_faster_and_faster() {
        const s = setup();
        start(s, "soon");
        const lens = each(s, () => s.art.lens);
        const lengths = [];
        lens.forEach((l, i) => i && l === lens[i - 1] ? lengths[lengths.length - 1]++ : lengths.push(1));
        for (let i = 1; i < 7; i++) verify(lengths[i] <= lengths[i - 1], "never slower: " + lengths);
        verify(lengths[0] > lengths[6], "faster by the end: " + lengths);
        s.face.reactionFrame = 1;
        const wide = part(s, "scarabMandible0").x;
        s.face.reactionFrame = 2;
        verify(part(s, "scarabMandible0").x !== wide, "the jaws clack");
        compare(s.art.legsUp, 0);
        s.face.reactionFrame = 3;
        compare(s.art.legsUp, 1, "and the legs scuttle in turn");
    }

    function test_files_cube_crosses_its_back() {
        const s = setup();
        const cube = part(s, "scarabCargo"), body = part(s, "scarabBody");
        start(s, "files");
        const x = each(s, () => cube.visible ? cube.x : null).filter(v => v !== null);
        verify(x[0] < 0 && x[x.length - 1] > 20, "from one side to the other: " + x);
        for (let i = 1; i < x.length; i++) verify(x[i] > x[i - 1]);
        s.face.reactionFrame = 8;
        verify(cube.y + cube.implicitHeight <= body.y + 3, "it rides on the shell");
    }

    function test_drop_chews_the_file_up() {
        const s = setup();
        const file = part(s, "scarabMeal"), crumbs = part(s, "scarabCrumbs");
        start(s, "drop");
        const left = each(s, () => file.visible ? file.implicitHeight : 0);
        verify(changes(left).length >= 4, "in bites: " + left);
        for (let i = 1; i < left.length; i++) verify(left[i] <= left[i - 1]);
        compare(left[left.length - 1], 0);
        s.face.reactionFrame = 5;
        compare(crumbs.visible, true);
    }

    function test_every_act_leaves_nothing_behind() {
        const s = setup();
        const extras = ["scarabMeal", "scarabCore", "scarabEdge", "scarabCargo", "scarabCrumbs", "scarabling0", "scarabling5"];
        for (const kind of Object.keys(s.face.events)) {
            start(s, kind);
            each(s, () => 0);
            s.face.stopReaction();
            for (const name of extras) compare(part(s, name).visible, false, kind + ": " + name);
            compare(part(s, "scarabBody").x, 0, kind);
            compare(part(s, "scarabBody").y, 0, kind);
            compare(part(s, "scarabLift").visible, true, kind);
            compare(s.art.lens, "open", kind);
        }
    }
}
