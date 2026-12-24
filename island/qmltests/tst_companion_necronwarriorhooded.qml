import QtQuick
import QtTest
import "../plasma-anchor/contents/ui" as Panel

// Necron Warrior (Hooded): his looks, his idle habit and how he acts out each desktop event, frame by frame.
TestCase {
    id: suite
    name: "NecronWarriorHooded"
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
            character: "necronwarriorhooded"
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
    function plates(side) {
        return [0, 1, 2, 3, 4].map(level => part("hoodedPlate" + side + level));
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
        holds("blink", () => face.blink = 0.08, () => face.blink = 1, () => verify(eyes()[0] !== restEyes));
        holds("hover", () => face.happy = true, () => face.happy = false, () => verify(part("hoverMark").visible));
        holds("doze", () => face.sleepy = true, () => face.sleepy = false, () => verify(eyes()[0].includes("e")));
        holds("waiting", () => face.waiting = true, () => face.waiting = false, () => verify(eyes()[0] !== restEyes));
        holds("startle", () => {
            face.reaction = "notify";
            face.reactionFrame = 1;
        }, () => face.stopReaction(), () => verify(eyes()[0].includes("W")));
        holds("jump", () => face.reaction = "jump", () => face.stopReaction(), () => verify(eyes()[0].includes("W")));
    }

    function test_plates_mirror_each_other() {
        const left = plates("Left"), right = plates("Right");
        for (let level = 0; level < 5; level++) {
            compare(right[level].x, 26 - left[level].x - left[level].width);
            compare(right[level].y, left[level].y);
            compare(JSON.stringify(right[level].rows), JSON.stringify(left[level].rows.map(art.mirrored)));
        }
        verify(left[4].y + left[4].rows.length === 26 && left[4].y > 17, "the headdress falls past the jaw");
        verify(left[4].rows[3].includes("YYYYYY"), "gold hems");
    }

    function test_done_ripples_top_to_bottom() {
        const rest = plates("Left").map(plate => plate.y), peak = [];
        act("done", frame => plates("Left").forEach((plate, level) => {
            compare(plates("Right")[level].y, plate.y, "both sides together");
            if (rest[level] - plate.y === 2) peak.push([level, frame]);
        }));
        compare(JSON.stringify(peak), "[[0,2],[1,4],[2,6],[3,8],[4,10]]", "each plate peaks after the one above");
    }

    function test_error_shears_rows_then_realigns() {
        const glitch = part("hoodedGlitch");
        act("error", frame => {
            verify(glitch.visible && !part("hoodedHead").visible);
            compare(glitch.rows.length, 26);
            const moved = glitch.rows.filter((row, y) => row !== art.whole[y]).length;
            compare(moved > 0, frame <= 13, "sheared until frame 13: " + frame);
            if (frame >= 3 && frame <= 8 && frame !== 5) {
                compare(art.eyeShape(1), "dark", "one eye out");
                verify(art.eyeShape(0) !== "dark");
            }
        });
        verify(!glitch.visible);
    }

    function test_the_flattened_head_matches_the_parts() {
        face.react("error");
        findChild(face, "companionReactionTimer").stop();
        face.reactionFrame = 16;
        const flat = grabImage(face);
        face.stopReaction();
        const whole = grabImage(face);
        let different = 0;
        for (let y = 0; y < 26; y++)
            for (let x = 0; x < 26; x++)
                if (flat.pixel(x, y) !== whole.pixel(x, y)) different++;
        verify(different <= 4, "only the brow gem differs, not " + different + " pixels");
    }

    function test_timer_spreads_the_hood_and_burns_a_glyph() {
        const glyph = part("hoodedGlyph"), rest = plates("Left").map(plate => plate.x);
        let strokes = 0;
        act("timer", frame => {
            const out = plates("Left").map((plate, level) => rest[level] - plate.x);
            if (frame === 1) compare(JSON.stringify(out), "[-1,-1,-1,-1,0]", "draws in first");
            if (frame >= 4 && frame <= 21) compare(JSON.stringify(out), "[2,2,1,-1,-2]", "wide at the top like a cobra");
            compare(glyph.visible, frame >= 7 && frame <= 21);
            if (frame >= 7 && frame <= 13) {
                const cut = Object.keys(glyph.colors).length;
                compare(cut, strokes + 1, "one stroke a frame");
                strokes = cut;
            }
            compare(art.burning, frame >= 15 && frame <= 20);
        });
    }

    function test_soon_lights_one_eye_then_the_other() {
        act("soon", frame => {
            const lit = eyes().map(rows => rows.includes("W"));
            if (frame === 3 || frame === 4) compare(eyes().join(""), "", "both eyes out");
            if (frame === 6) compare(JSON.stringify(lit), "[true,false]", "left first");
            if (frame === 10) compare(JSON.stringify(lit), "[false,true]", "then right");
            if (frame === 12) compare(JSON.stringify(lit), "[true,true]");
        });
    }

    function test_files_run_glyphs_down_the_plates() {
        const glyphs = [part("hoodedGlyphs0"), part("hoodedGlyphs1")];
        let last = 0;
        act("files", frame => {
            compare(glyphs[0].visible, frame <= 14);
            if (frame > 14) return;
            verify(glyphs[0].head > last, "always downward");
            last = glyphs[0].head;
            compare(glyphs[1].x, 26 - glyphs[0].x - 3, "one column on each side");
        });
    }

    function test_drop_is_drawn_into_the_open_jaw() {
        const jaw = part("hoodedJaw"), page = part("hoodedPage"), rest = jaw.y;
        const sizes = [];
        act("drop", frame => {
            if (frame <= 8) sizes.push(page.rows.length);
            if (frame >= 3 && frame <= 8) compare(jaw.y, rest + 4, "the jaw hangs open");
            compare(part("hoodedStream").visible, frame >= 3 && frame <= 8);
            if (frame === 10) {
                compare(jaw.y, rest, "and snaps shut");
                verify(eyes()[0].includes("W"));
            }
        });
        compare(JSON.stringify(sizes), "[4,6,5,4,3,2,1,0]", "the file rises into view, then goes row by row");
    }
}
