import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// Pixel-art companions: real pointer input moves
// the artwork, all drawing stays on whole pixels inside the character's own square slot (20–26 px) in every state,
// sub-pixel brain jitter draws nothing, and the hover/habit/sleep looks appear.
TestCase {
    id: suite
    name: "CompanionPixel"
    width: 220; height: 220; visible: true; when: windowShown
    readonly property var ids: ["isaac", "companioncube", "nurgling", "hollowknight", "frog", "necronwarrior", "necronwarriorhooded", "necronoverlord", "canoptekscarab", "eyeofsauron", "mushroom", "sonichu", "drizzle"]

    Component {
        id: factory
        Panel.Companion {
            x: 80; y: 80; width: preferredSize; height: preferredSize
            motion: true
            screenArea: Qt.rect(-2000, -2000, 4000, 4000)
        }
    }
    function movePointer(face, dx, dy) {
        const c = face.mapToGlobal(face.width / 2, face.height / 2);
        face.pointerX = c.x + dx;
        face.pointerY = c.y + dy;
        face.pointerAt = Math.max(Date.now(), face.pointerAt + 1);
    }
    // Moves the pointer and returns as soon as the eyes have reached where they are headed.
    function point(face, dx, dy) {
        movePointer(face, dx, dy);
        tryVerify(() => face.shownX === face.targetX && face.shownY === face.targetY, 2000, "gaze settles");
    }
    // Moves the pointer and watches for longer than a glide: for checks that nothing moves.
    function pointAndWatch(face, dx, dy) {
        movePointer(face, dx, dy);
        wait(210);
    }
    // Every drawn pixel run, in face coordinates.
    function runs(item, face, out) {
        if (!item.visible) return out;
        if (item instanceof Rectangle && item.width > 0 && item.height > 0) {
            const a = item.mapToItem(face, 0, 0), b = item.mapToItem(face, item.width, item.height);
            out.push({ x0: Math.min(a.x, b.x), y0: Math.min(a.y, b.y), x1: Math.max(a.x, b.x), y1: Math.max(a.y, b.y), aa: item.antialiasing, c: item.color.toString() });
        }
        for (let i = 0; i < item.children.length; i++) runs(item.children[i], face, out);
        return out;
    }
    // A signature of what's drawn: changes iff the picture changes.
    function picture(face) {
        // Let a brain blink or side glance finish first: they're not the thing under test.
        tryCompare(face, "blink", 1, 2000);
        tryCompare(face, "glance", 0, 2000);
        return JSON.stringify(runs(face.art, face, []).map(r => [r.x0, r.y0, r.x1, r.y1, r.c]));
    }
    function checkBounds(face, what) {
        for (const r of runs(face.art, face, [])) {
            verify(!r.aa, what + ": pixel art must not antialias");
            for (const v of [r.x0, r.y0, r.x1, r.y1]) compare(v, Math.round(v), what + ": whole pixels " + JSON.stringify(r));
            const s = face.preferredSize;
            verify(r.x0 >= 0 && r.y0 >= 0 && r.x1 <= s && r.y1 <= s, what + ": inside slot " + JSON.stringify(r));
        }
    }

    function test_tracking_data() { return ids.map(id => ({ tag: id, id: id })); }
    function test_tracking(data) {
        const f = createTemporaryObject(factory, suite, { character: data.id });
        point(f, 0, 0);
        const centre = picture(f);
        const seen = {};
        for (const p of [["left", -900, 0], ["right", 900, 0], ["down", 0, 900]]) {
            point(f, p[1], p[2]);
            seen[p[0]] = picture(f);
            verify(seen[p[0]] !== centre, data.id + " must visibly respond to pointer " + p[0]);
        }
        verify(seen.left !== seen.right, data.id + " left and right poses differ");
        // Sub-pixel jitter with fresh timestamps draws nothing new.
        point(f, 0, 0);
        const still = picture(f);
        for (let i = 0; i < 10; i++) {
            pointAndWatch(f, (i % 2) * 0.3, 0.3);
            compare(picture(f), still, data.id + " jitter must not redraw");
        }
        // Another monitor: holds the pose.
        point(f, 900, 0);
        const held = picture(f);
        f.screenArea = Qt.rect(5000, 5000, 10, 10);
        pointAndWatch(f, -900, 900);
        compare(picture(f), held, data.id + " holds still when unattended");
    }

    function test_states_data() { return ids.map(id => ({ tag: id, id: id })); }
    function test_states(data) {
        const f = createTemporaryObject(factory, suite, { character: data.id }), a = f.art;
        compare(a.gazeScale, 1);
        for (const p of [[-900, -900], [0, 0], [900, 900], [-900, 300], [900, -300], [40, 30]]) {
            point(f, p[0], p[1]);
            a.lastHabitAt = 0; a.startHabit(); a.resetHabit();
            for (let fr = 0; fr <= a.habitFrames; fr++) { a.habitFrame = fr; checkBounds(f, data.id + " habit " + fr); }
            a.habitFrame = 0;
            f.happy = true; checkBounds(f, data.id + " hover"); f.happy = false;
            f.blink = 0.08; checkBounds(f, data.id + " blink"); f.blink = 1;
        }
        point(f, 0, 0);
        const normal = picture(f);
        f.happy = true;
        verify(findChild(a, "hoverMark").visible, "hover mark");
        verify(picture(f) !== normal, "hover looks different");
        f.happy = false;
        f.sleepy = true; f.lid = 0.42;
        checkBounds(f, data.id + " asleep");
        verify(picture(f) !== normal, "dozing looks different");
        f.sleepy = false; f.lid = 1;
        point(f, 0, 0);
        // A real burst from the brain's idle blink changes the drawing and settles back.
        a.lastHabitAt = 0;
        f.blinked(true);
        verify(a.habitRunning);
        let changed = false;
        for (let i = 0; i < a.habitFrames; i++) { wait(125); if (picture(f) !== normal) changed = true; }
        verify(changed, data.id + " habit is visible");
        tryCompare(a, "habitRunning", false, 1600);
        const after = picture(f);
        compare(after, normal, data.id + " settles back");
    }

    function test_nurgling_giggle_and_doze() {
        const f = createTemporaryObject(factory, suite, { character: "nurgling" }), a = f.art;
        compare(f.preferredSize, 26);
        const body = findChild(a, "nurglingBody");
        const poses = new Set();
        for (const p of [[0, 0], [-900, 0], [900, 0], [0, -900], [0, 900]]) {
            point(f, p[0], p[1]);
            poses.add(picture(f));
            if (p[0] < 0) compare(body.x, -1, "Nurgling leans 1 px left");
            else if (p[0] > 0) compare(body.x, 1, "Nurgling leans 1 px right");
            else compare(body.x, 0, "Nurgling centered");
        }
        compare(poses.size, 5, "Nurgling center and L/R/U/D poses all differ");
        point(f, 0, 0);
        const rest = picture(f);

        const pupil = findChild(a, "companionEye0");
        const fly = findChild(a, "nurglingFly");
        const mouth = findChild(a, "nurglingMouth");
        verify(pupil.visible);
        verify(!fly.visible);
        f.blink = 0.08;
        verify(!pupil.visible, "blink closes the eye");
        f.blink = 1;

        f.happy = true;
        verify(findChild(a, "hoverMark").visible, "hover sticks tongue out");
        verify(!pupil.visible, "hover squints happily");
        f.happy = false;

        a.habitFrame = 1;
        compare(body.x, -1);
        verify(fly.visible);
        verify(!pupil.visible, "laughter squints");
        const flyX = fly.x;
        a.habitFrame = 2;
        compare(body.x, 1);
        verify(fly.x !== flyX, "the fly circles the horn");
        a.resetHabit();
        compare(body.x, 0);
        verify(!fly.visible);
        compare(picture(f), rest, "giggle settles back to exact rest picture");

        f.sleepy = true;
        verify(!pupil.visible, "doze closes the eye");
        verify(mouth.visible, "doze shows sleeping mouth with snot bubble");
        verify(fly.visible, "the fly lands while dozing");
        compare(fly.y, 0);
        f.sleepy = false;
        compare(picture(f), rest, "waking from doze restores exact rest picture");
    }

    function test_directional_habits() {
        // Mushroom's reference bob is vertical, not the old pointer-directed spore puff.
        for (const id of ["isaac", "hollowknight", "frog", "necronwarrior", "necronwarriorhooded", "eyeofsauron", "sonichu"]) {
            const f = createTemporaryObject(factory, suite, { character: id }), a = f.art;
            point(f, 900, 200);
            a.lastHabitAt = 0; a.startHabit();
            compare(a.habitDirection, 1, id + " toward the pointer (right)");
            a.resetHabit();
            point(f, -900, 200);
            a.lastHabitAt = 0; a.startHabit();
            compare(a.habitDirection, -1, id + " toward the pointer (left)");
            a.resetHabit();
        }
    }

    function test_hollowknight_mask_and_nail() {
        const f = createTemporaryObject(factory, suite, { character: "hollowknight" }), a = f.art;
        compare(f.preferredSize, 26);
        const eye = findChild(a, "companionEye0"), head = findChild(a, "knightHead"), cloak = findChild(a, "knightCloak");
        const poses = new Set();
        for (const p of [[0, 0], [0, -900], [0, 900], [-900, 0], [900, 0]]) {
            point(f, p[0], p[1]);
            poses.add(picture(f));
            if (p[0] < 0) compare(head.x, -1, "Knight leans 1 px left");
            else if (p[0] > 0) compare(head.x, 1, "Knight leans 1 px right");
            else compare(head.x, 0, "Knight centered");
        }
        compare(poses.size, 5, "each gaze direction has its own picture");
        point(f, 0, 0);
        const rest = picture(f);
        verify(eye.rows.join("").includes("G"));
        f.blink = 0.08;
        compare(eye.rows.length, 1, "blink closes the socket to a slit");
        f.blink = 1;

        // Hover tilts head, brightens glints, and shows soul-wisp.
        f.happy = true;
        verify(findChild(a, "hoverMark").visible, "hover shows soul-wisp");
        compare(head.x, -1, "hover tilts head left 1 px");
        compare(head.y, 2, "hover tilts head down 1 px");
        f.happy = false;

        // Doze huddles into cloak and narrows sockets to thin lines.
        const raisedY = head.y;
        const restCloakRows = JSON.stringify(cloak.rows);
        f.sleepy = true;
        compare(head.y, raisedY + 2, "the Knight huddles into the cloak while dozing");
        verify(JSON.stringify(cloak.rows) !== restCloakRows, "doze swaps to tucked sitting cloak");
        verify(!eye.rows.join("").includes("G"));
        f.sleepy = false;
        compare(picture(f), rest, "waking from doze settles to exact rest picture");

        const slash = findChild(a, "knightSlash");
        a.habitDirection = 1;
        a.habitFrame = 2;
        const right = slash.rows;
        const rightX = slash.x;
        a.habitDirection = -1;
        compare(slash.x, f.preferredSize - rightX - slash.width);
        compare(JSON.stringify(slash.rows), JSON.stringify(right.map(
            row => row.padEnd(slash.width, ".").split("").reverse().join(""))));
        a.resetHabit();
        compare(picture(f), rest, "nail slash settles to exact rest picture");
    }

    function test_necronwarriorhooded_headdress_and_scan() {
        const f = createTemporaryObject(factory, suite, { character: "necronwarriorhooded" }), a = f.art;
        compare(f.preferredSize, 26);
        const mask = findChild(a, "hoodedMask"), jaw = findChild(a, "hoodedJaw"), crest = findChild(a, "hoodedCrest");
        const eye = findChild(a, "companionEye0"), eye1 = findChild(a, "companionEye1");
        const plates = [0, 1, 2, 3, 4].map(level => findChild(a, "hoodedPlateLeft" + level));
        const line = findChild(a, "hoodedScanLine"), glow = findChild(a, "hoodedAfterglow");
        verify(!line.visible && !glow.visible, "no scan at rest");
        const poses = new Set();
        for (const p of [[0, 0], [-900, 0], [900, 0], [0, -900], [0, 900]]) {
            point(f, p[0], p[1]);
            poses.add(picture(f));
            compare(mask.x, Math.sign(p[0]), "the mask turns 1 px inside the hood");
            compare(mask.y, Math.sign(p[1]), "and tilts 1 px");
            compare(crest.x, 6, "the headdress stays put");
        }
        compare(poses.size, 5, "Necron Warrior (Hooded) center and L/R/U/D poses all differ");
        point(f, 0, 0);
        const rest = picture(f);
        compare(crest.y, 0);
        compare(crest.rows[0], ".OOOOOOOOOOOO.", "flat-topped crest at the top of the slot");
        for (let level = 1; level < 5; level++) verify(plates[level].x <= plates[level - 1].x, "plates widen downward");
        compare(plates[4].x, 0);
        compare(plates[4].y + plates[4].height, 26, "the headdress reaches the bottom, past the jaw");
        compare(jaw.rows[0], "HxHxxHxH", "vertical mouth slits");
        verify(jaw.rows[8].trim().replace(/\./g, "").length < jaw.rows[0].length, "the jaw tapers to a narrow chin");
        // The brow is solid over the socket and comes down to the nose.
        compare(a.mask[1].indexOf("."), -1);
        verify(a.mask[2].indexOf("H") < a.mask[3].indexOf("W"), "sockets angle toward the nose");
        verify(eye.rows.length >= 2 && eye.rows[0].length >= 3, "eyes at least 3x2");
        compare(eye1.x, 26 - eye.x - eye.width, "eyes mirror each other");

        // Blink: glow narrows to a 1 px slit.
        f.blink = 0.08;
        compare(eye.rows.length, 1, "blink narrows eye glow to a thin slit");
        f.blink = 1;

        // Hover: eyes flare and fill the sockets (`hoverMark`).
        f.happy = true;
        verify(findChild(a, "hoverMark").visible, "hover flare visible");
        verify(!eye.visible, "normal eyes hidden during hover flare");
        f.happy = false;
        compare(picture(f), rest, "unhover restores exact rest picture");

        // Doze (stasis): an ember at the bottom of each socket, the mask in shadow.
        const lit = findChild(a, "hoodedMask0").colors.H;
        f.sleepy = true;
        compare(eye.y, 12, "stasis ember sits at bottom of socket");
        compare(JSON.stringify(eye.rows), JSON.stringify([".ee."]), "stasis ember eye glow");
        verify(findChild(a, "hoodedMask0").colors.H !== lit, "stasis shadows the mask");
        f.sleepy = false;
        compare(picture(f), rest, "waking from stasis restores exact rest picture");

        // Idle habit: a scan plane crosses the whole slot toward the pointer, glowing metal behind it.
        const sweeps = {};
        for (const direction of [1, -1]) {
            a.habitDirection = direction;
            sweeps[direction] = [];
            for (let frame = 1; frame <= a.habitFrames; frame++) {
                a.habitFrame = frame;
                verify(line.visible && glow.visible);
                compare(line.width, 1);
                compare(line.height, 26, "the plane is as tall as the slot");
                verify(direction > 0 ? glow.x + glow.width === line.x : glow.x === line.x + 1, "the glow trails the plane");
                checkBounds(f, "scan " + direction + "/" + frame);
                sweeps[direction].push(line.x);
            }
        }
        compare(sweeps[1][7], 25);
        for (let i = 1; i < 8; i++) verify(sweeps[1][i] > sweeps[1][i - 1], "always toward the pointer");
        compare(JSON.stringify(sweeps[-1]), JSON.stringify(sweeps[1].map(x => 25 - x)), "mirrored to the left");
        a.resetHabit();
        compare(picture(f), rest, "the scan settles to exact rest picture");
    }

    function test_mushroom_reference_bob() {
        const f = createTemporaryObject(factory, suite, { character: "mushroom" }), a = f.art;
        point(f, 0, 0);
        compare(f.preferredSize, 26);
        compare(a.habitFrames, 8);
        compare(a.habitInterval, 200);
        const cap = findChild(a, "mushroomCap"), body = findChild(a, "mushroomBody");
        const skin = findChild(a, "mushroomSkin"), eye = findChild(a, "companionEye0");
        const settled = picture(f);
        compare(JSON.stringify(eye.rows), JSON.stringify(["EH", "EE", "EE"]));
        point(f, 0, -900);
        const up = picture(f);
        point(f, 0, 900);
        verify(picture(f) !== up, "mushroom up and down gaze differ");
        point(f, 0, 0);
        a.habitFrame = 1;
        compare(cap.y, 1); compare(body.y, 17);
        compare(skin.rows.length, 9);
        a.habitFrame = 2;
        compare(cap.y, 1); compare(body.y, 17);
        compare(skin.rows.length, 8);
        compare(skin.rows[1].indexOf("K"), skin.settledRows[1].indexOf("K") - 1);
        compare(skin.rows[1].lastIndexOf("K"), skin.settledRows[1].lastIndexOf("K") + 1);
        a.habitFrame = 4;
        compare(cap.y, 0); compare(body.y, 16);
        compare(picture(f), settled, "spring returns to approved settled pixels");
        a.habitFrame = 8;
        compare(JSON.stringify(eye.rows), JSON.stringify(["EE"]), "reference last-frame blink");
        a.resetHabit();
        compare(picture(f), settled, "bob settles exactly to frame zero");
        f.blink = 0.08;
        compare(JSON.stringify(eye.rows), JSON.stringify(["EE"]), "brain blink is a two-pixel line");
        f.blink = 1;
        f.sleepy = true; f.lid = 0.42;
        compare(JSON.stringify(eye.rows), JSON.stringify(["bb", "EE", "EE"]), "half-closed doze lids");
    }



    function test_companioncube_turn_and_states() {
        const f = createTemporaryObject(factory, suite, { character: "companioncube" }), a = f.art;
        compare(f.preferredSize, 26);
        const cube = findChild(a, "cubePose");
        const heart = findChild(a, "cubeHeart");
        const mark = findChild(a, "hoverMark");

        const poses = new Set();
        for (const p of [[0, 0], [-900, 0], [900, 0], [0, -900], [0, 900]]) {
            point(f, p[0], p[1]);
            poses.add(picture(f));
        }
        compare(poses.size, 5, "Companion Cube L/R/U/D and center poses all differ");
        point(f, 0, 0);
        const rest = picture(f);
        const restHeartRows = heart.rows.length;
        const restHeartColor = String(a.heartColors.K);

        // Blink narrows heart slightly.
        f.blink = 0.08;
        verify(heart.rows.length < restHeartRows, "blink softens heart");
        f.blink = 1;

        // Hover brightens heart and floats tiny heart above.
        f.happy = true;
        verify(mark.visible);
        verify(String(a.heartColors.K) !== restHeartColor);
        f.happy = false;

        // Doze dims heart; waiting turns heart to face.alertColor.
        f.sleepy = true;
        verify(String(a.heartColors.K) !== restHeartColor);
        f.sleepy = false;
        f.waiting = true;
        compare(String(a.heartColors.H), String(f.alertColor));
        f.waiting = false;

        // Idle habit: thump-thump (frames 1 & 3 grow heart) + tiny heart drifts up (3..5).
        a.habitFrame = 1;
        compare(cube.y, -1);
        verify(heart.rows.length > restHeartRows, "beat 1 grows heart");
        a.habitFrame = 3;
        compare(cube.y, 0);
        verify(heart.rows.length > restHeartRows, "beat 2 grows heart");
        verify(mark.visible);
        const startY = mark.y;
        a.habitFrame = 5;
        verify(mark.y < startY, "tiny heart drifts up");
        a.resetHabit();
        compare(picture(f), rest, "heartbeat settles to exact rest picture");
    }

    // A gaze target reversed mid-glide must end at the new target (it used to compare
    // with the half-animated value, skip the update and finish the stale glide).
    function test_reversed_glide_settles() {
        const f = createTemporaryObject(factory, suite, { character: "frog" });
        point(f, 0, 0);
        compare(f.shownY, 0);
        f.sleepy = true;
        f.sleepy = false;
        wait(300);
        compare(f.shownY, 0, "eyes return from a cancelled doze look");
        f.glance = 0.09;
        f.glance = 0;
        wait(300);
        compare(f.shownX, 0, "eyes return from a cancelled glance");
    }

    function test_pixel_sprite() {
        const s = createTemporaryObject(Qt.createComponent("../plasma-anchor/contents/ui/characters/PixelSprite.qml"), suite,
            { rows: ["aab.", "..bb"], colors: { a: "#ff0000", b: "#00ff00" } });
        compare(s.width, 4); compare(s.height, 2);
        compare(s.runs.length, 3);
        compare(JSON.stringify(s.runs.map(r => [r.x, r.y, r.w])), JSON.stringify([[0, 0, 2], [2, 0, 1], [2, 1, 2]]));
        // Unknown keys never index the prototype.
        s.rows = ["c"]; s.colors = { a: "#fff" };
        compare(s.runs.length, 0);
        s.rows = ["constructor"]; compare(s.runs.length, 0);
        // A rebinding that draws the same picture keeps the existing runs (no rebuild).
        s.rows = ["aab.", "..bb"]; s.colors = { a: "#ff0000", b: "#00ff00" };
        const kept = s.runs;
        s.rows = ["aab.", "..bb"];
        verify(s.runs === kept, "same pixels must not rebuild the sprite");
        s.rows = ["aaa.", "..bb"];
        verify(s.runs !== kept);
    }
}
