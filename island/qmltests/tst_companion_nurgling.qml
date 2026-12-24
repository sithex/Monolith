import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The nurgling's six desktop-event acts: what each one shows, that it stays on the slot's
// pixel grid, and that nothing of it is left behind.
TestCase {
    id: suite
    name: "CompanionNurgling"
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
            character: "nurgling"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "nurgling");
        return { face: face, art: face.art, layer: findChild(face, "nurglingAct"), body: findChild(face, "nurglingBody") };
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

    function test_done_belly_slops_from_side_to_side() {
        const p = pictures(setup(), "done").map(rows => middle(rows.slice(19, 21), "KLGHgdrzZ"));
        verify(p[3] - p[15] > 1 && p[15] - p[5] > 1 && p[7] - p[15] > 1 && p[15] - p[9] > 1, "right, left, right, left: " + p);
    }

    function test_error_pours_into_a_growing_pool() {
        const p = pictures(setup(), "error"), slime = p.map(rows => count(rows, "Zzs"));
        verify(slime[3] > slime[2] && slime[5] > slime[3] && slime[9] > slime[5], "more and more: " + slime);
        const pool = p.map(rows => count(rows.slice(25), "Zzs"));
        compare(pool[9], 26, "the pool fills the slot's floor");
        for (let i = 3; i < 12; i++) compare(count(p[i], "E"), 0, "eyes shut at frame " + (i + 1));
        compare(pool[15], 0);
    }

    function test_timer_swells_bursts_and_sags() {
        const p = pictures(setup(), "timer");
        const width = p.map(rows => rows[21].replace(/[.]/g, "").length);
        verify(width[5] > width[1] && width[10] > width[5] && width[14] >= width[10], "the belly swells: " + width);
        for (let i = 0; i < 15; i++) compare(count(p[i], "F"), 1, "one fly at frame " + (i + 1));
        verify(count(p[15], "ZzsW") > 250 && count(p[15], "GE") === 0, "nothing but slime");
        verify(highest(p[19], "B") - highest(p[23], "B") >= 3, "sags afterwards");
    }

    function test_soon_picks_a_swelling_boil_cross_eyed() {
        const p = pictures(setup(), "soon"), boil = p.map(rows => count(rows.slice(4, 15), "rpZW"));
        verify(boil[6] > boil[2] && boil[8] > boil[6] && boil[11] > boil[8], "swells: " + boil);
        verify(boil[14] < boil[2] + 3, "gone down: " + boil);
        // Pupils: left eye at its right side, right eye at its left.
        for (let i = 2; i < 10; i++) {
            compare(p[i][9].slice(8, 10), "EE", "left eye at frame " + (i + 1));
            compare(p[i][9].slice(16, 18), "EE", "right eye at frame " + (i + 1));
        }
    }

    function test_files_burps_a_bubble_that_drifts_off_and_pops() {
        const p = pictures(setup(), "files");
        compare(count(p[1], "Ss"), 0);
        for (let i = 4; i < 12; i++) verify(highest(p[i], "S") <= highest(p[i - 1], "S"), "rises at frame " + (i + 1));
        verify(middle(p[8], "Ss") - middle(p[3], "Ss") > 4, "drifts off to the right");
        verify(count(p[12], "S") < count(p[11], "S") && count(p[13], "S") === 0, "pops");
    }

    function test_drop_gobbles_the_file_and_licks() {
        const p = pictures(setup(), "drop"), paper = p.map(rows => count(rows, "3"));
        verify(paper[1] > 0 && paper[3] < paper[1], "goes down: " + paper);
        for (let i = 4; i < 12; i++) compare(paper[i], 0, "eaten");
        verify(p[4].join("|") !== p[5].join("|"), "chews on both sides");
        const tongue = [8, 9, 10].map(i => middle(p[i], "P"));
        verify(tongue[1] > tongue[0] && tongue[2] > tongue[1], "the tongue goes round: " + tongue);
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
