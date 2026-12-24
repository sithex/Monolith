import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The Eye of Sauron's six desktop-event acts: what each one shows, that it stays on the slot's
// pixel grid, and that nothing of it is left behind.
TestCase {
    id: suite
    name: "CompanionEyeOfSauron"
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
            character: "eyeofsauron"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "eyeofsauron");
        return { face: face, art: face.art, layer: findChild(face, "sauronAct"), body: findChild(face, "sauronTower") };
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
    // The first row showing any of these inks.
    function highest(rows, inks) { return rows.findIndex(r => r.split("").some(c => inks.includes(c))); }
    // The mean column of these inks.
    function middle(rows, inks) {
        const at = [];
        for (const row of rows) for (let x = 0; x < row.length; x++) if (inks.includes(row[x])) at.push(x);
        return at.reduce((sum, x) => sum + x, 0) / at.length;
    }

    function test_every_frame_is_whole_pixels_in_the_slot() {
        const s = setup();
        for (const kind of Object.keys(s.face.events)) {
            pictures(s, kind).forEach((rows, i) => {
                const what = kind + " " + (i + 1);
                compare(rows.length, 26, what);
                for (const row of rows) {
                    compare(row.length, 26, what);
                    for (const c of row) verify(c === "." || s.layer.colors[c], what + ": no colour for " + c);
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

    function test_done_narrows_to_a_slit() {
        const p = pictures(setup(), "done");
        for (let i = 3; i < 12; i++) verify(count(p[i], "X") < count(p[15], "X") / 2, "a thin pupil at frame " + (i + 1));
        const at = p.slice(3, 12).map(rows => middle(rows, "X"));
        verify(Math.max(...at) > Math.min(...at), "that looks about: " + at);
        verify(count(p[14], "F") > count(p[6], "F") * 2, "the flames come back");
    }

    function test_error_dies_to_embers_then_roars() {
        const p = pictures(setup(), "error");
        for (let i = 6; i < 11; i++) compare(count(p[i], "X"), 0, "no pupil at frame " + (i + 1));
        for (let i = 6; i < 10; i++) {
            verify(count(p[i], "OYEW") < 6, "embers only at frame " + (i + 1));
            verify(count(p[i], "Ss") > 0, "smoking at frame " + (i + 1));
        }
        verify(count(p[12], "X") > count(p[15], "X") && count(p[12], "F") > count(p[15], "F"), "roars back wider than before");
    }

    function test_timer_blazes_up_in_three_steps() {
        const p = pictures(setup(), "timer").map(rows => count(rows, "FOYEWw"));
        const step = [[2, 7], [7, 12], [12, 20]].map(([from, to]) => p.slice(from, to).reduce((a, b) => a + b) / (to - from));
        verify(step[1] > step[0] * 1.2 && step[2] > step[1] * 1.2, "each larger: " + step);
        verify(p[23] < step[1], "and settles");
    }

    function test_soon_sweeps_the_beam_left_to_right() {
        const p = pictures(setup(), "soon").slice(2, 13).map(rows => middle(rows, "Bb"));
        for (let i = 1; i < p.length; i++) verify(p[i] >= p[i - 1], "never back: " + p);
        verify(p[10] - p[0] > 8, "right across: " + p);
    }

    function test_files_draws_the_ring_round_the_pupil() {
        const p = pictures(setup(), "files");
        for (let i = 1; i < 4; i++) verify(count(p[i], "Gg") > count(p[i - 1], "Gg"), "the ring closes");
        for (let i = 5; i < 11; i++) verify(count(p[i], "j") > 0, "fiery letters at frame " + (i + 1));
        for (let i = 4; i < 12; i++) verify(count(p[i], "X") > 0, "round the pupil");
        compare(count(p[14], "Ggj"), 0, "faded");
    }

    function test_drop_burns_the_file_to_ash() {
        const p = pictures(setup(), "drop"), paper = p.map(rows => count(rows, "123"));
        for (let i = 3; i < 8; i++) verify(paper[i] < paper[i - 1], "burns away: " + paper);
        compare(paper[7], 0);
        const ash = p.map(rows => highest(rows, "Ss"));
        verify(ash[4] > ash[8] && ash[8] >= 0, "ash rises: " + ash);
    }

    // The rest picture returns, and hover changes nothing about an act.
    function test_act_wins_over_hover_and_ends_at_rest() {
        const s = setup();
        const calm = {};
        for (const hovered of [false, true]) {
            s.face.happy = hovered;
            for (const kind of Object.keys(s.face.events)) {
                const shown = JSON.stringify([pictures(s, kind), s.layer.colors]);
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
