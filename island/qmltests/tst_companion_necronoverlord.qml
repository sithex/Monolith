import "../plasma-anchor/contents/ui" as Panel
import QtQuick
import QtTest

// The Necron Overlord's own looks: the size of the king's face, the orb he keeps for the
// habit, and what each desktop-event act shows.
TestCase {
    id: suite
    name: "CompanionNecronOverlord"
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
            character: "necronoverlord"
            motion: true
        }
    }

    function setup() {
        const face = createTemporaryObject(factory, suite);
        compare(face.shownCharacter, "necronoverlord");
        compare(face.preferredSize, 26);
        return { face: face, art: face.art };
    }
    // Starts an act and holds it still, so a test can step it with `reactionFrame`.
    function start(s, kind) {
        s.face.react(kind);
        findChild(s.face, "companionReactionTimer").stop();
        compare(s.art.act, kind);
    }
    function part(s, name) {
        const item = findChild(s.face, name);
        verify(item, name);
        return item;
    }
    // The value of `read` on every frame of the running act; [0] is frame 1.
    function each(s, read) {
        const out = [];
        for (let f = 1; f <= s.face.events[s.art.act].frames; f++) {
            s.face.reactionFrame = f;
            out.push(read());
        }
        return out;
    }
    // A run of equal values counts once.
    function changes(list) {
        return list.filter((v, i) => i === 0 || v !== list[i - 1]);
    }

    function test_the_face_fills_the_slot_and_no_prop_shows_at_rest() {
        const s = setup();
        const crest = part(s, "overlordCrest"), skull = part(s, "overlordSkull");
        compare(crest.implicitWidth, 26, "the crest spans the slot");
        compare(crest.y, 0);
        verify(skull.y + skull.implicitHeight >= 25, "the mask reaches the collar");
        for (const i of [0, 1]) {
            const eye = part(s, "companionEye" + i);
            verify(eye.rows.length >= 2 && eye.rows[0].length >= 3, "eye " + i);
            verify(eye.rows.join("").includes("W"), "a glow core");
        }
        for (const name of ["overlordOrb", "overlordScythe", "overlordRings", "overlordTribute", "overlordOffering", "overlordSign", "hoverMark"])
            compare(part(s, name).visible, false, name);
    }

    function test_hover_blazes_and_an_act_wins() {
        const s = setup();
        s.face.happy = true;
        compare(s.art.eyes, "blaze");
        compare(part(s, "hoverMark").visible, true);
        start(s, "done");
        s.face.reactionFrame = 6;
        compare(s.art.eyes, "slit");
        compare(part(s, "hoverMark").visible, false);
    }

    function test_habit_raises_the_orb_on_the_pointers_side() {
        const s = setup();
        const orb = part(s, "overlordOrb");
        for (const side of [-1, 1]) {
            s.art.habitDirection = side;
            s.art.habitFrame = 3;
            compare(orb.visible, true);
            compare(orb.x > 13, side > 0);
            compare(s.art.lookX, side, "he watches it");
            s.art.habitFrame = 0;
            compare(orb.visible, false);
        }
    }

    function test_done_is_one_slow_nod_with_lowered_lids() {
        const s = setup();
        const head = part(s, "overlordHead");
        start(s, "done");
        const dip = each(s, () => head.y);
        compare(changes(dip), [-1, 0, 1, 2, 3, 2, 1, 0]);
        s.face.reactionFrame = dip.indexOf(3) + 1;
        compare(s.art.eyes, "slit");
    }

    function test_error_darkens_the_crest_and_lightning_crosses_it() {
        const s = setup();
        const crest = part(s, "overlordCrest"), bolt = part(s, "overlordLightning");
        const gold = crest.colors.Y.toString();
        start(s, "error");
        const middle = each(s, () => {
            if (!bolt.visible) return -1;
            verify(crest.colors.Y.toString() !== gold, "the crest is dark under the lightning");
            const xs = bolt.rows.reduce((out, r) => out.concat(r.split("").map((c, x) => c === "W" ? x : -1).filter(x => x >= 0)), []);
            return xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : -1;
        }).filter(x => x >= 0);
        verify(middle.length >= 8, "it crawls");
        verify(middle[0] < 9 && middle[middle.length - 1] > 16, "from one horn to the other: " + middle);
        s.face.reactionFrame = 4;
        compare(s.art.eyes, "blaze");
        s.face.reactionFrame = 16;
        compare(crest.colors.Y.toString(), gold);
    }

    function test_timer_orb_rises_swells_and_floods_the_slot() {
        const s = setup();
        const orb = part(s, "overlordResurrection"), rings = part(s, "overlordRings");
        start(s, "timer");
        const seen = each(s, () => orb.visible ? [orb.y, orb.implicitWidth] : null).filter(v => v);
        for (let i = 1; i < seen.length; i++) {
            verify(seen[i][0] <= seen[i - 1][0], "only rises");
            verify(seen[i][1] >= seen[i - 1][1], "only swells");
        }
        const lit = each(s, () => rings.visible ? rings.rows.join("").replace(/\./g, "").length : 0);
        compare(lit[0], 0);
        compare(Math.max(...lit), 26 * 26, "every pixel of the slot");
        compare(lit[lit.length - 1], 0);
    }

    function test_soon_glint_climbs_the_scythe() {
        const s = setup();
        const scythe = part(s, "overlordScythe"), glint = part(s, "overlordGlint");
        start(s, "soon");
        const x = each(s, () => scythe.visible ? scythe.x : 26);
        verify(x[0] > x[2], "slides in");
        verify(x[x.length - 1] > x[2], "and out");
        const height = each(s, () => glint.visible ? glint.rows.findIndex(r => r.includes("WWWW")) : -1).filter(y => y >= 0);
        verify(height.length >= 6);
        for (let i = 1; i < height.length; i++) verify(height[i] < height[i - 1], "bottom to top: " + height);
    }

    function test_files_bar_rises_then_sinks_into_a_gleaming_collar() {
        const s = setup();
        const bar = part(s, "overlordTribute"), gleam = part(s, "overlordGleam");
        start(s, "files");
        const y = each(s, () => bar.visible ? bar.y : 26);
        verify(y[2] < y[0], "raised");
        verify(y[9] > y[2], "set down");
        const shine = each(s, () => gleam.visible);
        verify(shine.indexOf(true) >= y.indexOf(y[9]), "the collar gleams once the bar is in");
        compare(shine[shine.length - 1], false);
    }

    function test_drop_crumbles_the_file_from_the_top() {
        const s = setup();
        const file = part(s, "overlordOffering"), dust = part(s, "overlordDust");
        start(s, "drop");
        const top = each(s, () => file.visible ? file.y : 99);
        const foot = each(s, () => file.visible ? file.y + file.implicitHeight : -1);
        verify(top[8] > top[3], "its top goes first");
        compare(foot[8], foot[3], "its foot stays");
        compare(top[top.length - 1], 99);
        s.face.reactionFrame = 6;
        compare(dust.visible, true);
        compare(s.art.lookX, 1, "under his stare");
    }

    function test_every_act_leaves_nothing_behind() {
        const s = setup();
        const extras = ["overlordRings", "overlordResurrection", "overlordLightning", "overlordScythe", "overlordTribute", "overlordGleam", "overlordOffering", "overlordDust"];
        for (const kind of Object.keys(s.face.events)) {
            start(s, kind);
            each(s, () => 0);
            s.face.stopReaction();
            for (const name of extras) compare(part(s, name).visible, false, kind + ": " + name);
            compare(part(s, "overlordHead").x, 0, kind);
            compare(part(s, "overlordHead").y, 0, kind);
            compare(s.art.eyes, "open", kind);
        }
    }
}
