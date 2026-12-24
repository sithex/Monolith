import QtQuick
import QtTest
import "../plasma-anchor/contents/ui" as Panel

// Necron Warrior: his looks, his idle habit and how he acts out each desktop event, frame by frame.
TestCase {
    id: suite
    name: "NecronWarrior"
    width: 220
    height: 220
    visible: true
    when: windowShown

    Component {
        id: factory
        Panel.Companion {
            x: 80
            y: 80
            width: preferredSize
            height: preferredSize
            character: "necronwarrior"
            motion: true
            screenArea: Qt.rect(-2000, -2000, 4000, 4000)
        }
    }

    property var face
    property var art
    function init() {
        face = createTemporaryObject(factory, suite);
        art = face.art;
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 2000);
        tryCompare(face, "glance", 0, 2000);
        look(0, 0);
    }
    function part(name) {
        const item = findChild(art, name);
        verify(item, name);
        return item;
    }
    function look(dx, dy) {
        const c = face.mapToGlobal(face.width / 2, face.height / 2);
        face.pointerX = c.x + dx;
        face.pointerY = c.y + dy;
        face.pointerAt = Math.max(Date.now(), face.pointerAt + 1);
        tryVerify(() => face.shownX === face.targetX && face.shownY === face.targetY, 2000, "gaze settles");
    }
    // Every drawn pixel run, in slot coordinates without the brain's shared hop; each must sit on
    // whole pixels inside the slot.
    function picture() {
        const out = [];
        const walk = item => {
            if (!item.visible) return;
            if (item instanceof Rectangle && item.width > 0 && item.height > 0) {
                const at = item.mapToItem(art, 0, 0);
                const box = [at.x, at.y, at.x + item.width, at.y + item.height];
                for (const v of box) compare(v, Math.round(v), "whole pixels " + box);
                verify(box[0] >= 0 && box[1] >= 0 && box[2] <= 26 && box[3] <= 26, "inside the slot " + box);
                out.push(box.concat(item.color.toString()));
            }
            for (let i = 0; i < item.children.length; i++) walk(item.children[i]);
        };
        walk(art);
        return JSON.stringify(out);
    }
    // Runs `kind`, calling check(frame) on each frame, and expects the exact earlier picture afterwards.
    function act(kind, check) {
        const rest = picture();
        face.react(kind);
        compare(face.reaction, kind);
        findChild(face, "companionReactionTimer").stop();
        for (let frame = 1; frame <= face.events[kind].frames; frame++) {
            face.reactionFrame = frame;
            const drawn = picture();
            if (frame === 1) verify(drawn !== rest, kind + " opens with a pose of its own");
            check(frame);
        }
        face.stopReaction();
        compare(picture(), rest, kind + " settles to the picture before it");
    }
    function eyes() {
        return [part("companionEye0"), part("companionEye1")].map(eye => eye.rows.join("/"));
    }

    function test_rest_is_a_bare_battered_skull() {
        compare(face.preferredSize, 26);
        const left = part("warriorCraniumLeft"), right = part("warriorCraniumRight");
        compare(left.y, 0);
        compare(left.rows.length + art.mask.length + art.jaw.length, 24, "the skull is 24 px tall");
        verify(left.rows[0].endsWith("OOOOOO") && right.rows[0].startsWith("OOOOOO"), "flat-topped cranium");
        verify(right.rows.join("").includes("r") && !left.rows.join("").includes("r"), "one chipped, rusted corner");
        const width = row => row.lastIndexOf("O") - row.indexOf("O");
        verify(width(art.mask[0]) > width(art.jaw[0]) && width(art.jaw[0]) > width(art.jaw[6]), "tapers from brow to chin");
        compare(art.jaw[1].slice(8, 18), "HxHxHHxHxH", "vertical mouth slits");
        // The sockets drop toward the nose.
        verify(art.mask[2].indexOf("x") < art.mask[5].indexOf("x"));
        verify(part("companionEye0").rows.length >= 2 && part("companionEye0").rows[0].length >= 3);
        for (const gun of ["warriorFlayer", "warriorFlayerRaised", "warriorBeam", "warriorBlast"])
            verify(!part(gun).visible, "no gun at rest: " + gun);
    }

    function test_gaze_turns_the_skull() {
        const poses = new Set([picture()]);
        for (const p of [[-900, 0, -1], [900, 0, 1], [0, -900, 0], [0, 900, 0]]) {
            look(p[0], p[1]);
            compare(part("warriorHead").x, p[2]);
            poses.add(picture());
        }
        compare(poses.size, 5);
    }

    function test_looks() {
        const rest = picture(), restEyes = eyes()[0];
        const shown = new Set([rest]);
        const holds = (what, set, clear, check) => {
            set();
            check();
            verify(!shown.has(picture()), what + " has its own picture");
            shown.add(picture());
            clear();
            compare(picture(), rest, what + " ends at rest");
        };
        holds("blink", () => face.blink = 0.08, () => face.blink = 1, () => compare(part("companionEye0").rows.length, 1));
        holds("hover", () => face.happy = true, () => face.happy = false, () => {
            verify(part("hoverMark").visible);
            verify(!part("companionEye0").visible);
        });
        holds("doze", () => face.sleepy = true, () => face.sleepy = false, () => {
            compare(eyes()[0], ".ee.");
            compare(part("warriorHead").y, 1, "the head sinks");
        });
        holds("waiting", () => face.waiting = true, () => face.waiting = false, () => verify(eyes()[0] !== restEyes));
        holds("startle", () => {
            face.reaction = "notify";
            face.reactionFrame = 1;
        }, () => face.stopReaction(), () => verify(eyes()[0].includes("W")));
        holds("jump", () => face.reaction = "jump", () => face.stopReaction(), () => verify(eyes()[0].includes("W")));
    }

    function test_habit_fires_the_flayer_at_the_pointer() {
        const rest = picture();
        const flayer = part("warriorFlayer"), beam = part("warriorBeam");
        compare(art.habitFrames, 8);
        const drawn = {};
        for (const direction of [1, -1]) {
            art.habitDirection = direction;
            drawn[direction] = [];
            for (let frame = 1; frame <= 8; frame++) {
                art.habitFrame = frame;
                picture();
                verify(flayer.visible);
                compare(beam.visible, frame >= 4 && frame <= 6, "fires on frames 4 to 6");
                if (beam.visible) compare(beam.x, direction > 0 ? 17 : 0, "the bolt leaves on the pointer's side");
                drawn[direction].push(flayer.rows);
            }
        }
        compare(JSON.stringify(drawn[-1]), JSON.stringify(drawn[1].map(rows => rows.map(art.mirrored))));
        art.resetHabit();
        compare(picture(), rest);
    }

    function test_done_is_a_stiff_nod() {
        const depth = [], bright = [];
        act("done", frame => {
            depth.push(part("warriorHead").y);
            if (eyes()[0].includes("W")) bright.push(frame);
        });
        compare(Math.max(...depth), 5, "a deep nod");
        compare(depth[15], 0);
        compare(JSON.stringify(bright), "[5,6]", "the eyes pulse once, at the bottom of the nod");
    }

    function test_error_falls_apart_and_reanimates() {
        act("error", frame => {
            const at = ["warriorCraniumLeft", "warriorCraniumRight", "warriorMask", "warriorJaw"].map(name => part(name).y);
            const settled = JSON.stringify(at) === "[0,0,9,17]";
            compare(settled, frame === 1 || frame >= 14, "in pieces on frames 2 to 13: " + frame);
            if (frame === 6) {
                verify(at[0] >= 11 && at[1] >= 11, "the cranium lies on the ground");
                compare(eyes().join(""), "", "the eyes are dead");
            }
            compare(part("warriorFracture").visible, frame === 1 || frame >= 14, "cracks before, welds after");
            if (frame === 16) verify(eyes()[0].includes("W"), "the eyes relight");
        });
    }

    function test_timer_charges_and_blasts_upward() {
        const flayer = part("warriorFlayerRaised"), blast = part("warriorBlast");
        let charge = 0;
        act("timer", frame => {
            compare(flayer.visible, frame < 24);
            compare(blast.visible, frame >= 15 && frame <= 20);
            if (frame <= 14) {
                verify(flayer.charge === charge || flayer.charge === charge + 1, "one coil at a time");
                charge = flayer.charge;
            }
            if (frame === 14) compare(charge, 5, "every coil is lit before the blast");
            if (frame === 16) {
                compare(blast.y, 0, "the blast reaches the top of the slot");
                compare(art.skullColors, art.litMetal, "and lights the skull");
            }
        });
    }

    function test_soon_snaps_left_right_and_centre() {
        const turns = [];
        act("soon", frame => {
            const x = part("warriorHead").x;
            if (turns[turns.length - 1] !== x) turns.push(x);
            if (frame === 12) compare(part("companionEye0").rows.length, 1, "the eyes narrow to slits");
        });
        compare(JSON.stringify(turns), "[-2,2,0]", "snaps, with nothing in between");
    }

    function test_files_scan_passes_down_the_skull() {
        const line = part("warriorScanLine");
        act("files", frame => {
            compare(line.visible, frame <= 13);
            if (line.visible) compare(line.y, 2 * frame - 2);
        });
    }

    function test_drop_flays_the_file_layer_by_layer() {
        const flaying = part("warriorFlaying");
        let gone = -1;
        act("drop", frame => {
            compare(flaying.visible, frame <= 11);
            verify(flaying.gone >= gone, "the file only shrinks");
            gone = flaying.gone;
            if (frame === 1) compare(gone, 0, "starts whole");
            if (frame === 9) verify(eyes()[0].includes("W"), "the eyes flare as they absorb it");
        });
        compare(gone, flaying.page.length);
    }
}
