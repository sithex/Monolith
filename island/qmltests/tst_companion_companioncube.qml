import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The Companion Cube's six desktop-event acts: what each one shows, that it stays on the slot's
// pixel grid, and that nothing of it is left behind.
TestCase {
    id: suite
    name: "CompanionCompanionCube"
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
            character: "companioncube"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "companioncube");
        return { face: face, art: face.art, layer: findChild(face, "cubeAct"), body: findChild(face, "cubePose") };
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
    // The last row showing any of these inks.
    function lowest(rows, inks) { return rows.reduce((at, r, y) => r.split("").some(c => inks.includes(c)) ? y : at, -1); }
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

    function test_done_winks_the_corners_in_turn() {
        const p = pictures(setup(), "done");
        const lit = rows => [[0, 0], [0, 15], [15, 15], [15, 0]].map(([y, x]) => count(rows.slice(y, y + 11).map(r => r.slice(x, x + 10)), "P") > 0 ? 1 : 0).join("");
        compare([1, 2, 4, 6, 8, 10, 11, 14].map(i => lit(p[i])), ["0000", "1000", "0100", "0010", "0001", "0000", "1111", "0000"]);
        for (let i = 0; i < 14; i++) verify(count(p[i], "M") > 30, "the heart is lit at frame " + (i + 1));
    }

    function test_error_dissolves_heart_last_and_is_rebuilt() {
        const p = pictures(setup(), "error");
        for (let i = 2; i < 10; i++) compare(count(p[i], "HWw"), 0, "gone dark at frame " + (i + 1));
        const shell = p.map(rows => count(rows, "O"));
        verify(shell[4] < shell[3] && shell[7] === 0, "the shell goes first: " + shell);
        verify(count(p[7], "K") > 0 && count(p[8], "K") === 0, "then the heart");
        for (let i = 11; i < 15; i++) verify(shell[i] > shell[i - 1], "rebuilt: " + shell);
        verify(highest(p[12], "K") > highest(p[14], "O"), "from the ground up");
        compare(count(p[14], "bc"), 0, "the grill is off");
    }

    function test_timer_falls_through_the_portals_and_lands() {
        const p = pictures(setup(), "timer");
        for (let i = 2; i < 17; i++) {
            compare(count([p[i][0]], "bc"), 26, "blue above at frame " + (i + 1));
            compare(count([p[i][25]], "yY"), 26, "orange below at frame " + (i + 1));
        }
        // Falling, the heart is lower each frame until it comes out at the top again.
        const heart = p.slice(2, 18).map(rows => highest(rows, "M"));
        let laps = 0;
        for (let i = 1; i < heart.length; i++) if (heart[i] < heart[i - 1]) laps++;
        verify(laps >= 4, "round and round: " + heart);
        verify(lowest(p[18], "O") === 23 && lowest(p[19], "O") < 23 && lowest(p[20], "O") === 23, "lands and bounces");
        compare(count(p[22], "bcyYM"), 0, "the portals are shut");
    }

    function test_soon_rocks_wider_and_wider_on_its_base() {
        const p = pictures(setup(), "soon"), lean = p.map(rows => rows[5].search(/[^.]/) - 3);
        const widest = [[0, 3], [3, 6], [7, 11], [11, 12]].map(([from, to]) => Math.max(...lean.slice(from, to).map(Math.abs)));
        compare(widest, [1, 2, 3, 4]);
        verify(lean[3] > 0 && lean[4] < 0 && lean[5] > 0, "from side to side: " + lean);
        for (const rows of p) compare(rows[23].slice(3, 22), p[15][23].slice(3, 22), "the base stays put");
    }

    function test_files_opens_lets_out_light_and_closes() {
        const p = pictures(setup(), "files"), light = p.map(rows => count(rows, "EF"));
        verify(light[1] > light[0] && light[3] > light[1] && light[4] > light[3], "opens: " + light);
        verify(light[12] < light[10] && light[14] < light[12], "closes: " + light);
        for (let i = 0; i < 15; i++) compare(count(p[i], "MNK"), 45, "the heart stays whole at frame " + (i + 1));
        compare(light[15], 0);
    }

    function test_drop_posts_the_file_into_the_heart() {
        const p = pictures(setup(), "drop"), paper = p.map(rows => count(rows, "123"));
        for (let i = 4; i < 7; i++) verify(paper[i] < paper[i - 1], "sinks in: " + paper);
        for (let i = 1; i < 6; i++) verify(highest(p[i], "3") >= highest(p[i - 1], "3"), "always downward");
        compare(paper[6], 0);
        verify(p[4][15].slice(8, 17) === "OOOOOOOOO" || p[4][16].slice(8, 17) === "OOOOOOOOO", "through a slot");
        verify(count(p[7], "M") > count(p[8], "M") && count(p[9], "M") > count(p[8], "M"), "then beats twice");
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
