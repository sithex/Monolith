import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The Hollow Knight's six desktop-event acts: what each one shows, that it stays on the slot's
// pixel grid, and that nothing of it is left behind.
TestCase {
    id: suite
    name: "CompanionHollowKnight"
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
            character: "hollowknight"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "hollowknight");
        return { face: face, art: face.art, layer: findChild(face, "knightAct"), body: findChild(face, "knightHead") };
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

    function test_done_bows_with_the_nail_beside_them() {
        const p = pictures(setup(), "done"), head = p.map(rows => highest(rows, "I"));
        verify(head[6] - head[15] >= 4, "bows: " + head);
        for (let i = 5; i < 10; i++) verify(count(p[i], "U") > 0, "the nail glints at frame " + (i + 1));
        compare(count(p[15], "U"), 0);
    }

    function test_error_cracks_leaks_and_heals_white() {
        const p = pictures(setup(), "error");
        verify(count(p[1], "I") < count(p[0], "I") && count(p[2], "I") < count(p[1], "I"), "the crack spreads");
        for (let i = 4; i < 9; i++) verify(count(p[i], "Uuv") > 3, "soul leaks at frame " + (i + 1));
        verify(count(p[12], "u") > 50, "Focus lights the mask");
        compare(count(p[14], "Uuv"), 0);
    }

    function test_timer_screams_spirits_upward() {
        const p = pictures(setup(), "timer"), soul = p.map(rows => count(rows, "Uuv"));
        const bursts = [soul.slice(4, 9), soul.slice(9, 14), soul.slice(14, 21)].map(v => Math.max(...v));
        verify(bursts[1] > bursts[0] && bursts[2] > bursts[1] * 2, "three, the last the greatest: " + bursts);
        verify(highest(p[4], "U") > highest(p[7], "U"), "rising");
        compare(highest(p[17], "U"), 0, "to the top of the slot");
        compare(soul[23], 0);
    }

    function test_soon_draws_the_dream_nail_slowly() {
        const p = pictures(setup(), "soon"), glow = p.map(rows => count(rows, "Ppq"));
        verify(glow[4] > glow[0] && glow[7] > glow[4] && glow[11] > glow[7], "the arc grows: " + glow);
        compare(count(p[10], "U"), 0);
        verify(count(p[12], "U") > 20, "flashes at its peak");
        compare(glow[15], 0);
    }

    function test_files_geo_bounces_in_and_is_collected() {
        const p = pictures(setup(), "files"), geo = p.map(rows => count(rows, "123"));
        verify(geo[0] > 0 && geo[5] > geo[0] * 3, "more and more: " + geo);
        for (let i = 9; i < 14; i++) verify(geo[i] <= geo[i - 1], "taken bit by bit: " + geo);
        const low = p.slice(0, 9).map(rows => highest(rows, "2"));
        verify(Math.max(...low) - Math.min(...low) > 5, "bouncing: " + low);
        compare(geo[13], 0);
    }

    function test_drop_the_void_takes_the_file_down() {
        const p = pictures(setup(), "drop"), dark = p.map(rows => count(rows, "Xx"));
        verify(dark[1] > dark[0] && dark[3] > dark[1], "tendrils rise: " + dark);
        for (let i = 6; i < 12; i++) verify(dark[i] < dark[i - 1], "and sink: " + dark);
        const file = p.slice(0, 7).map(rows => highest(rows, "4"));
        verify(file[4] < file[5] && file[5] < file[6], "the file goes down with them: " + file);
        for (let i = 7; i < 12; i++) compare(count(p[i], "456"), 0, "taken");
        compare(dark[11], 0);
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
