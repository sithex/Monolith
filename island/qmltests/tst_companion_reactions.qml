import QtQuick
import QtTest
import "../plasma-anchor/contents/ui" as Panel

TestCase {
    id: suite
    name: "CompanionReactions"
    width: 320
    height: 120
    visible: true
    when: windowShown

    readonly property var allCharacters: [
        "blob", "isaac", "companioncube", "nurgling", "hollowknight", "frog",
        "necronwarrior", "necronwarriorhooded", "necronoverlord", "canoptekscarab", "eyeofsauron", "mushroom", "sonichu", "drizzle"
    ]

    Component {
        id: pillFactory
        Panel.PanelPill {
            x: 40
            y: 40
            width: 160
            height: 32
            companion: true
            clockText: "11:59 PM"
            dateText: "Sun, Nov 1"
        }
    }

    function setupPill(character) {
        const pill = createTemporaryObject(pillFactory, suite, { companionCharacter: character || "blob" });
        const face = findChild(pill, "notchCompanion");
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        const centre = face.mapToGlobal(face.width / 2, face.height / 2);
        pill.pointerX = centre.x;
        pill.pointerY = centre.y;
        pill.pointerAt = Math.max(Date.now(), pill.pointerAt + 1);
        wait(200);
        return { pill: pill, face: face, centre: centre };
    }

    function runs(item, face, out) {
        if (!item || !item.visible) return out;
        if (item instanceof Rectangle && item.width > 0 && item.height > 0) {
            const a = item.mapToItem(face, 0, 0);
            const b = item.mapToItem(face, item.width, item.height);
            out.push([
                Math.round(Math.min(a.x, b.x) * 4) / 4,
                Math.round(Math.min(a.y, b.y) * 4) / 4,
                Math.round(Math.max(a.x, b.x) * 4) / 4,
                Math.round(Math.max(a.y, b.y) * 4) / 4,
                item.color.toString()
            ]);
        }
        for (let i = 0; i < item.children.length; i++) runs(item.children[i], face, out);
        return out;
    }

    function signature(face) {
        return JSON.stringify(runs(face.art, face, []));
    }

    function test_notification_source_compiles() {
        const comp = Qt.createComponent("../plasma-anchor/contents/ui/NotificationSource.qml");
        compare(comp.status, Component.Ready, comp.errorString());
    }

    function test_music_bob_data() {
        return allCharacters.map(id => ({ tag: id, id: id }));
    }

    function test_music_bob(data) {
        const s = setupPill(data.id);
        const pill = s.pill, face = s.face;
        // Freeze Isaac's tear flow and blinker so only bob drives picture changes.
        face.settled = true;
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 500);
        tryCompare(face, "glance", 0, 500);

        const rest = signature(face);
        const reactionTimer = findChild(face, "companionReactionTimer");
        compare(reactionTimer.running, false);

        pill.playing = true;
        verify(face.bobbing, data.id + " must bob while playing + attended");
        compare(reactionTimer.running, false, "bob uses shared notchStepper, never a reaction timer");

        let bobChanges = 0;
        const onBob = function() { bobChanges++; };
        face.bobPxChanged.connect(onBob);

        const poses = new Set();
        const deadline = Date.now() + 1400;
        while (Date.now() < deadline && poses.size < 2) {
            poses.add(signature(face));
            wait(60);
        }
        compare(poses.size, 2, data.id + " must alternate between exactly two poses while bobbing");
        verify(poses.has(rest), data.id + " bob downbeat matches rest picture");

        bobChanges = 0;
        wait(1000);
        face.bobPxChanged.disconnect(onBob);
        verify(bobChanges >= 1 && bobChanges <= 3, data.id + " bobPx changes in 1s bounded <= 3, got " + bobChanges);

        pill.playing = false;
        compare(face.bobPx, 0);
        compare(face.bobbing, false);
        compare(signature(face), rest, data.id + " snaps back to exact rest picture when paused");
        compare(reactionTimer.running, false);
    }

    function test_music_bob_gates() {
        const s = setupPill("frog");
        const pill = s.pill, face = s.face;
        const rest = signature(face);
        pill.playing = true;
        tryVerify(() => face.bobPx === 1, 1200);

        const gates = [
            ["attended", () => { face.screenArea = Qt.rect(5000, 5000, 10, 10); }, () => { face.screenArea = Qt.rect(-100000, -100000, 200000, 200000); }],
            ["visible", () => { pill.visible = false; }, () => { pill.visible = true; }],
            ["motion", () => { face.motion = false; }, () => { face.motion = true; }],
            ["frozen", () => { pill.companionFrozen = true; }, () => { pill.companionFrozen = false; }],
            ["happy", () => { face.happy = true; }, () => { face.happy = false; }],
            ["sleepy", () => { face.sleepy = true; }, () => { face.sleepy = false; }],
            ["waiting", () => { pill.waiting = true; }, () => { pill.waiting = false; }],
            ["reactive", () => { pill.companionReactive = false; }, () => { pill.companionReactive = true; }]
        ];
        for (const g of gates) {
            tryVerify(() => face.bobPx === 1, 1200, "wait for bobPx=1 before " + g[0]);
            g[1]();
            compare(face.bobbing, false, g[0] + " stops bobbing");
            compare(face.bobPx, 0, g[0] + " snaps bobPx to 0");
            if (g[0] === "attended" || g[0] === "motion" || g[0] === "frozen" || g[0] === "reactive")
                compare(signature(face), rest, g[0] + " restores rest picture");
            g[2]();
        }
        pill.playing = false;
    }

    function test_notification_reaction() {
        const s = setupPill("blob");
        const pill = s.pill, face = s.face;
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 500);
        const rest = signature(face);
        const timer = findChild(face, "companionReactionTimer");

        pill.notifyArrived();
        compare(face.reaction, "notify");
        compare(face.startled, true);
        compare(face.hopPx, 1);
        compare(face.blink, 1.25);
        compare(timer.running, true);
        const startledSig = signature(face);
        verify(startledSig !== rest, "startle pose differs from rest");

        // Transitions to down-glance (~0.25 s after start).
        tryCompare(face, "startled", false, 600);
        compare(face.hopPx, 0);
        compare(face.blink, 1);
        tryVerify(() => face.shownY > 0.5, 400);
        const glanceSig = signature(face);
        verify(glanceSig !== rest && glanceSig !== startledSig, "down-glance differs from rest and startle");

        // Settles back to exact rest picture within 1.5 s.
        tryCompare(face, "reaction", "", 1500);
        compare(timer.running, false);
        tryCompare(face, "shownY", 0, 400);
        compare(signature(face), rest, "settles back to exact rest picture");

        // Pointer following is restored afterwards (point right, notify, check returned right).
        pill.pointerX = s.centre.x + 900;
        pill.pointerY = s.centre.y;
        pill.pointerAt = Date.now() + 1;
        wait(220);
        const rightX = face.shownX;
        verify(rightX > 1, "looking right before notify");
        pill.notifyArrived();
        tryCompare(face, "startled", false, 600);
        tryVerify(() => face.shownX === 0 && face.shownY > 0.5, 400);
        tryCompare(face, "reaction", "", 1500);
        tryCompare(face, "shownX", rightX, 400);

        // Wakes a sleeping companion and restarts doze countdown.
        const drowsy = findChild(face, "companionDrowsy");
        face.sleepy = true;
        compare(face.mood, "sleeping");
        pill.notifyArrived();
        compare(face.sleepy, false);
        compare(drowsy.running, true);
        tryCompare(face, "reaction", "", 1500);

        // Unattended monitor still runs the rare bounded notification burst.
        face.screenArea = Qt.rect(5000, 5000, 10, 10);
        verify(!face.attended);
        pill.notifyArrived();
        compare(face.reaction, "notify");
        compare(face.startled, true);
        tryCompare(face, "reaction", "", 1500);
        compare(timer.running, false);
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);

        // Reduced motion: no hop, no startle, gaze still glances down once and restores.
        face.motion = false;
        pill.pointerX = s.centre.x;
        pill.pointerY = s.centre.y;
        pill.pointerAt = Date.now() + 2;
        compare(face.shownY, 0);
        pill.notifyArrived();
        compare(face.reaction, "notify");
        compare(face.startled, false);
        compare(face.hopPx, 0);
        verify(face.shownY > 0.5, "reduced-motion notification still glances down once");
        tryCompare(face, "reaction", "", 1500);
        compare(face.shownY, 0);
        compare(timer.running, false);
        face.motion = true;

        // Frozen, reactive=false, visible=false suppress notify; mid-burst freeze stops timer.
        pill.companionFrozen = true;
        pill.notifyArrived();
        compare(face.reaction, "");
        compare(timer.running, false);
        pill.companionFrozen = false;

        pill.notifyArrived();
        compare(timer.running, true);
        pill.companionFrozen = true;
        compare(face.reaction, "");
        compare(timer.running, false);
        pill.companionFrozen = false;

        pill.companionReactive = false;
        pill.notifyArrived();
        compare(face.reaction, "");
        pill.companionReactive = true;

        pill.visible = false;
        pill.notifyArrived();
        compare(face.reaction, "");
        pill.visible = true;
    }

    function test_click_and_open_jump() {
        const s = setupPill("frog");
        const pill = s.pill, face = s.face;
        findChild(face, "companionBlinker").stop();
        const timer = findChild(face, "companionReactionTimer");
        const rest = signature(face);

        let hops = [];
        const rec = function() { hops.push(face.hopPx); };
        face.hopPxChanged.connect(rec);

        // Opened() from elsewhere triggers jump sequence (2, 2, 1, 0) and settles to exact rest.
        pill.islandOpened();
        compare(face.reaction, "jump");
        compare(face.hopPx, 2);
        compare(timer.running, true);
        tryCompare(face, "reaction", "", 1000);
        compare(timer.running, false);
        compare(face.hopPx, 0);
        compare(signature(face), rest, "open jump settles to exact rest picture");
        compare(JSON.stringify(hops), JSON.stringify([2, 1, 0]));

        // Click on the pill triggers jump, and Opened() within 1 s is de-duplicated -> ONE jump!
        hops = [];
        mouseClick(pill, 72, 16);
        compare(face.reaction, "jump");
        compare(face.hopPx, 2);
        compare(timer.running, true);
        const hoveredRest = signature(face); // wait until hop settles below

        wait(80);
        pill.islandOpened();
        wait(40);
        // Repeat click during burst is also ignored.
        mouseClick(pill, 72, 16);

        tryCompare(face, "reaction", "", 1000);
        compare(timer.running, false);
        compare(face.hopPx, 0);
        compare(JSON.stringify(hops), JSON.stringify([2, 1, 0]), "click + open within 1 s produces one jump");
        verify(hoveredRest !== signature(face), "resting after click differs from jump-1 frame");

        // Opened() still within 1 s of click is suppressed even after the 0.5 s jump finished.
        hops = [];
        pill.islandOpened();
        wait(150);
        compare(face.reaction, "");
        compare(hops.length, 0);

        // After > 1 s, Opened() from elsewhere triggers a jump on its own.
        wait(950);
        pill.islandOpened();
        compare(face.reaction, "jump");
        compare(face.hopPx, 2);
        tryCompare(face, "reaction", "", 1000);
        compare(JSON.stringify(hops), JSON.stringify([2, 1, 0]));
        face.hopPxChanged.disconnect(rec);

        // Gates disable jump.
        pill.companionReactive = false;
        pill.islandOpened();
        compare(face.reaction, "");
        pill.companionReactive = true;

        face.motion = false;
        mouseClick(pill, 72, 16);
        compare(face.reaction, "");
        face.motion = true;

        pill.companionFrozen = true;
        pill.islandOpened();
        compare(face.reaction, "");
        pill.companionFrozen = false;
    }

    function test_priority_and_habit_cancellation() {
        const s = setupPill("frog");
        const pill = s.pill, face = s.face, art = face.art;
        const timer = findChild(face, "companionReactionTimer");

        // Jump overrides bob, then bob resumes when jump ends.
        pill.playing = true;
        verify(face.bobbing);
        pill.islandOpened();
        compare(face.reaction, "jump");
        compare(face.bobbing, false);
        compare(face.bobPx, 0);
        compare(face.hopPx, 2);

        // Notify replaces running jump (notify > jump).
        pill.notifyArrived();
        compare(face.reaction, "notify");
        compare(face.startled, true);
        compare(face.hopPx, 1);

        // Jump cannot replace running notify.
        pill.islandOpened();
        compare(face.reaction, "notify");

        tryCompare(face, "reaction", "", 1500);
        verify(face.bobbing, "bob resumes after burst ends");
        pill.playing = false;

        // Running reaction cancels an idle habit and suppresses new habits until it ends.
        art.lastHabitAt = 0;
        art.startHabit();
        verify(art.habitRunning);
        verify(art.habitFrame >= 1);
        pill.notifyArrived();
        compare(art.habitRunning, false, "notify cancels running habit");
        compare(art.habitFrame, 0);
        art.lastHabitAt = 0;
        art.startHabit();
        compare(art.habitRunning, false, "habit suppressed while notify runs");
        tryCompare(face, "reaction", "", 1500);
        compare(timer.running, false);

        art.lastHabitAt = 0;
        art.startHabit();
        verify(art.habitRunning);
        pill.islandOpened();
        compare(art.habitRunning, false, "jump cancels running habit");
        compare(art.habitFrame, 0);
        art.lastHabitAt = 0;
        face.blinked(true);
        compare(art.habitRunning, false, "habit suppressed while jump runs");
        tryCompare(face, "reaction", "", 1000);
        compare(timer.running, false);
    }

    function test_isaac_reactions_and_moods() {
        const s = setupPill("isaac");
        const pill = s.pill, face = s.face, art = face.art;
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 500);
        const eye = findChild(art, "companionEye0");
        const stream = findChild(art, "isaacStream");
        const mouth = findChild(art, "isaacMouth");
        const restEyeRows = JSON.stringify(eye.rows);
        const restMouthRows = JSON.stringify(mouth.rows);
        const restStreamY = stream.y;

        // Music: up-beat squeezes eyes shut happily and pauses tears.
        pill.playing = true;
        tryVerify(() => face.bobbing && face.bobPx === 1, 1400);
        verify(JSON.stringify(eye.rows) !== restEyeRows, "music up-beat squeezes eyes shut");
        const heldFlow = art.shownFlow;
        wait(160);
        if (face.bobPx === 1)
            compare(art.shownFlow, heldFlow, "tears pause on music up-beat");
        pill.playing = false;

        // Freeze tear flow so reaction settle-back checks exact pixel identity.
        face.settled = true;
        const restSig = signature(face);

        // Notification startle: eyes go taller and tears jump, then settles back.
        pill.notifyArrived();
        compare(face.startled, true);
        verify(eye.rows.length > 4, "startled eyes go wide (taller)");
        verify(stream.y < restStreamY, "startled tears jump up");
        verify(findChild(art, "isaacStartleStream").visible);
        tryCompare(face, "reaction", "", 1500);
        tryCompare(face, "shownY", 0, 400);
        compare(signature(face), restSig);

        // Jump: big open smile and tears fly up, then settles back.
        pill.islandOpened();
        compare(face.reaction, "jump");
        verify(mouth.rows.length > 3 && JSON.stringify(mouth.rows) !== restMouthRows, "jump big open smile");
        verify(stream.y < restStreamY, "jump tears fly up");
        tryCompare(face, "reaction", "", 1000);
        compare(signature(face), restSig);

        // Waiting: wide taller eyes on you.
        pill.waiting = true;
        verify(eye.rows.length > 4, "waiting widens eyes");
        pill.waiting = false;
    }

    function test_companioncube_reactions_and_moods() {
        const s = setupPill("companioncube");
        const pill = s.pill, face = s.face, art = face.art;
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 500);
        tryCompare(face, "glance", 0, 500);
        const heart = findChild(art, "cubeHeart");
        const spark = findChild(art, "cubeStartleSpark");
        const jh0 = findChild(art, "cubeJumpHeart0");
        const jh1 = findChild(art, "cubeJumpHeart1");
        const restHeartRows = heart.rows.length;
        const restSig = signature(face);

        // Music: heart pulses big on the up-beat, then snaps back to rest on pause.
        pill.playing = true;
        tryVerify(() => face.bobbing && face.bobPx === 1, 1400);
        verify(heart.rows.length > restHeartRows, "music up-beat pulses heart big");
        pill.playing = false;
        compare(signature(face), restSig);

        // Notification startle: heart flashes white with a tiny "!" spark, then settles back.
        pill.notifyArrived();
        compare(face.startled, true);
        compare(String(art.heartColors.K), "#ffffff");
        verify(spark.visible, "startle spark visible");
        tryCompare(face, "reaction", "", 1500);
        tryCompare(face, "shownY", 0, 400);
        compare(signature(face), restSig);

        // Jump: heart turns bright pink/big and two tiny hearts pop out sideways while airborne.
        pill.islandOpened();
        compare(face.reaction, "jump");
        verify(heart.rows.length > restHeartRows, "jump grows heart");
        verify(jh0.visible && jh1.visible, "jump pops two sideways tiny hearts");
        tryCompare(face, "reaction", "", 1000);
        compare(signature(face), restSig);

        // Waiting: heart turns amber (alertColor).
        pill.waiting = true;
        compare(String(art.heartColors.H), String(pill.alertColor));
        pill.waiting = false;
    }

    function test_nurgling_reactions_and_moods() {
        const s = setupPill("nurgling");
        const pill = s.pill, face = s.face, art = face.art;
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 500);
        tryCompare(face, "glance", 0, 500);
        const bodySprite = findChild(art, "companionBody");
        const mouth = findChild(art, "nurglingMouth");
        const fly = findChild(art, "nurglingFly");
        const pupil = findChild(art, "companionEye0");
        const restBodyRows = JSON.stringify(bodySprite.rows);
        const restSig = signature(face);

        // Music: up-beat squeezes eyes shut happily and widens grin, then snaps back on pause.
        pill.playing = true;
        tryVerify(() => face.bobbing && face.bobPx === 1, 1400);
        verify(art.squint && !pupil.visible, "music up-beat squeezes eyes shut");
        verify(mouth.visible, "music up-beat shows wide grin");
        pill.playing = false;
        compare(signature(face), restSig);

        // Notification startle: wide eyes, "o" mouth, fly zips off, then settles back.
        pill.notifyArrived();
        compare(face.startled, true);
        verify(art.wideEyes, "startle widens eyes");
        verify(mouth.visible, "startle shows 'o' mouth");
        verify(fly.visible, "startle makes the fly zip off");
        tryCompare(face, "reaction", "", 1500);
        tryCompare(face, "shownY", 0, 400);
        compare(signature(face), restSig);

        // Jump: arms raised up and huge grin while airborne, then settles back.
        pill.islandOpened();
        compare(face.reaction, "jump");
        verify(JSON.stringify(bodySprite.rows) !== restBodyRows, "jump raises arms with huge grin");
        tryCompare(face, "reaction", "", 1000);
        compare(signature(face), restSig);

        // Waiting: wide eyes staring straight at you.
        pill.waiting = true;
        verify(art.wideEyes && pupil.visible, "waiting widens eyes");
        pill.waiting = false;
        compare(signature(face), restSig);
    }

    function test_hollowknight_reactions_and_moods() {
        const s = setupPill("hollowknight");
        const pill = s.pill, face = s.face, art = face.art;
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 500);
        tryCompare(face, "glance", 0, 500);
        const head = findChild(art, "knightHead");
        const mask = findChild(art, "knightMask");
        const cloak = findChild(art, "knightCloak");
        const eye = findChild(art, "companionEye0");
        const spark = findChild(art, "knightStartleSpark");
        const restMaskRows = JSON.stringify(mask.rows);
        const restCloakRows = JSON.stringify(cloak.rows);
        const restEyeRows = JSON.stringify(eye.rows);
        const restHeadY = head.y;
        const restSig = signature(face);

        // Music: cloak hem swishes on the up-beat, then snaps back on pause.
        pill.playing = true;
        tryVerify(() => face.bobbing && face.bobPx === 1, 1400);
        verify(JSON.stringify(cloak.rows) !== restCloakRows, "music up-beat swishes cloak hem");
        pill.playing = false;
        compare(signature(face), restSig);

        // Notification startle: sockets go round/wide, horns jolt up 1 px, white "!" spark appears, then settles back.
        pill.notifyArrived();
        compare(face.startled, true);
        verify(head.y < restHeadY, "startle jolts horns up 1 px");
        verify(JSON.stringify(mask.rows) !== restMaskRows, "startle stretches brow with raised horns");
        verify(JSON.stringify(eye.rows) !== restEyeRows && eye.rows[0].length === 5, "startle widens sockets");
        verify(spark.visible, "startle shows white '!' spark");
        tryCompare(face, "reaction", "", 1500);
        tryCompare(face, "shownY", 0, 400);
        compare(signature(face), restSig);

        // Jump: cloak flares wide at both sides while airborne, then settles back.
        pill.islandOpened();
        compare(face.reaction, "jump");
        verify(JSON.stringify(cloak.rows) !== restCloakRows && cloak.rows[3].length === 26, "jump flares cloak wide");
        tryCompare(face, "reaction", "", 1000);
        compare(signature(face), restSig);

        // Waiting: big tall sockets fixed straight on you.
        pill.waiting = true;
        verify(eye.rows.length > 5, "waiting enlarges eye sockets");
        pill.waiting = false;
        compare(signature(face), restSig);
    }

    function test_necronwarriorhooded_reactions_and_moods() {
        const s = setupPill("necronwarriorhooded");
        const pill = s.pill, face = s.face, art = face.art;
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 500);
        tryCompare(face, "glance", 0, 500);
        const eye = findChild(art, "companionEye0");
        const plates = [0, 1, 2, 3, 4].map(level => findChild(art, "hoodedPlateLeft" + level));
        const at = () => JSON.stringify(plates.map(plate => [plate.x, plate.y]));
        const seam = () => String(plates[1].colors.v);
        const restEyeRows = JSON.stringify(eye.rows);
        const restPlates = at();
        const restSeam = seam();
        const restSig = signature(face);

        // Music: eyes and seams brighten and the lower plates lift on the up-beat, then snap back on pause.
        pill.playing = true;
        tryVerify(() => face.bobbing && face.bobPx === 1, 1400);
        verify(JSON.stringify(eye.rows) !== restEyeRows, "music up-beat brightens eye glow");
        verify(seam() !== restSeam, "music up-beat lights the seams");
        verify(at() !== restPlates, "music up-beat lifts the lower plates");
        pill.playing = false;
        compare(signature(face), restSig);

        // Notification startle: eyes flash white-green and the plates flare 1 px.
        pill.notifyArrived();
        compare(face.startled, true);
        verify(eye.rows.join("").includes("W"), "startle flares eyes white-green");
        compare(at(), JSON.stringify([[1, 3], [1, 8], [0, 12], [0, 16], [0, 20]]), "startle flares the plates");
        tryCompare(face, "reaction", "", 1500);
        tryCompare(face, "shownY", 0, 400);
        compare(signature(face), restSig);

        // Jump: eyes go full bright and the seams run at full power while airborne, then settle back.
        pill.islandOpened();
        compare(face.reaction, "jump");
        compare(seam(), String(art.gauss.G), "jump lights the seams at full power");
        verify(eye.rows.join("").includes("W"), "jump drives eyes full bright");
        tryCompare(face, "reaction", "", 1000);
        compare(seam(), restSeam);
        compare(signature(face), restSig);

        // Waiting: eyes wide and bright, straight at you.
        pill.waiting = true;
        verify(JSON.stringify(eye.rows) !== restEyeRows && eye.rows.join("").includes("CC"), "waiting holds eyes bright");
        pill.waiting = false;
        compare(signature(face), restSig);
    }
}
