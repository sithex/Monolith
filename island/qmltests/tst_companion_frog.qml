import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The frog's six desktop-event acts: what each one shows, that it stays on the slot's pixel
// grid, and that nothing of it is left behind.
TestCase {
    id: suite
    name: "CompanionFrog"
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
            character: "frog"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "frog");
        return { face: face, art: face.art, layer: findChild(face, "frogAct"), body: findChild(face, "frogBody") };
    }
    // Every picture of an act as pixel rows; pictures[0] is frame 1.
    function pictures(s, kind) {
        s.face.react(kind);
        findChild(s.face, "companionReactionTimer").stop();
        const out = [];
        for (let f = 1; f <= s.face.events[kind].frames; f++) {
            s.face.reactionFrame = f;
            out.push(s.layer.rows);
        }
        return out;
    }
    function count(rows, inks) { return rows.join("").split("").filter(c => inks.includes(c)).length; }
    // The first and last row showing any of these inks.
    function highest(rows, inks) { return rows.findIndex(r => r.split("").some(c => inks.includes(c))); }
    function lowest(rows, inks) { return 19 - highest([...rows].reverse(), inks); }

    function test_every_frame_is_whole_pixels_in_the_slot() {
        const s = setup();
        for (const kind of Object.keys(s.face.events)) {
            pictures(s, kind).forEach((rows, i) => {
                const what = kind + " " + (i + 1);
                compare(rows.length, 20, what);
                for (const row of rows) {
                    compare(row.length, 20, what);
                    for (const c of row) verify(c === "." || s.art.colors[c], what + ": no colour for " + c);
                }
            });
            for (const run of [...s.layer.children].filter(r => r instanceof Rectangle)) {
                compare(run.antialiasing, false, kind);
                compare(run.x, Math.round(run.x), kind);
                compare(run.y, Math.round(run.y), kind);
            }
            s.face.stopReaction();
        }
    }

    function test_done_swells_the_throat() {
        const p = pictures(setup(), "done").map(rows => count(rows, "Sh"));
        verify(p[5] > 40 && p[5] > p[2] && p[2] > p[12], "swells once and goes down: " + p);
        compare(p[15], 0);
    }

    function test_error_lies_pale_belly_up_and_kicks() {
        const p = pictures(setup(), "error");
        for (let i = 2; i < 13; i++) {
            compare(count(p[i], "GgL"), 0, "pale at frame " + (i + 1));
            verify(highest(p[i], "B") < highest(p[i], "W"), "belly above eyes at frame " + (i + 1));
        }
        const height = p.map(rows => highest(rows, "2"));
        verify(height[5] < height[4] && height[7] < height[6] && height[9] < height[8], "three kicks");
        verify(count(p[13], "1") === 0 && highest(p[13], "W") < highest(p[13], "B"), "the right way up and green again");
    }

    function test_timer_leaps_and_croaks_four_times() {
        const p = pictures(setup(), "timer");
        for (let leap = 0; leap < 4; leap++) {
            const at = leap * 6;
            verify(count(p[at + 1], "Sh") > 40, "throat full");
            verify(lowest(p[at + 3], "G") < 19 && count(p[at + 3], "T") > 0, "in the air, mouth open");
            for (let i = 1; i < 4; i++) verify(count(p[at + i], "Rq") > 0, "sound rings");
        }
    }

    function test_soon_sinks_with_its_eyes_up() {
        const s = setup(), p = pictures(s, "soon");
        for (let i = 1; i < 14; i++) verify(highest(p[i], "W") >= highest(p[i - 1], "W"), "never rises before frame 15");
        verify(highest(p[13], "W") - highest(p[0], "W") >= 3, "well down");
        for (let i = 0; i < 15; i++) compare(highest(p[i], "E"), highest(p[i], "W"), "pupils at the top of the eyes at frame " + (i + 1));
        verify(p[10].join("|") !== p[11].join("|"), "wiggles, ready to spring");
    }

    function test_files_brings_a_flowering_pad_under_it() {
        const p = pictures(setup(), "files");
        verify(count(p[9], "Ii") > 30 && count(p[9], "Y") > 0, "pad and flower");
        verify(highest(p[9], "I") > lowest(p[9], "B"), "the frog sits on it");
        compare(count(p[15], "IiYF"), 0, "gone at the end");
    }

    function test_drop_tongue_takes_the_file_to_the_mouth() {
        const p = pictures(setup(), "drop");
        compare(count(p[1], "P"), 0);
        verify(count(p[2], "P") > count(p[3], "P") && count(p[3], "P") > count(p[4], "P"), "the tongue reels in");
        verify(highest(p[4], "A") > highest(p[3], "A") && highest(p[3], "A") > highest(p[2], "A"), "with the file on it");
        for (let i = 5; i < 12; i++) compare(count(p[i], "Aa"), 0, "swallowed");
        for (let i = 5; i < 9; i++) compare(count(p[i], "W"), 0, "eyes squeezed shut");
    }

    // The rest picture returns, and hover changes nothing about an act.
    function test_act_wins_over_hover_and_ends_at_rest() {
        const s = setup();
        const calm = {};
        for (const hovered of [false, true]) {
            s.face.happy = hovered;
            for (const kind of Object.keys(s.face.events)) {
                const shown = JSON.stringify(pictures(s, kind));
                compare(s.body.visible, false, kind);
                if (hovered) compare(shown, calm[kind], kind + " looks the same hovered");
                else calm[kind] = shown;
                const last = grabImage(s.face);
                s.face.stopReaction();
                compare(s.layer.visible, false, kind + " leaves nothing behind");
                compare(s.body.visible, true);
                if (!hovered) verify(grabImage(s.face).equals(last), kind + " ends on the rest picture");
            }
        }
    }
}
