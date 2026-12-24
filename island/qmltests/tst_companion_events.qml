import QtQuick
import QtTest
import "../plasma-anchor/contents/ui" as Panel

// Desktop events (Companion.events): the brain's timing and priorities, that each of `actors`
// acts out every event, and that the other characters carry on undisturbed.
// One character: `-input <this file> CompanionEvents::test_character_events:drizzle`.
TestCase {
    id: suite
    name: "CompanionEvents"
    width: 320
    height: 120
    visible: true
    when: windowShown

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

    function setup(character) {
        const pill = createTemporaryObject(pillFactory, suite, { companionCharacter: character });
        const face = findChild(pill, "notchCompanion");
        face.screenArea = Qt.rect(-100000, -100000, 200000, 200000);
        const centre = face.mapToGlobal(face.width / 2, face.height / 2);
        pill.pointerX = centre.x;
        pill.pointerY = centre.y;
        pill.pointerAt = Date.now();
        wait(200);
        findChild(face, "companionBlinker").stop();
        tryCompare(face, "blink", 1, 500);
        tryCompare(face, "glance", 0, 500);
        // Holds steady motion (Isaac's tears), so only the event changes the picture.
        face.settled = true;
        return { pill: pill, face: face, timer: findChild(face, "companionReactionTimer") };
    }

    function test_event_runs_once_and_stops() {
        const s = setup("frog");
        for (const kind of Object.keys(s.face.events)) {
            s.pill.react(kind);
            compare(s.face.reaction, kind);
            compare(s.face.reactionFrame, 1);
            compare(s.face.hopPx, 0, "the brain adds no hop to an event");
            for (let f = 2; f <= s.face.events[kind].frames; f++) {
                s.face.stepReaction();
                compare(s.face.reactionFrame, f);
            }
            s.face.stepReaction();
            compare(s.face.reaction, "");
            compare(s.face.reactionFrame, 0);
            compare(s.timer.running, false);
        }
    }

    function test_priority() {
        const s = setup("frog");
        const ladder = ["jump", "notify", "files", "error", "timer"];
        const start = kind => kind === "jump" ? s.pill.islandOpened() : kind === "notify" ? s.pill.notifyArrived() : s.pill.react(kind);
        for (let i = 0; i < ladder.length; i++) {
            start(ladder[i]);
            compare(s.face.reaction, ladder[i], "interrupts everything below it");
            compare(s.face.reactionFrame, 1);
            s.face.stepReaction();
            for (let j = 0; j <= i; j++) start(ladder[j]);
            compare(s.face.reaction, ladder[i], "nothing at or below it interrupts");
            compare(s.face.reactionFrame, 2);
        }
        compare(s.face.blink, 1, "an interrupted startle leaves no wide eyes behind");
    }

    function test_gates() {
        const s = setup("frog");
        s.pill.react("nonsense");
        compare(s.face.reaction, "");
        s.pill.react("toString");
        compare(s.face.reaction, "");
        for (const gate of [["companionFrozen", true, false], ["companionReactive", false, true], ["visible", false, true]]) {
            s.pill[gate[0]] = gate[1];
            s.pill.react("done");
            compare(s.face.reaction, "", gate[0]);
            s.pill[gate[0]] = gate[2];
            s.pill.react("done");
            compare(s.face.reaction, "done");
            s.pill[gate[0]] = gate[1];
            compare(s.face.reaction, "", gate[0] + " ends a running event");
            compare(s.timer.running, false);
            s.pill[gate[0]] = gate[2];
        }
        s.face.motion = false;
        s.pill.react("done");
        compare(s.face.reaction, "", "reduced motion");
        s.face.motion = true;
        s.face.sleepy = true;
        s.pill.react("done");
        compare(s.face.sleepy, false, "an event wakes a dozing face");
    }

    function test_drop_needs_a_parked_file() {
        const s = setup("frog");
        s.pill.shelfResult(0);
        compare(s.face.reaction, "");
        s.pill.shelfResult(2);
        compare(s.face.reaction, "drop");
    }

    // The painted face, as text: equal strings are equal pictures. Cropped from the window,
    // because grabImage(face) comes back blank for an item nested this deep.
    function picture(face) {
        const image = grabImage(suite);
        const at = face.mapToItem(suite, 0, 0);
        let out = "";
        for (let y = 0; y < face.height; y++)
            for (let x = 0; x < face.width; x++) out += image.pixel(at.x + x, at.y + y).toString();
        return out;
    }

    // The characters with acts of their own. Named here so one can't lose them unnoticed.
    readonly property var actors: ["blob", "frog", "drizzle", "isaac", "sonichu", "necronwarrior", "necronwarriorhooded",
        "necronoverlord", "canoptekscarab", "mushroom", "eyeofsauron", "hollowknight", "nurgling", "companioncube"]

    function test_characters_without_acts_carry_on() {
        const s = setup("frog");
        for (const id of Object.keys(s.face.characters)) {
            s.pill.companionCharacter = id;
            compare(s.face.shownCharacter, id);
            compare(s.face.art.actsEvents === true, actors.includes(id), id);
            if (actors.includes(id)) continue;
            s.face.sleepy = true;
            for (const kind of Object.keys(s.face.events)) {
                s.pill.react(kind);
                compare(s.face.reaction, "", id + " " + kind);
                compare(s.face.sleepy, true, id + " " + kind + " leaves it as it was");
            }
            s.face.sleepy = false;
            s.pill.notifyArrived();
            s.pill.react("timer");
            compare(s.face.reaction, "notify", id + ": an event doesn't cut a startle short");
            s.face.stopReaction();
        }
    }

    function test_character_events_data() {
        return actors.map(id => ({ tag: id, id: id }));
    }

    function test_character_events(data) {
        const s = setup(data.id);
        const rest = picture(s.face);
        verify(new Set(rest.match(/#[0-9a-f]+/g)).size > 3, "the grab shows the character");
        const acts = {};
        for (const hovered of [false, true]) {
            s.face.happy = hovered;
            const calm = picture(s.face);
            for (const kind of Object.keys(s.face.events)) {
                s.face.react(kind);
                s.timer.stop();
                const seen = [];
                for (let f = 1; f <= s.face.events[kind].frames; f++) {
                    s.face.reactionFrame = f;
                    seen.push(picture(s.face));
                }
                verify(new Set(seen.filter(p => p !== calm)).size >= 3, data.id + " " + kind + ": at least three pictures of its own" + (hovered ? " while hovered" : ""));
                s.face.stopReaction();
                compare(picture(s.face), calm, data.id + " " + kind + " settles to where it began");
                if (!hovered) acts[kind] = seen.join("|");
            }
        }
        s.face.happy = false;
        compare(picture(s.face), rest, data.id + " settles to the exact rest picture");
        compare(new Set(Object.values(acts)).size, Object.keys(acts).length, data.id + ": no two events look the same");
    }
}
