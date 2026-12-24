import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The mushroom's six desktop-event acts: what each one shows, that it stays on the slot's
// pixel grid, and that nothing of it is left behind.
TestCase {
    id: suite
    name: "CompanionMushroom"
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
            character: "mushroom"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "mushroom");
        return { face: face, art: face.art, layer: findChild(face, "mushroomAct"), body: findChild(face, "mushroomCap") };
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

    function test_done_tips_the_cap_like_a_hat() {
        const p = pictures(setup(), "done").map(rows => middle(rows.slice(0, 6), "RrdOo"));
        verify(Math.abs(p[7] - p[15]) > 1, "the cap's top goes over: " + p);
        verify(Math.abs(p[13] - p[15]) < Math.abs(p[7] - p[15]), "and comes back");
    }

    function test_error_wilts_over_the_eyes_and_recovers() {
        const p = pictures(setup(), "error");
        for (let i = 3; i < 12; i++) {
            compare(count(p[i], "RE"), 0, "no red and no eyes at frame " + (i + 1));
            verify(highest(p[i], "K") >= 3, "the cap hangs low at frame " + (i + 1));
        }
        for (let i = 5; i < 10; i++) compare(count(p[i], "5"), 0, "the spots are gone at frame " + (i + 1));
        verify(count(p[12], "R") > 0 && highest(p[12], "K") < 3, "red and upright again");
    }

    function test_timer_lets_out_three_growing_clouds() {
        const p = pictures(setup(), "timer").map(rows => count(rows, "Ssz"));
        for (const quiet of [0, 5, 6, 7, 11, 12, 13, 14]) compare(p[quiet], 0, "frame " + (quiet + 1));
        const puffs = [p.slice(1, 5), p.slice(8, 11), p.slice(15, 23)].map(v => Math.max(...v));
        verify(puffs[0] > 30 && puffs[1] > 1.5 * puffs[0] && puffs[2] > 2 * puffs[1], "each bigger: " + puffs);
    }

    function test_soon_hides_in_the_ground_and_peeks() {
        const p = pictures(setup(), "soon");
        for (const under of [3, 4, 5, 6, 12, 13]) {
            compare(count(p[under], "E"), 0, "no eyes above ground at frame " + (under + 1));
            verify(count(p[under], "R") > 100, "only the cap at frame " + (under + 1));
        }
        for (let i = 8; i < 12; i++) verify(count(p[i], "E") > 0 && count(p[i], "G") > 0, "peeks out of the soil at frame " + (i + 1));
        verify(p[8].join("|") !== p[10].join("|"), "looks one way, then the other");
        compare(count(p[15], "Ggj"), 0, "the soil is gone at the end");
    }

    function test_files_sprouts_a_small_one_beside_it() {
        const s = setup(), p = pictures(s, "files");
        const beside = rows => rows.map(r => r.slice(17));
        for (let i = 5; i < 12; i++) verify(count(beside(p[i]), "RrOo") > 0 && count(beside(p[i]), "E") > 0, "a cap and a face at frame " + (i + 1));
        verify(beside(p[8]).join("|") !== beside(p[9]).join("|"), "it nods");
        verify(count(p[8], "R") < count(p[15], "R"), "the big one makes room");
    }

    function test_drop_soaks_the_file_in_as_a_spot() {
        const p = pictures(setup(), "drop");
        const height = p.slice(0, 7).map(rows => highest(rows, "A"));
        verify(height[3] < height[2] && height[6] > height[3], "lands, bounces, lands: " + height);
        for (let i = 7; i < 12; i++) compare(count(p[i], "Aau"), 0, "soaked in");
        verify(count(p[8], "R") < count(p[11], "R"), "the new spot fades back to red");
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
